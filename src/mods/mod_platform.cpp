#include "core/file_batch.h"
#include "mods/mod_platform.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "mojang/loader_installer.h"

#include <miniz.h>
#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <fstream>
#include <map>
#include <mutex>
#include <set>
#include <thread>

namespace blaze::mods {

namespace {

using json = nlohmann::json;

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string StripDisabledSuffix(const std::string& fname) {
    static const std::string kDis = ".disabled";
    if (fname.size() > kDis.size() && fname.compare(fname.size() - kDis.size(), kDis.size(), kDis) == 0) {
        return fname.substr(0, fname.size() - kDis.size());
    }
    return fname;
}

void RecordManagedFile(const std::string& rel_slash,
                       std::map<std::string, std::set<std::string>>& expected_by_cat) {
    std::string r = rel_slash;
    while (!r.empty() && r.front() == '/') r.erase(r.begin());
    size_t sl = r.find('/');
    if (sl == std::string::npos) return;
    std::string top = Lower(r.substr(0, sl));
    if (top != "mods" && top != "resourcepacks" && top != "shaderpacks") return;
    std::string rest = r.substr(sl + 1);
    if (rest.empty() || rest.find('/') != std::string::npos) return;
    expected_by_cat[top].insert(Lower(StripDisabledSuffix(rest)));
}

int PruneObsoleteManagedFiles(const std::filesystem::path& game_dir,
                              const std::map<std::string, std::set<std::string>>& expected_by_cat,
                              const std::map<std::string, std::set<std::string>>& old_modpack_files) {
    int removed = 0;
    std::error_code ec;
    for (const char* cat_cstr : {"mods", "resourcepacks", "shaderpacks"}) {
        std::string cat(cat_cstr);
        auto dir = game_dir / cat;
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;

        auto old_it = old_modpack_files.find(cat);
        if (old_it == old_modpack_files.end() || old_it->second.empty()) continue;

        auto exp_it = expected_by_cat.find(cat);
        const bool has_expected = (exp_it != expected_by_cat.end() && !exp_it->second.empty());

        // Only prune files that were owned by the previous modpack version and dropped in the new version.
        // Any extra mods, resource packs, or shaders added by the user on top are preserved untouched!
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fname = entry.path().filename().string();
            std::string base_low = Lower(StripDisabledSuffix(fname));
            if (old_it->second.count(base_low) == 0) continue;
            if (has_expected && exp_it->second.count(base_low) > 0) continue;

            std::error_code rm_ec;
            if (std::filesystem::remove(entry.path(), rm_ec) && !rm_ec) {
                ++removed;
            }
        }
    }
    return removed;
}

int CurseForgeClassId(const std::string& project_type) {
    std::string t = Lower(project_type);
    if (t == "modpack") return 4471;
    if (t == "resourcepack") return 12;
    if (t == "shader") return 6552;
    if (t == "datapack") return 6945;
    return 6; // Mods
}

int CurseForgeLoaderType(const std::string& loader) {
    std::string l = Lower(loader);
    if (l == "forge") return 1;
    if (l == "fabric") return 4;
    if (l == "quilt") return 5;
    if (l == "neoforge") return 6;
    return 0; // Any
}

std::filesystem::path SubfolderForProjectType(const std::filesystem::path& game_dir, const std::string& project_type) {
    std::string t = Lower(project_type);
    if (t == "plugin" || t == "plugins") return game_dir / "plugins";
    if (t == "resourcepack") return game_dir / "resourcepacks";
    if (t == "shader") return game_dir / "shaderpacks";
    return game_dir / "mods";
}

// Read a single entry from an open miniz archive into a std::string
bool ReadZipEntryText(mz_zip_archive& zip, const char* entry_name, std::string& out_text) {
    int idx = mz_zip_reader_locate_file(&zip, entry_name, nullptr, 0);
    if (idx < 0) return false;
    size_t sz = 0;
    void* ptr = mz_zip_reader_extract_to_heap(&zip, static_cast<mz_uint>(idx), &sz, 0);
    if (!ptr) return false;
    out_text.assign(static_cast<const char*>(ptr), sz);
    mz_free(ptr);
    return true;
}

// Extract entries starting with `prefix` (e.g. "overrides/") into `dest_dir` with prefix stripped
bool ExtractZipPrefix(mz_zip_archive& zip,
                      const std::string& prefix,
                      const std::filesystem::path& dest_dir,
                      std::string& out_error,
                      bool preserve_user_settings = false,
                      std::map<std::string, std::set<std::string>>* out_managed_files = nullptr) {
    std::error_code ec;
    std::filesystem::create_directories(dest_dir, ec);
    const auto canonical_dest = std::filesystem::weakly_canonical(dest_dir, ec);

    mz_uint num_files = mz_zip_reader_get_num_files(&zip);
    for (mz_uint i = 0; i < num_files; ++i) {
        mz_zip_archive_file_stat stat{};
        if (!mz_zip_reader_file_stat(&zip, i, &stat)) continue;

        std::string entry(stat.m_filename);
        std::replace(entry.begin(), entry.end(), '\\', '/');
        if (entry.rfind(prefix, 0) != 0) continue;

        std::string rel = entry.substr(prefix.size());
        while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
        if (rel.empty() || rel.find("..") != std::string::npos) continue;

        auto target = std::filesystem::weakly_canonical(dest_dir / rel, ec);
        if (target.string().rfind(canonical_dest.string(), 0) != 0) continue;

        if (mz_zip_reader_is_file_a_directory(&zip, i)) {
            std::filesystem::create_directories(target, ec);
            continue;
        }

        if (out_managed_files) {
            RecordManagedFile(rel, *out_managed_files);
        }

        if (preserve_user_settings) {
            std::string rel_low = Lower(rel);
            if ((rel_low == "options.txt" || rel_low == "servers.dat" ||
                 rel_low == "optionsof.txt" || rel_low == "optionsshaders.txt") &&
                std::filesystem::exists(target, ec)) {
                continue;
            }
            // If user disabled an override-bundled mod/pack, write updated file back to .disabled
            auto dis_target = target;
            dis_target += ".disabled";
            if (!std::filesystem::exists(target, ec) && std::filesystem::exists(dis_target, ec)) {
                target = dis_target;
            }
        }

        std::filesystem::create_directories(target.parent_path(), ec);
        if (!mz_zip_reader_extract_to_file(&zip, i, target.string().c_str(), 0)) {
            out_error = "Failed to extract modpack override file: " + rel;
            return false;
        }
    }
    return true;
}

struct PackDownloadTask {
    std::string url;
    std::string sha1;
    uint64_t expected_size = 0;
    bool preserve_disabled_dest = false;
    std::filesystem::path dest;
    std::map<std::string, std::string> headers;
};

bool DownloadTasksParallel(const std::vector<PackDownloadTask>& tasks,
                           ModProgressCallback on_progress,
                           const std::atomic<bool>& cancel_flag,
                           int base_pct,
                           int span_pct,
                           std::string& out_error,
                           int* out_kept = nullptr,
                           int* out_downloaded = nullptr) {
    if (out_kept) *out_kept = 0;
    if (out_downloaded) *out_downloaded = 0;
    if (tasks.empty()) return true;

    std::atomic<size_t> next_idx{0};
    std::atomic<size_t> done_cnt{0};
    std::atomic<int> kept_cnt{0};
    std::atomic<int> dl_cnt{0};
    std::atomic<bool> failed{false};
    std::mutex err_mtx;
    std::string first_err;

    const size_t total = tasks.size();
    const size_t num_threads = std::min<size_t>(8, total);
    std::vector<std::thread> workers;
    workers.reserve(num_threads);

    for (size_t t = 0; t < num_threads; ++t) {
        workers.emplace_back([&]() {
            while (!failed.load() && !cancel_flag.load()) {
                size_t i = next_idx.fetch_add(1);
                if (i >= total) break;

                const auto& item = tasks[i];
                std::error_code ec;

                std::filesystem::path actual_dest = item.dest;
                if (item.preserve_disabled_dest) {
                    auto dis_dest = item.dest;
                    dis_dest += ".disabled";
                    if (!std::filesystem::exists(item.dest, ec) && std::filesystem::exists(dis_dest, ec)) {
                        actual_dest = dis_dest;
                    }
                }

                bool already_ok = false;
                if (std::filesystem::exists(actual_dest, ec) && std::filesystem::is_regular_file(actual_dest, ec)) {
                    if (!item.sha1.empty()) {
                        auto h = crypto::Sha1FileHex(actual_dest);
                        if (h && Lower(*h) == Lower(item.sha1)) {
                            already_ok = true;
                        }
                    } else if (item.expected_size > 0) {
                        auto fsz = std::filesystem::file_size(actual_dest, ec);
                        if (!ec && fsz == item.expected_size) {
                            already_ok = true;
                        }
                    } else if (item.preserve_disabled_dest) {
                        auto fsz = std::filesystem::file_size(actual_dest, ec);
                        if (!ec && fsz > 0) {
                            already_ok = true;
                        }
                    }
                }

                if (already_ok) {
                    kept_cnt.fetch_add(1);
                } else {
                    std::string dl_err;
                    if (!http::Client::DownloadFile(item.url, actual_dest, dl_err, nullptr, &cancel_flag, item.headers, item.sha1, item.expected_size)) {
                        failed.store(true);
                        std::lock_guard<std::mutex> lk(err_mtx);
                        if (first_err.empty()) first_err = dl_err;
                        break;
                    }
                    dl_cnt.fetch_add(1);
                }

                size_t finished = done_cnt.fetch_add(1) + 1;
                if (on_progress) {
                    int pct = base_pct + static_cast<int>((static_cast<double>(finished) / static_cast<double>(total)) * span_pct);
                    std::string fname = item.dest.filename().string();
                    std::string verb = already_ok ? "Verified unchanged" : "Downloading";
                    on_progress(verb + " (" + std::to_string(finished) + "/" + std::to_string(total) + "): " + fname, pct);
                }
            }
        });
    }

    for (auto& w : workers) {
        if (w.joinable()) w.join();
    }

    if (out_kept) *out_kept = kept_cnt.load();
    if (out_downloaded) *out_downloaded = dl_cnt.load();

    if (cancel_flag.load()) {
        out_error = "Modpack installation cancelled.";
        return false;
    }
    if (failed.load()) {
        out_error = first_err.empty() ? "Failed to download one or more modpack files." : first_err;
        return false;
    }
    return true;
}

bool SelectModrinthVersionFile(const std::string& project_id,
                               const std::string& project_type,
                               const std::string& mc_version,
                               const std::string& loader,
                               std::string& out_url,
                               std::string& out_filename,
                               std::string& out_error,
                               const std::string& specific_version_id = "",
                               std::string* out_version_id = nullptr,
                               std::string* out_version_number = nullptr,
                               std::vector<std::pair<std::string, std::string>>* out_required_deps = nullptr,
                          std::string* out_sha1 = nullptr) {
    auto extract_mr_deps = [&](const json& ver) {
        if (!out_required_deps) return;
        out_required_deps->clear();
        if (!ver.contains("dependencies") || !ver["dependencies"].is_array()) return;
        for (const auto& d : ver["dependencies"]) {
            if (!d.is_object()) continue;
            std::string dtype = (d.contains("dependency_type") && d["dependency_type"].is_string())
                                    ? Lower(d["dependency_type"].get<std::string>()) : "";
            if (dtype != "required") continue;
            std::string dpid = (d.contains("project_id") && d["project_id"].is_string())
                                   ? d["project_id"].get<std::string>() : "";
            std::string dvid = (d.contains("version_id") && d["version_id"].is_string())
                                   ? d["version_id"].get<std::string>() : "";
            if (dpid.empty() && !dvid.empty()) {
                auto dv = http::Client::Get("https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(dvid));
                if (dv.Ok()) {
                    try {
                        auto dvj = json::parse(dv.body);
                        if (dvj.contains("project_id") && dvj["project_id"].is_string()) {
                            dpid = dvj["project_id"].get<std::string>();
                        }
                    } catch (...) {}
                }
            }
            if (!dpid.empty()) {
                out_required_deps->push_back({dpid, dvid});
            }
        }
    };

    if (!specific_version_id.empty()) {
        auto vresp = http::Client::Get("https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(specific_version_id));
        if (!vresp.Ok()) {
            out_error = "Could not fetch Modrinth version '" + specific_version_id + "'.";
            return false;
        }
        try {
            auto ver = json::parse(vresp.body);
            if (!ver.contains("files") || !ver["files"].is_array() || ver["files"].empty()) {
                out_error = "Selected Modrinth version has no downloadable files.";
                return false;
            }
            const json* chosen = &ver["files"][0];
            for (const auto& f : ver["files"]) {
                if (f.value("primary", false)) { chosen = &f; break; }
            }
            out_url = chosen->value("url", "");
            if (out_sha1 && chosen->contains("hashes") && (*chosen)["hashes"].is_object())
                *out_sha1 = (*chosen)["hashes"].value("sha1", "");
            out_filename = chosen->value("filename", "");
            if (out_version_id) *out_version_id = ver.value("id", specific_version_id);
            if (out_version_number) *out_version_number = ver.value("version_number", "");
            extract_mr_deps(ver);
            return !out_url.empty() && !out_filename.empty();
        } catch (const std::exception& e) {
            out_error = std::string("Invalid Modrinth version JSON: ") + e.what();
            return false;
        }
    }

    auto fetch_versions = [&](bool filter_ver, bool filter_loader) -> http::Response {
        std::string url = "https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(project_id) + "/version?";
        bool has_q = false;
        if (filter_ver && !mc_version.empty() && mc_version != "-" && mc_version != "Any") {
            json v_arr = json::array({mc_version});
            url += "game_versions=" + http::Client::UrlEncode(v_arr.dump());
            has_q = true;
        }
        std::string l = Lower(loader);
        std::string pt = Lower(project_type);
        if (filter_loader && pt == "datapack") {
            json l_arr = json::array({"datapack"});
            if (has_q) url += "&";
            url += "loaders=" + http::Client::UrlEncode(l_arr.dump());
        } else if (filter_loader && (pt == "mod" || pt == "modpack") &&
                   !l.empty() && l != "vanilla" && l != "any") {
            json l_arr = json::array({l});
            if (has_q) url += "&";
            url += "loaders=" + http::Client::UrlEncode(l_arr.dump());
        }
        return http::Client::Get(url);
    };

    auto resp = fetch_versions(true, true);
    json arr = json::array();
    if (resp.Ok()) {
        try { arr = json::parse(resp.body); } catch (...) {}
    }
    // Fallback if strict loader+version had 0 builds (e.g. resourcepack/shader/datapack or compatible minor release)
    if (!arr.is_array() || arr.empty()) {
        resp = fetch_versions(false, Lower(project_type) == "datapack");
        if (resp.Ok()) {
            try { arr = json::parse(resp.body); } catch (...) {}
        }
    }
    if (!arr.is_array() || arr.empty()) {
        resp = fetch_versions(true, false);
        if (resp.Ok()) {
            try { arr = json::parse(resp.body); } catch (...) {}
        }
    }
    if ((!arr.is_array() || arr.empty()) &&
        (Lower(project_type) == "resourcepack" || Lower(project_type) == "shader" || Lower(project_type) == "datapack")) {
        resp = fetch_versions(false, false);
        if (resp.Ok()) {
            try { arr = json::parse(resp.body); } catch (...) {}
        }
    }

    if (!arr.is_array() || arr.empty()) {
        out_error = "No compatible Modrinth release found for Minecraft " + mc_version +
                    (Lower(project_type) == "mod" ? (" (" + loader + "). Make sure the instance uses Fabric, Quilt, Forge, or NeoForge for mods!") : ".");
        return false;
    }

    const auto& ver = arr[0];
    if (!ver.contains("files") || !ver["files"].is_array() || ver["files"].empty()) {
        out_error = "Modrinth version entry contains no downloadable files.";
        return false;
    }

    const json* chosen = &ver["files"][0];
    for (const auto& f : ver["files"]) {
        if (f.value("primary", false)) {
            chosen = &f;
            break;
        }
    }

    out_url = chosen->value("url", "");
    if (out_sha1 && chosen->contains("hashes") && (*chosen)["hashes"].is_object())
        *out_sha1 = (*chosen)["hashes"].value("sha1", "");
    out_filename = chosen->value("filename", "");
    if (out_version_id) *out_version_id = ver.value("id", "");
    if (out_version_number) *out_version_number = ver.value("version_number", "");
    extract_mr_deps(ver);
    if (out_url.empty() || out_filename.empty()) {
        out_error = "Modrinth file entry missing download URL.";
        return false;
    }
    return true;
}

std::string BuildForgeCdnFallbackUrl(int file_id, const std::string& file_name) {
    if (file_id <= 0 || file_name.empty()) return {};
    std::string id_str = std::to_string(file_id);
    if (id_str.size() < 4) return {};
    std::string part1 = id_str.substr(0, 4);
    std::string part2 = id_str.substr(4);
    while (part2.size() > 1 && part2.front() == '0') part2.erase(part2.begin());
    return "https://edge.forgecdn.net/files/" + part1 + "/" + part2 + "/" + http::Client::UrlEncode(file_name);
}

bool SelectCurseForgeFile(const std::string& project_id,
                          const std::string& project_type,
                          const std::string& mc_version,
                          const std::string& loader,
                          const std::string& cf_api_key,
                          std::string& out_url,
                          std::string& out_filename,
                          std::string& out_error,
                          const std::string& specific_version_id = "",
                          std::string* out_version_id = nullptr,
                          std::string* out_version_number = nullptr,
                          std::vector<std::pair<std::string, std::string>>* out_required_deps = nullptr,
                          std::string* out_sha1 = nullptr) {
    auto extract_cf_deps = [&](const json& f) {
        if (out_sha1 && f.contains("hashes") && f["hashes"].is_array()) {
            for (const auto& hash : f["hashes"]) {
                if (hash.value("algo", 0) == 1) *out_sha1 = hash.value("value", "");
            }
        }
        if (!out_required_deps) return;
        out_required_deps->clear();
        if (!f.contains("dependencies") || !f["dependencies"].is_array()) return;
        for (const auto& d : f["dependencies"]) {
            if (!d.is_object()) continue;
            // CurseForge relationType 3 = RequiredDependency
            if (d.value("relationType", 0) == 3) {
                int mid = d.value("modId", 0);
                if (mid > 0) out_required_deps->push_back({std::to_string(mid), ""});
            }
        }
    };

    if (cf_api_key.empty()) {
        out_error = "CurseForge requires an API key. Paste your CurseForge Eternal API key in Settings, or switch platform to Modrinth.";
        return false;
    }

    if (!specific_version_id.empty()) {
        std::string furl = "https://api.curseforge.com/v1/mods/" + http::Client::UrlEncode(project_id) +
                           "/files/" + http::Client::UrlEncode(specific_version_id);
        auto fresp = http::Client::Get(furl, {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
        if (!fresp.Ok()) {
            out_error = "CurseForge file lookup failed (HTTP " + std::to_string(fresp.status_code) + ").";
            return false;
        }
        try {
            auto j = json::parse(fresp.body);
            const auto& f = j.at("data");
            int fid = f.value("id", 0);
            out_filename = f.value("fileName", "");
            out_url = f["downloadUrl"].is_string() ? f["downloadUrl"].get<std::string>() : "";
            if (out_url.empty()) out_url = BuildForgeCdnFallbackUrl(fid, out_filename);
            if (out_version_id) *out_version_id = std::to_string(fid);
            if (out_version_number) *out_version_number = f.value("displayName", out_filename);
            extract_cf_deps(f);
            return !out_url.empty() && !out_filename.empty();
        } catch (const std::exception& e) {
            out_error = std::string("Invalid CurseForge file JSON: ") + e.what();
            return false;
        }
    }

    std::string url = "https://api.curseforge.com/v1/mods/" + http::Client::UrlEncode(project_id) + "/files?pageSize=20";
    if (!mc_version.empty() && mc_version != "-" && mc_version != "Any") {
        url += "&gameVersion=" + http::Client::UrlEncode(mc_version);
    }
    int lt = (Lower(project_type) == "mod" || Lower(project_type) == "modpack") ? CurseForgeLoaderType(loader) : 0;
    if (lt > 0) {
        url += "&modLoaderType=" + std::to_string(lt);
    }

    auto resp = http::Client::Get(url, {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
    if (!resp.Ok()) {
        out_error = "CurseForge files request failed (HTTP " + std::to_string(resp.status_code) + ").";
        return false;
    }

    try {
        auto j = json::parse(resp.body);
        if (!j.contains("data") || !j["data"].is_array() || j["data"].empty()) {
            out_error = "No compatible CurseForge files found for Minecraft " + mc_version + ".";
            return false;
        }
        const auto& f = j["data"][0];
        int fid = f.value("id", 0);
        out_filename = f.value("fileName", "");
        out_url = f["downloadUrl"].is_string() ? f["downloadUrl"].get<std::string>() : "";
        if (out_url.empty()) {
            out_url = BuildForgeCdnFallbackUrl(fid, out_filename);
        }
        if (out_version_id) *out_version_id = std::to_string(fid);
        if (out_version_number) *out_version_number = f.value("displayName", out_filename);
        extract_cf_deps(f);
        if (out_url.empty() || out_filename.empty()) {
            out_error = "This CurseForge project disallows third-party launcher downloads.";
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid CurseForge file JSON: ") + e.what();
        return false;
    }
}

int CurseForgeCategoryId(const std::string& project_type, const std::string& cat_raw) {
    const std::string pt = Lower(project_type);
    const std::string c = Lower(cat_raw);
    if (pt == "modpack") {
        if (c == "optimization") return 4481; // Small / Light
        if (c == "technology")   return 4472;
        if (c == "magic")        return 4473;
        if (c == "adventure")    return 4475;
        if (c == "exploration")  return 4476;
        if (c == "quests")       return 4478;
        if (c == "combat")       return 4483;
        if (c == "multiplayer")  return 4484;
        if (c == "vanilla-like") return 5128; // Vanilla+
        if (c == "challenging")  return 4479; // Hardcore
        return 0;
    }
    if (pt == "resourcepack") {
        if (c == "realistic")    return 400;
        if (c == "medieval")     return 402;
        if (c == "modded")       return 4465;
        if (c == "simplistic")   return 393;
        if (c == "vanilla-like") return 403;
        if (c == "animated")     return 404;
        if (c == "themed")       return 401;
        return 0;
    }
    if (pt == "shader") {
        if (c == "realistic")    return 6553;
        if (c == "fantasy")      return 6554;
        if (c == "vanilla-like") return 6555;
        return 0;
    }
    if (pt == "datapack") {
        return 0;
    }
    // Default: Mods (classId=6)
    if (c == "optimization")   return 6814; // Performance
    if (c == "technology")     return 412;
    if (c == "magic")          return 419;
    if (c == "adventure")      return 422;
    if (c == "worldgen")       return 406;
    if (c == "storage")        return 420;
    if (c == "mobs")           return 411;
    if (c == "decoration")     return 424;
    if (c == "equipment")      return 434;
    if (c == "food")           return 436;
    if (c == "library")        return 421;
    if (c == "utility")        return 5191;
    if (c == "transportation") return 414;
    if (c == "social")         return 435;
    if (c == "economy")        return 6945;
    return 0;
}

} // namespace

bool ModPlatform::SearchProjects(const std::string& platform,
                                 const std::string& query,
                                 const std::string& project_type,
                                 const std::string& mc_version,
                                 const std::string& loader,
                                 const std::string& cf_api_key,
                                 std::vector<ModSearchHit>& out_hits,
                                 std::string& out_error,
                                 const std::string& sort_by,
                                 int page,
                                 int page_size,
                                 int* out_total_hits,
                                 const std::vector<std::string>& categories,
                                 const std::string& environment) {
    out_hits.clear();
    if (out_total_hits) *out_total_hits = 0;

    std::string plat = Lower(platform);
    std::string pt = Lower(project_type);
    if (pt.empty()) pt = "mod";
    std::string sort_low = Lower(sort_by);
    int limit = std::clamp(page_size, 5, 50);
    int safe_page = std::max(1, page);
    int offset = (safe_page - 1) * limit;

    if (plat == "curseforge") {
        if (cf_api_key.empty()) {
            out_error = "Enter a CurseForge Eternal API key in Settings -> CurseForge API Key to browse CurseForge, or use Modrinth (no key needed).";
            return false;
        }

        // CurseForge API hard cap: index + pageSize <= 10000
        if (offset + limit > 10000) {
            offset = std::max(0, 10000 - limit);
        }

        // CurseForge ModsSearchSortField: 1=Featured, 2=Popularity, 3=LastUpdated, 4=Name, 5=Author, 6=TotalDownloads, 11=ReleasedDate
        int cf_sort_field = 2; // Popularity default
        std::string cf_sort_order = "desc";
        if (sort_low == "featured" || sort_low == "1") {
            cf_sort_field = 1;
        } else if (sort_low == "popularity" || sort_low == "2" || sort_low == "relevance") {
            cf_sort_field = 2;
        } else if (sort_low == "updated" || sort_low == "last_updated" || sort_low == "3") {
            cf_sort_field = 3;
        } else if (sort_low == "name" || sort_low == "4") {
            cf_sort_field = 4;
            cf_sort_order = "asc";
        } else if (sort_low == "author" || sort_low == "5") {
            cf_sort_field = 5;
            cf_sort_order = "asc";
        } else if (sort_low == "downloads" || sort_low == "total_downloads" || sort_low == "6") {
            cf_sort_field = 6;
        } else if (sort_low == "newest" || sort_low == "released" || sort_low == "release_date" || sort_low == "11") {
            cf_sort_field = 11;
        }

        std::string url = "https://api.curseforge.com/v1/mods/search?gameId=432"
                          "&classId=" + std::to_string(CurseForgeClassId(pt)) +
                          "&sortField=" + std::to_string(cf_sort_field) +
                          "&sortOrder=" + cf_sort_order +
                          "&pageSize=" + std::to_string(limit) +
                          "&index=" + std::to_string(offset) +
                          "&searchFilter=" + http::Client::UrlEncode(query);
        if (!mc_version.empty() && mc_version != "-" && mc_version != "Any") {
            url += "&gameVersion=" + http::Client::UrlEncode(mc_version);
        }
        int lt = (pt == "mod" || pt == "modpack") ? CurseForgeLoaderType(loader) : 0;
        if (lt > 0) {
            url += "&modLoaderType=" + std::to_string(lt);
        }
        std::vector<int> cf_cat_ids;
        for (const auto& cat : categories) {
            int cid = CurseForgeCategoryId(pt, cat);
            if (cid > 0 && std::find(cf_cat_ids.begin(), cf_cat_ids.end(), cid) == cf_cat_ids.end()) {
                cf_cat_ids.push_back(cid);
            }
        }
        if (cf_cat_ids.size() == 1) {
            url += "&categoryId=" + std::to_string(cf_cat_ids[0]);
        } else if (cf_cat_ids.size() > 1) {
            json cid_arr = json::array();
            for (int cid : cf_cat_ids) cid_arr.push_back(cid);
            url += "&categoryIds=" + http::Client::UrlEncode(cid_arr.dump());
        }

        auto resp = http::Client::Get(url, {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = resp.error.empty()
                            ? ("CurseForge search failed (HTTP " + std::to_string(resp.status_code) + "). Check your API key in Settings.")
                            : resp.error;
            return false;
        }

        try {
            auto j = json::parse(resp.body);
            if (out_total_hits && j.contains("pagination") && j["pagination"].is_object()) {
                int raw_total = j["pagination"].value("totalCount", 0);
                // CurseForge enforces index + pageSize <= 10000
                *out_total_hits = std::clamp(raw_total, 0, 10000);
            }
            if (j.contains("data") && j["data"].is_array()) {
                for (const auto& m : j["data"]) {
                    ModSearchHit hit;
                    hit.platform = "curseforge";
                    hit.project_id = std::to_string(m.value("id", 0));
                    hit.slug = m.value("slug", "");
                    hit.title = m.value("name", "Untitled");
                    hit.summary = m.value("summary", "");
                    hit.project_type = pt;
                    hit.downloads = static_cast<uint64_t>(m.value("downloadCount", 0.0));
                    if (m.contains("authors") && m["authors"].is_array() && !m["authors"].empty()) {
                        hit.author = m["authors"][0].value("name", "");
                    }
                    if (m.contains("logo") && m["logo"].is_object() && m["logo"]["thumbnailUrl"].is_string()) {
                        hit.icon_url = m["logo"]["thumbnailUrl"].get<std::string>();
                    }
                    out_hits.push_back(std::move(hit));
                }
            }
            return true;
        } catch (const std::exception& e) {
            out_error = std::string("Failed to parse CurseForge search JSON: ") + e.what();
            return false;
        }
    }

    // Default: Modrinth API v2
    json facets = json::array();
    if (pt == "datapack") {
        // On Modrinth v2, Data Packs are indexed under project_type:mod with categories:datapack
        facets.push_back(json::array({"categories:datapack"}));
    } else {
        facets.push_back(json::array({"project_type:" + pt}));
    }
    if (!mc_version.empty() && mc_version != "-" && mc_version != "Any") {
        facets.push_back(json::array({"versions:" + mc_version}));
    }
    std::string l = Lower(loader);
    if ((pt == "mod" || pt == "modpack") && !l.empty() && l != "vanilla" && l != "any") {
        facets.push_back(json::array({"categories:" + l}));
    }
    for (const auto& cat : categories) {
        std::string c = Lower(cat);
        if (!c.empty() && c != "any") {
            facets.push_back(json::array({"categories:" + c}));
        }
    }
    std::string env = Lower(environment);
    if (env == "client") {
        facets.push_back(json::array({"client_side:required", "client_side:optional"}));
    } else if (env == "server") {
        facets.push_back(json::array({"server_side:required", "server_side:optional"}));
    } else if (env == "client_only") {
        facets.push_back(json::array({"client_side:required", "client_side:optional"}));
        facets.push_back(json::array({"server_side:unsupported"}));
    } else if (env == "server_only") {
        facets.push_back(json::array({"server_side:required", "server_side:optional"}));
        facets.push_back(json::array({"client_side:unsupported"}));
    }

    std::string mr_index = "downloads";
    if (sort_low == "relevance") {
        mr_index = "relevance";
    } else if (sort_low == "newest" || sort_low == "release_date") {
        mr_index = "newest";
    } else if (sort_low == "updated") {
        mr_index = "updated";
    } else if (sort_low == "downloads" || sort_low.empty()) {
        mr_index = "downloads";
    }

    std::string url = "https://api.modrinth.com/v2/search?limit=" + std::to_string(limit) +
                      "&offset=" + std::to_string(offset) +
                      "&index=" + mr_index +
                      "&query=" + http::Client::UrlEncode(query) +
                      "&facets=" + http::Client::UrlEncode(facets.dump());

    auto resp = http::Client::Get(url);
    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Modrinth search failed (HTTP " + std::to_string(resp.status_code) + ")")
                        : resp.error;
        return false;
    }

    try {
        auto j = json::parse(resp.body);
        if (out_total_hits) {
            *out_total_hits = std::max(0, j.value("total_hits", 0));
        }
        if (j.contains("hits") && j["hits"].is_array()) {
            for (const auto& h : j["hits"]) {
                ModSearchHit hit;
                hit.platform = "modrinth";
                hit.project_id = h.value("project_id", "");
                hit.slug = h.value("slug", "");
                hit.title = h.value("title", "Untitled");
                hit.author = h.value("author", "");
                hit.summary = h.value("description", "");
                hit.icon_url = h["icon_url"].is_string() ? h["icon_url"].get<std::string>() : "";
                hit.project_type = (pt == "datapack") ? "datapack" : h.value("project_type", pt);
                hit.downloads = h.value("downloads", static_cast<uint64_t>(0));
                if (!hit.project_id.empty()) {
                    out_hits.push_back(std::move(hit));
                }
            }
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Modrinth search JSON: ") + e.what();
        return false;
    }
}

std::string ModPlatform::CategoryForProjectType(const std::string& project_type) {
    std::string t = Lower(project_type);
    if (t == "plugin" || t == "plugins") return "plugins";
    if (t == "resourcepack" || t == "resourcepacks") return "resourcepacks";
    if (t == "shader" || t == "shaders" || t == "shaderpacks") return "shaderpacks";
    return "mods";
}

std::string ModPlatform::ProjectTypeForCategory(const std::string& category) {
    std::string c = Lower(category);
    if (c == "plugins" || c == "plugin") return "plugin";
    if (c == "resourcepacks" || c == "resourcepack") return "resourcepack";
    if (c == "shaderpacks" || c == "shaders" || c == "shader") return "shader";
    return "mod";
}

namespace {

std::filesystem::path ContentManifestPath(const std::filesystem::path& instance_game_dir) {
    // Client instances pass "<instance_root>/.minecraft"; their manifest lives at "<instance_root>/blaze-content.json".
    // Dedicated servers pass "<server_root>" directly, so keep each server's manifest strictly isolated inside "<server_root>/blaze-content.json".
    std::string leaf_low = Lower(instance_game_dir.filename().string());
    if (leaf_low == ".minecraft" || leaf_low == "minecraft") {
        auto parent = instance_game_dir.parent_path();
        if (!parent.empty()) return parent / "blaze-content.json";
    }
    return instance_game_dir / "blaze-content.json";
}

std::filesystem::path ModpackFilesManifestPath(const std::filesystem::path& instance_game_dir) {
    auto parent = instance_game_dir.parent_path();
    return (parent.empty() ? instance_game_dir : parent) / "blaze-modpack-files.json";
}

bool ContentFileExistsOnDisk(const std::filesystem::path& game_dir,
                             const std::string& category,
                             const std::string& base_name,
                             std::filesystem::path* out_actual_path = nullptr) {
    if (base_name.empty()) return false;
    auto folder = game_dir / category;
    std::error_code ec;
    auto p1 = folder / base_name;
    if (std::filesystem::exists(p1, ec) && std::filesystem::is_regular_file(p1, ec)) {
        if (out_actual_path) *out_actual_path = p1;
        return true;
    }
    auto p2 = folder / (base_name + ".disabled");
    if (std::filesystem::exists(p2, ec) && std::filesystem::is_regular_file(p2, ec)) {
        if (out_actual_path) *out_actual_path = p2;
        return true;
    }
    return false;
}

} // namespace

ModPlatform::ModpackFileMap ModPlatform::LoadModpackFilesManifest(const std::filesystem::path& instance_game_dir) {
    ModpackFileMap out;
    auto mf_path = ModpackFilesManifestPath(instance_game_dir);
    std::ifstream ifs(mf_path, std::ios::binary);
    if (!ifs) return out;
    try {
        auto j = json::parse(ifs);
        for (const char* cat : {"mods", "resourcepacks", "shaderpacks"}) {
            if (j.contains(cat) && j[cat].is_array()) {
                for (const auto& v : j[cat]) {
                    if (v.is_string()) {
                        std::string s = Lower(StripDisabledSuffix(v.get<std::string>()));
                        if (!s.empty()) out[cat].insert(std::move(s));
                    }
                }
            }
        }
    } catch (...) {}
    return out;
}

void ModPlatform::SaveModpackFilesManifest(const std::filesystem::path& instance_game_dir,
                                           const ModpackFileMap& files) {
    auto mf_path = ModpackFilesManifestPath(instance_game_dir);
    std::error_code ec;
    std::filesystem::create_directories(mf_path.parent_path(), ec);
    json j = json::object();
    for (const char* cat : {"mods", "resourcepacks", "shaderpacks"}) {
        json arr = json::array();
        if (auto it = files.find(cat); it != files.end()) {
            for (const auto& f : it->second) arr.push_back(f);
        }
        j[cat] = std::move(arr);
    }
    std::ofstream ofs(mf_path, std::ios::binary | std::ios::trunc);
    if (ofs) ofs << j.dump(2);
}

ModPlatform::ModpackFileMap ModPlatform::EnsureModpackFilesManifest(const std::filesystem::path& instance_game_dir) {
    auto mf_path = ModpackFilesManifestPath(instance_game_dir);
    std::error_code ec;
    if (std::filesystem::exists(mf_path, ec)) {
        return LoadModpackFilesManifest(instance_game_dir);
    }
    // Backfill once for already-installed modpacks created prior to per-item ownership tracking
    ModpackFileMap seeded;
    for (const char* cat : {"mods", "resourcepacks", "shaderpacks"}) {
        auto dir = instance_game_dir / cat;
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string base = Lower(StripDisabledSuffix(entry.path().filename().string()));
            if (!base.empty()) seeded[cat].insert(std::move(base));
        }
    }
    SaveModpackFilesManifest(instance_game_dir, seeded);
    return seeded;
}

bool ModPlatform::IsModpackManagedFile(const ModpackFileMap& manifest,
                                       const std::string& category,
                                       const std::string& file_name) {
    if (file_name.empty()) return false;
    auto it = manifest.find(Lower(category));
    if (it == manifest.end()) return false;
    return it->second.count(Lower(StripDisabledSuffix(file_name))) > 0;
}

std::vector<InstalledContentMeta> ModPlatform::LoadContentManifest(const std::filesystem::path& instance_game_dir) {
    std::vector<InstalledContentMeta> out;
    auto mf_path = ContentManifestPath(instance_game_dir);
    std::ifstream ifs(mf_path, std::ios::binary);
    if (!ifs) return out;

    try {
        auto j = json::parse(ifs);
        if (!j.contains("items") || !j["items"].is_array()) return out;
        for (const auto& it : j["items"]) {
            InstalledContentMeta m;
            m.category = it.value("category", "mods");
            m.platform = Lower(it.value("platform", ""));
            m.project_id = it.value("project_id", "");
            m.slug = it.value("slug", "");
            m.title = it.value("title", "");
            m.author = it.value("author", "");
            m.icon_url = it.value("icon_url", "");
            m.version_id = it.value("version_id", "");
            m.version_number = it.value("version_number", "");
            m.file_name = StripDisabledSuffix(it.value("file_name", ""));
            m.sha1 = Lower(it.value("sha1", ""));
            m.installed_loader = Lower(it.value("installed_loader", ""));
            m.pinned = it.value("pinned", false);
            if (!m.file_name.empty() && ContentFileExistsOnDisk(instance_game_dir, m.category, m.file_name)) {
                out.push_back(std::move(m));
            }
        }
    } catch (...) {
    }
    return out;
}

bool ModPlatform::SaveContentManifest(const std::filesystem::path& instance_game_dir,
                                      const std::vector<InstalledContentMeta>& entries) {
    auto mf_path = ContentManifestPath(instance_game_dir);
    std::error_code ec;
    std::filesystem::create_directories(mf_path.parent_path(), ec);

    json arr = json::array();
    for (const auto& m : entries) {
        if (m.file_name.empty()) continue;
        arr.push_back({
            {"category", m.category},
            {"platform", m.platform},
            {"project_id", m.project_id},
            {"slug", m.slug},
            {"title", m.title},
            {"author", m.author},
            {"icon_url", m.icon_url},
            {"version_id", m.version_id},
            {"version_number", m.version_number},
            {"file_name", StripDisabledSuffix(m.file_name)},
            {"sha1", Lower(m.sha1)},
            {"installed_loader", Lower(m.installed_loader)},
            {"pinned", m.pinned},
        });
    }
    json root = {{"schema", 1}, {"items", arr}};
    return files::WriteAtomic(mf_path, root.dump(2));
}

void ModPlatform::SyncAndCheckInstalledContent(const std::filesystem::path& instance_game_dir,
                                               const std::string& mc_version,
                                               const std::string& loader,
                                               const std::string& cf_api_key,
                                               std::vector<InstalledContentMeta>& in_out_entries) {
    // 1. Load persisted manifest and merge any existing runtime metadata
    auto manifest_entries = LoadContentManifest(instance_game_dir);
    if (!in_out_entries.empty()) {
        for (const auto& e : in_out_entries) {
            if (!ContentFileExistsOnDisk(instance_game_dir, e.category, e.file_name)) continue;
            auto it = std::find_if(manifest_entries.begin(), manifest_entries.end(), [&](const InstalledContentMeta& m) {
                return m.category == e.category && Lower(m.file_name) == Lower(e.file_name);
            });
            if (it == manifest_entries.end()) {
                manifest_entries.push_back(e);
            } else {
                const bool keep_pin = it->pinned || e.pinned;
                if (it->project_id.empty() && !e.project_id.empty()) *it = e;
                it->pinned = keep_pin;
            }
        }
    }

    // 2. Scan mods/, resourcepacks/, shaderpacks/ on disk and ensure SHA-1 for every file
    static const char* kCategories[] = {"mods", "resourcepacks", "shaderpacks"};
    std::error_code ec;
    for (const char* cat : kCategories) {
        auto dir = instance_game_dir / cat;
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string raw_name = entry.path().filename().string();
            if (raw_name.empty() || raw_name[0] == '.') continue;
            std::string base_name = StripDisabledSuffix(raw_name);
            auto it = std::find_if(manifest_entries.begin(), manifest_entries.end(), [&](const InstalledContentMeta& m) {
                return m.category == cat && Lower(m.file_name) == Lower(base_name);
            });
            if (it == manifest_entries.end()) {
                InstalledContentMeta m;
                m.category = cat;
                m.file_name = base_name;
                if (auto h = crypto::Sha1FileHex(entry.path())) {
                    m.sha1 = Lower(*h);
                }
                manifest_entries.push_back(std::move(m));
            } else if (it->sha1.empty()) {
                if (auto h = crypto::Sha1FileHex(entry.path())) {
                    it->sha1 = Lower(*h);
                }
            }
        }
    }

    // 3. Identify unknown files via Modrinth batch SHA-1 lookup (POST /v2/version_files)
    json unknown_hashes = json::array();
    std::map<std::string, size_t> hash_to_idx;
    for (size_t i = 0; i < manifest_entries.size(); ++i) {
        auto& m = manifest_entries[i];
        m.has_update = false;
        m.latest_version_id.clear();
        m.latest_version_number.clear();
        if (!m.sha1.empty()) {
            hash_to_idx[m.sha1] = i;
            if (m.project_id.empty()) {
                unknown_hashes.push_back(m.sha1);
            }
        }
    }

    if (!unknown_hashes.empty()) {
        json body = {{"hashes", unknown_hashes}, {"algorithm", "sha1"}};
        auto resp = http::Client::PostJson("https://api.modrinth.com/v2/version_files", body.dump());
        if (resp.Ok()) {
            try {
                auto j = json::parse(resp.body);
                if (j.is_object()) {
                    for (auto& [hkey, ver_obj] : j.items()) {
                        auto it = hash_to_idx.find(Lower(hkey));
                        if (it == hash_to_idx.end() || !ver_obj.is_object()) continue;
                        auto& m = manifest_entries[it->second];
                        m.platform = "modrinth";
                        m.project_id = ver_obj.value("project_id", "");
                        m.version_id = ver_obj.value("id", "");
                        m.version_number = ver_obj.value("version_number", "");
                        if (ver_obj.contains("loaders") && ver_obj["loaders"].is_array() && !ver_obj["loaders"].empty()) {
                            m.installed_loader = Lower(ver_obj["loaders"][0].get<std::string>());
                        }
                    }
                }
            } catch (...) {
            }
        }
    }

    // 3b. Batch fetch Modrinth project metadata (title, slug, icon_url, team -> author)
    json missing_proj_ids = json::array();
    std::set<std::string> seen_pids;
    for (const auto& m : manifest_entries) {
        if (m.platform == "modrinth" && !m.project_id.empty() &&
            (m.icon_url.empty() || m.title.empty() || m.slug.empty() || m.author.empty())) {
            if (seen_pids.insert(m.project_id).second) {
                missing_proj_ids.push_back(m.project_id);
            }
        }
    }
    if (!missing_proj_ids.empty()) {
        std::string purl = "https://api.modrinth.com/v2/projects?ids=" + http::Client::UrlEncode(missing_proj_ids.dump());
        auto presp = http::Client::Get(purl);
        if (presp.Ok()) {
            try {
                auto arr = json::parse(presp.body);
                if (arr.is_array()) {
                    std::map<std::string, json> by_id;
                    json team_ids = json::array();
                    std::set<std::string> seen_teams;
                    std::map<std::string, std::string> pid_to_team;
                    for (const auto& p : arr) {
                        std::string pid = p.value("id", "");
                        if (pid.empty()) continue;
                        by_id[pid] = p;
                        if (p.contains("team") && p["team"].is_string()) {
                            std::string tid = p["team"].get<std::string>();
                            if (!tid.empty()) {
                                pid_to_team[pid] = tid;
                                if (seen_teams.insert(tid).second) {
                                    team_ids.push_back(tid);
                                }
                            }
                        }
                    }

                    // Batch resolve team lead / owner usernames via Modrinth GET /v2/teams?ids=[...]
                    std::map<std::string, std::string> team_to_author;
                    if (!team_ids.empty()) {
                        std::string turl = "https://api.modrinth.com/v2/teams?ids=" + http::Client::UrlEncode(team_ids.dump());
                        auto tresp = http::Client::Get(turl);
                        if (tresp.Ok()) {
                            try {
                                auto tarr = json::parse(tresp.body);
                                if (tarr.is_array()) {
                                    for (const auto& team_members : tarr) {
                                        if (!team_members.is_array() || team_members.empty()) continue;
                                        std::string tid;
                                        std::string best_user;
                                        int best_rank = 999;
                                        int best_order = 999999;
                                        for (const auto& mem : team_members) {
                                            if (!mem.is_object() || !mem.contains("user") || !mem["user"].is_object()) continue;
                                            if (tid.empty() && mem.contains("team_id") && mem["team_id"].is_string()) {
                                                tid = mem["team_id"].get<std::string>();
                                            }
                                            std::string uname = mem["user"].contains("username") && mem["user"]["username"].is_string()
                                                                    ? mem["user"]["username"].get<std::string>() : "";
                                            if (uname.empty()) continue;
                                            std::string role = Lower(mem.contains("role") && mem["role"].is_string()
                                                                         ? mem["role"].get<std::string>() : "");
                                            int rank = 2;
                                            if (role.find("owner") != std::string::npos || role.find("lead") != std::string::npos) rank = 0;
                                            else if (role.find("maintain") != std::string::npos || role.find("dev") != std::string::npos) rank = 1;
                                            int ord = (mem.contains("ordering") && mem["ordering"].is_number_integer())
                                                          ? mem["ordering"].get<int>() : 0;
                                            if (rank < best_rank || (rank == best_rank && ord < best_order)) {
                                                best_rank = rank;
                                                best_order = ord;
                                                best_user = uname;
                                            }
                                        }
                                        if (!tid.empty() && !best_user.empty()) {
                                            team_to_author[tid] = best_user;
                                        }
                                    }
                                }
                            } catch (...) {}
                        }
                    }

                    for (auto& m : manifest_entries) {
                        if (m.platform != "modrinth" || m.project_id.empty()) continue;
                        auto it = by_id.find(m.project_id);
                        if (it == by_id.end()) continue;
                        const auto& p = it->second;
                        if (m.title.empty()) m.title = p.value("title", "");
                        if (m.slug.empty()) m.slug = p.value("slug", "");
                        if (m.icon_url.empty() && p.contains("icon_url") && p["icon_url"].is_string()) {
                            m.icon_url = p["icon_url"].get<std::string>();
                        }
                        if (m.author.empty()) {
                            auto tit = pid_to_team.find(m.project_id);
                            if (tit != pid_to_team.end()) {
                                auto ait = team_to_author.find(tit->second);
                                if (ait != team_to_author.end()) {
                                    m.author = ait->second;
                                }
                            }
                        }
                    }
                }
            } catch (...) {
            }
        }
    }

    // 3c. Batch backfill CurseForge metadata (title, author, icon_url) when API key is configured
    if (!cf_api_key.empty()) {
        json cf_ids = json::array();
        std::set<int> seen_cf;
        for (const auto& m : manifest_entries) {
            if (m.platform == "curseforge" && !m.project_id.empty() &&
                (m.author.empty() || m.title.empty() || m.icon_url.empty())) {
                try {
                    int mid = std::stoi(m.project_id);
                    if (mid > 0 && seen_cf.insert(mid).second) cf_ids.push_back(mid);
                } catch (...) {}
            }
        }
        if (!cf_ids.empty()) {
            json req = {{"modIds", cf_ids}};
            auto cresp = http::Client::PostJson("https://api.curseforge.com/v1/mods", req.dump(), {{"x-api-key", cf_api_key}});
            if (cresp.Ok()) {
                try {
                    auto j = json::parse(cresp.body);
                    if (j.contains("data") && j["data"].is_array()) {
                        std::map<std::string, json> by_id;
                        for (const auto& d : j["data"]) {
                            int mid = d.value("id", 0);
                            if (mid > 0) by_id[std::to_string(mid)] = d;
                        }
                        for (auto& m : manifest_entries) {
                            if (m.platform != "curseforge" || m.project_id.empty()) continue;
                            auto it = by_id.find(m.project_id);
                            if (it == by_id.end()) continue;
                            const auto& d = it->second;
                            if (m.title.empty() && d.contains("name") && d["name"].is_string()) m.title = d["name"].get<std::string>();
                            if (m.slug.empty() && d.contains("slug") && d["slug"].is_string()) m.slug = d["slug"].get<std::string>();
                            if (m.icon_url.empty() && d.contains("logo") && d["logo"].is_object() &&
                                d["logo"].contains("thumbnailUrl") && d["logo"]["thumbnailUrl"].is_string()) {
                                m.icon_url = d["logo"]["thumbnailUrl"].get<std::string>();
                            }
                            if (m.author.empty() && d.contains("authors") && d["authors"].is_array() && !d["authors"].empty()) {
                                const auto& a0 = d["authors"][0];
                                if (a0.is_object() && a0.contains("name") && a0["name"].is_string()) {
                                    m.author = a0["name"].get<std::string>();
                                }
                            }
                        }
                    }
                } catch (...) {}
            }
        }
    }

    // 4. Batch check for updates via Modrinth POST /v2/version_files/update grouped by (category, loader)
    if (!mc_version.empty() && mc_version != "-" && mc_version != "Any") {
        struct UpdateGroup {
            std::vector<std::string> hashes;
            std::vector<std::string> loaders;
        };
        std::map<std::string, UpdateGroup> groups;

        const std::string inst_ldr_low = Lower(loader);
        for (const auto& m : manifest_entries) {
            if (m.platform != "modrinth" || m.sha1.empty() || m.project_id.empty()) continue;
            if (m.category == "mods") {
                std::string eff_ldr = (inst_ldr_low != "vanilla" && !inst_ldr_low.empty())
                                          ? inst_ldr_low
                                          : (!m.installed_loader.empty() ? m.installed_loader : "fabric");
                auto& g = groups["mods:" + eff_ldr];
                if (g.loaders.empty()) g.loaders = {eff_ldr};
                g.hashes.push_back(m.sha1);
            } else if (m.category == "resourcepacks") {
                auto& g = groups["resourcepacks"];
                if (g.loaders.empty()) g.loaders = {"minecraft"};
                g.hashes.push_back(m.sha1);
            } else if (m.category == "shaderpacks") {
                auto& g = groups["shaderpacks"];
                if (g.loaders.empty()) g.loaders = {"iris", "optifine", "canvas"};
                g.hashes.push_back(m.sha1);
            }
        }

        for (const auto& [gkey, grp] : groups) {
            if (grp.hashes.empty()) continue;
            json body = {
                {"hashes", grp.hashes},
                {"algorithm", "sha1"},
                {"loaders", grp.loaders},
                {"game_versions", json::array({mc_version})},
            };
            auto resp = http::Client::PostJson("https://api.modrinth.com/v2/version_files/update", body.dump());
            if (!resp.Ok()) continue;
            try {
                auto j = json::parse(resp.body);
                if (!j.is_object()) continue;
                for (auto& [hkey, latest_obj] : j.items()) {
                    auto it = hash_to_idx.find(Lower(hkey));
                    if (it == hash_to_idx.end() || !latest_obj.is_object()) continue;
                    auto& m = manifest_entries[it->second];
                    std::string lat_id = latest_obj.value("id", "");
                    std::string lat_num = latest_obj.value("version_number", "");
                    if (!lat_id.empty()) {
                        m.latest_version_id = lat_id;
                        m.latest_version_number = lat_num;
                        m.has_update = (!m.version_id.empty() && lat_id != m.version_id);
                    }
                }
            } catch (...) {
            }
        }
    }

    // 5. Check CurseForge tracked items for updates when API key is configured
    if (!cf_api_key.empty() && !mc_version.empty() && mc_version != "-") {
        for (auto& m : manifest_entries) {
            if (m.platform != "curseforge" || m.project_id.empty()) continue;
            std::string dummy_url, dummy_fn, dummy_err, latest_vid, latest_vnum;
            if (SelectCurseForgeFile(m.project_id, ProjectTypeForCategory(m.category), mc_version, loader, cf_api_key,
                                     dummy_url, dummy_fn, dummy_err, "", &latest_vid, &latest_vnum)) {
                m.latest_version_id = latest_vid;
                m.latest_version_number = latest_vnum;
                m.has_update = (!m.version_id.empty() && !latest_vid.empty() && latest_vid != m.version_id);
            }
        }
    }

    // Persist clean manifest (only tracked/hashed entries still on disk)
    SaveContentManifest(instance_game_dir, manifest_entries);
    in_out_entries = std::move(manifest_entries);
}

bool ModPlatform::ResolveMissingRequiredDependencies(const std::string& platform,
                                                     const std::string& project_id,
                                                     const std::string& project_type,
                                                     const std::string& specific_version_id,
                                                     const std::filesystem::path& instance_game_dir,
                                                     const std::string& mc_version,
                                                     const std::string& loader,
                                                     const std::string& cf_api_key,
                                                     std::vector<MissingDependencyInfo>& out_missing,
                                                     std::string& out_error) {
    out_missing.clear();
    const std::string plat = Lower(platform.empty() ? "modrinth" : platform);
    const std::string pt = Lower(project_type.empty() ? "mod" : project_type);

    // 1. Gather already-installed project IDs for this instance (including quick SHA-1 lookup for untracked Modrinth files)
    auto installed = LoadContentManifest(instance_game_dir);
    if (plat == "modrinth") {
        std::set<std::string> tracked_files;
        for (const auto& e : installed) {
            tracked_files.insert(e.category + "/" + Lower(e.file_name));
        }
        json untracked_hashes = json::array();
        static const char* kCats[] = {"mods", "resourcepacks", "shaderpacks"};
        std::error_code ec;
        for (const char* cat : kCats) {
            auto dir = instance_game_dir / cat;
            if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
            for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
                if (!entry.is_regular_file(ec)) continue;
                std::string raw_fn = entry.path().filename().string();
                if (raw_fn.empty() || raw_fn[0] == '.') continue;
                std::string base_fn = StripDisabledSuffix(raw_fn);
                if (tracked_files.count(std::string(cat) + "/" + Lower(base_fn))) continue;
                if (auto h = crypto::Sha1FileHex(entry.path())) {
                    untracked_hashes.push_back(Lower(*h));
                }
            }
        }
        if (!untracked_hashes.empty()) {
            json req = {{"hashes", untracked_hashes}, {"algorithm", "sha1"}};
            auto hresp = http::Client::PostJson("https://api.modrinth.com/v2/version_files", req.dump());
            if (hresp.Ok()) {
                try {
                    auto j = json::parse(hresp.body);
                    if (j.is_object()) {
                        for (auto& [k, vo] : j.items()) {
                            if (vo.is_object() && vo.contains("project_id") && vo["project_id"].is_string()) {
                                InstalledContentMeta tmp;
                                tmp.platform = "modrinth";
                                tmp.project_id = vo["project_id"].get<std::string>();
                                installed.push_back(std::move(tmp));
                            }
                        }
                    }
                } catch (...) {}
            }
        }
    }

    std::set<std::string> installed_pids;
    for (const auto& e : installed) {
        if (Lower(e.platform) == plat && !e.project_id.empty()) {
            installed_pids.insert(e.project_id);
        }
    }

    // 2. BFS required dependencies (depth 0 = root, depth 1 = direct, depth 2 = transitive)
    struct Node {
        std::string pid;
        std::string vid;
        std::string ptype;
        int depth = 0;
    };
    std::vector<Node> queue;
    queue.push_back({project_id, specific_version_id, pt, 0});
    std::set<std::string> visited;
    visited.insert(project_id);

    std::vector<std::pair<std::string, std::string>> missing_order;
    std::set<std::string> missing_seen;

    size_t q_idx = 0;
    while (q_idx < queue.size() && missing_order.size() < 12) {
        Node cur = queue[q_idx++];
        std::string dl_url, fname, err;
        std::vector<std::pair<std::string, std::string>> req_deps;

        bool ok = (plat == "curseforge")
                      ? SelectCurseForgeFile(cur.pid, cur.ptype, mc_version, loader, cf_api_key,
                                             dl_url, fname, err, cur.vid, nullptr, nullptr, &req_deps)
                      : SelectModrinthVersionFile(cur.pid, cur.ptype, mc_version, loader,
                                                  dl_url, fname, err, cur.vid, nullptr, nullptr, &req_deps);
        if (!ok) {
            if (cur.depth == 0) {
                out_error = err;
                return false;
            }
            continue;
        }

        for (const auto& [dpid, dvid] : req_deps) {
            if (dpid.empty() || visited.count(dpid)) continue;
            visited.insert(dpid);
            if (installed_pids.count(dpid)) continue;
            if (missing_seen.insert(dpid).second) {
                missing_order.push_back({dpid, dvid});
            }
            if (cur.depth < 2 && missing_order.size() < 12) {
                queue.push_back({dpid, dvid, "mod", cur.depth + 1});
            }
        }
    }

    if (missing_order.empty()) return true;

    // 3. Batch-fetch rich metadata (title, icon, summary, project_type) for all missing required dependencies
    std::map<std::string, MissingDependencyInfo> info_by_pid;
    for (const auto& [dpid, dvid] : missing_order) {
        MissingDependencyInfo mi;
        mi.platform = plat;
        mi.project_id = dpid;
        mi.version_id = dvid;
        mi.title = dpid;
        mi.project_type = "mod";
        info_by_pid[dpid] = std::move(mi);
    }

    if (plat == "curseforge") {
        if (!cf_api_key.empty()) {
            json ids = json::array();
            for (const auto& [dpid, _] : missing_order) {
                try { ids.push_back(std::stoi(dpid)); } catch (...) {}
            }
            if (!ids.empty()) {
                json req = {{"modIds", ids}};
                auto resp = http::Client::PostJson("https://api.curseforge.com/v1/mods", req.dump(), {{"x-api-key", cf_api_key}});
                if (resp.Ok()) {
                    try {
                        auto j = json::parse(resp.body);
                        if (j.contains("data") && j["data"].is_array()) {
                            for (const auto& d : j["data"]) {
                                std::string pid_str = std::to_string(d.value("id", 0));
                                auto it = info_by_pid.find(pid_str);
                                if (it == info_by_pid.end()) continue;
                                it->second.title = d.value("name", pid_str);
                                it->second.slug = d.value("slug", "");
                                it->second.summary = d.value("summary", "");
                                if (d.contains("logo") && d["logo"].is_object() && d["logo"].contains("thumbnailUrl") && d["logo"]["thumbnailUrl"].is_string()) {
                                    it->second.icon_url = d["logo"]["thumbnailUrl"].get<std::string>();
                                }
                                int cid = d.value("classId", 6);
                                if (cid == 12) it->second.project_type = "resourcepack";
                                else if (cid == 6552) it->second.project_type = "shader";
                                else it->second.project_type = "mod";
                            }
                        }
                    } catch (...) {}
                }
            }
        }
    } else {
        json ids = json::array();
        for (const auto& [dpid, _] : missing_order) ids.push_back(dpid);
        std::string url = "https://api.modrinth.com/v2/projects?ids=" + http::Client::UrlEncode(ids.dump());
        auto resp = http::Client::Get(url);
        if (resp.Ok()) {
            try {
                auto arr = json::parse(resp.body);
                if (arr.is_array()) {
                    for (const auto& p : arr) {
                        std::string pid_str = (p.contains("id") && p["id"].is_string()) ? p["id"].get<std::string>() : "";
                        auto it = info_by_pid.find(pid_str);
                        if (it == info_by_pid.end()) continue;
                        if (p.contains("title") && p["title"].is_string()) it->second.title = p["title"].get<std::string>();
                        if (p.contains("slug") && p["slug"].is_string()) it->second.slug = p["slug"].get<std::string>();
                        if (p.contains("description") && p["description"].is_string()) it->second.summary = p["description"].get<std::string>();
                        if (p.contains("icon_url") && p["icon_url"].is_string()) it->second.icon_url = p["icon_url"].get<std::string>();
                        if (p.contains("project_type") && p["project_type"].is_string()) {
                            std::string dpt = Lower(p["project_type"].get<std::string>());
                            if (dpt == "mod" || dpt == "resourcepack" || dpt == "shader") {
                                it->second.project_type = dpt;
                            }
                        }
                    }
                }
            } catch (...) {}
        }
    }

    for (const auto& [dpid, _] : missing_order) {
        out_missing.push_back(std::move(info_by_pid[dpid]));
    }
    return true;
}

bool ModPlatform::InstallProjectToInstance(const std::string& platform,
                                           const std::string& project_id,
                                           const std::string& project_type,
                                           const std::filesystem::path& instance_game_dir,
                                           const std::string& mc_version,
                                           const std::string& loader,
                                           const std::string& cf_api_key,
                                           std::string& out_installed_filename,
                                           std::string& out_error,
                                           InstalledContentMeta* out_meta,
                                           const std::string& old_file_to_replace,
                                           const std::string& specific_version_id) {
    std::string dl_url, expected_sha1;
    std::string file_name;
    std::string resolved_vid;
    std::string resolved_vnum;
    bool ok = (Lower(platform) == "curseforge")
                  ? SelectCurseForgeFile(project_id, project_type, mc_version, loader, cf_api_key,
                                         dl_url, file_name, out_error, specific_version_id, &resolved_vid, &resolved_vnum, nullptr, &expected_sha1)
                  : SelectModrinthVersionFile(project_id, project_type, mc_version, loader,
                                              dl_url, file_name, out_error, specific_version_id, &resolved_vid, &resolved_vnum, nullptr, &expected_sha1);
    if (!ok) return false;

    auto target_folder = SubfolderForProjectType(instance_game_dir, project_type);
    std::error_code ec;
    std::filesystem::create_directories(target_folder, ec);
    auto dest_path = target_folder / file_name;

    if (!http::Client::DownloadFile(dl_url, dest_path, out_error, nullptr, nullptr, {}, expected_sha1)) {
        return false;
    }

    // If updating an existing file with a different filename, remove the old version cleanly
    const std::string clean_old = StripDisabledSuffix(old_file_to_replace);
    if (!clean_old.empty() && Lower(clean_old) != Lower(file_name)) {
        std::filesystem::remove(target_folder / clean_old, ec);
        std::filesystem::remove(target_folder / (clean_old + ".disabled"), ec);
    }

    if (out_meta) {
        out_meta->category = CategoryForProjectType(project_type);
        out_meta->platform = Lower(platform);
        out_meta->project_id = project_id;
        out_meta->version_id = resolved_vid;
        out_meta->version_number = resolved_vnum;
        out_meta->file_name = file_name;
        out_meta->installed_loader = Lower(loader);
        out_meta->has_update = false;
        out_meta->latest_version_id = resolved_vid;
        out_meta->latest_version_number = resolved_vnum;
        if (auto h = crypto::Sha1FileHex(dest_path)) {
            out_meta->sha1 = Lower(*h);
        }
    }

    out_installed_filename = file_name;
    return true;
}

bool ModPlatform::FetchProjectDetails(const std::string& platform,
                                      const std::string& project_id,
                                      const std::string& cf_api_key,
                                      ProjectFullDetails& out_details,
                                      std::string& out_error) {
    out_details = ProjectFullDetails{};
    const std::string plat = Lower(platform);
    out_details.platform = plat.empty() ? "modrinth" : plat;
    out_details.project_id = project_id;

    if (project_id.empty()) {
        out_error = "Missing project ID.";
        return false;
    }

    auto short_date = [](const std::string& iso) -> std::string {
        return iso.size() >= 10 ? iso.substr(0, 10) : iso;
    };
    auto safe_str = [](const json& obj, const char* key, const std::string& fallback = "") -> std::string {
        if (obj.is_object() && obj.contains(key) && obj[key].is_string()) {
            return obj[key].get<std::string>();
        }
        return fallback;
    };
    auto safe_u64 = [](const json& obj, const char* key) -> uint64_t {
        if (obj.is_object() && obj.contains(key) && obj[key].is_number()) {
            double v = obj[key].get<double>();
            return v > 0 ? static_cast<uint64_t>(v) : 0;
        }
        return 0;
    };

    if (plat == "curseforge") {
        if (cf_api_key.empty()) {
            out_error = "CurseForge API key is required to load CurseForge project details.";
            return false;
        }
        const std::map<std::string, std::string> hdrs = {{"x-api-key", cf_api_key}, {"Accept", "application/json"}};
        const std::string enc_id = http::Client::UrlEncode(project_id);

        http::Response r_proj, r_desc, r_files;
        std::thread t1([&]() { r_proj = http::Client::Get("https://api.curseforge.com/v1/mods/" + enc_id, hdrs); });
        std::thread t2([&]() { r_desc = http::Client::Get("https://api.curseforge.com/v1/mods/" + enc_id + "/description", hdrs); });
        std::thread t3([&]() { r_files = http::Client::Get("https://api.curseforge.com/v1/mods/" + enc_id + "/files?pageSize=50", hdrs); });
        t1.join(); t2.join(); t3.join();

        if (!r_proj.Ok()) {
            out_error = r_proj.error.empty()
                            ? ("CurseForge project request failed (HTTP " + std::to_string(r_proj.status_code) + ").")
                            : r_proj.error;
            return false;
        }
        try {
            auto j = json::parse(r_proj.body);
            const auto& d = j.at("data");
            out_details.slug = safe_str(d, "slug");
            out_details.title = safe_str(d, "name", "Untitled");
            out_details.summary = safe_str(d, "summary");
            out_details.downloads = safe_u64(d, "downloadCount");
            out_details.followers = safe_u64(d, "thumbsUpCount");
            out_details.published = short_date(safe_str(d, "dateCreated"));
            out_details.updated = short_date(safe_str(d, "dateModified"));
            int cid = (d.contains("classId") && d["classId"].is_number_integer()) ? d["classId"].get<int>() : 6;
            if (cid == 4471) out_details.project_type = "modpack";
            else if (cid == 12) out_details.project_type = "resourcepack";
            else if (cid == 6552) out_details.project_type = "shader";
            else out_details.project_type = "mod";

            if (d.contains("logo") && d["logo"].is_object()) {
                out_details.icon_url = safe_str(d["logo"], "thumbnailUrl");
            }
            if (d.contains("categories") && d["categories"].is_array()) {
                for (const auto& c : d["categories"]) {
                    std::string cn = safe_str(c, "name");
                    if (!cn.empty()) out_details.categories.push_back(cn);
                }
            }
            if (d.contains("authors") && d["authors"].is_array()) {
                for (const auto& a : d["authors"]) {
                    ProjectMemberInfo mi;
                    mi.username = safe_str(a, "name");
                    mi.role = "Author";
                    if (!mi.username.empty()) out_details.members.push_back(std::move(mi));
                }
            }
            if (d.contains("links") && d["links"].is_object()) {
                const auto& lks = d["links"];
                auto add_lk = [&](const char* key, const char* lbl) {
                    std::string u = safe_str(lks, key);
                    if (!u.empty()) out_details.links.push_back({lbl, u});
                };
                out_details.project_url = safe_str(lks, "websiteUrl");
                add_lk("websiteUrl", "CurseForge Page");
                add_lk("sourceUrl", "Source Code");
                add_lk("issuesUrl", "Issue Tracker");
                add_lk("wikiUrl", "Wiki");
            }
            if (d.contains("screenshots") && d["screenshots"].is_array()) {
                int ord = 0;
                for (const auto& s : d["screenshots"]) {
                    ProjectGalleryImage gi;
                    gi.url = safe_str(s, "thumbnailUrl");
                    gi.raw_url = safe_str(s, "url", gi.url);
                    if (gi.url.empty()) gi.url = gi.raw_url;
                    gi.title = safe_str(s, "title");
                    gi.description = safe_str(s, "description");
                    gi.ordering = ord++;
                    if (!gi.url.empty()) out_details.gallery.push_back(std::move(gi));
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Failed to parse CurseForge project JSON: ") + e.what();
            return false;
        }

        if (r_desc.Ok()) {
            try {
                auto jd = json::parse(r_desc.body);
                if (jd.contains("data") && jd["data"].is_string()) {
                    out_details.body = jd["data"].get<std::string>();
                    out_details.body_is_html = true;
                }
            } catch (...) {}
        }
        if (r_files.Ok()) {
            try {
                auto jf = json::parse(r_files.body);
                std::set<std::string> all_gv, all_ldr;
                if (jf.contains("data") && jf["data"].is_array()) {
                    for (const auto& f : jf["data"]) {
                        ProjectVersionInfo vi;
                        vi.version_id = std::to_string(safe_u64(f, "id"));
                        vi.file_name = safe_str(f, "fileName");
                        vi.name = safe_str(f, "displayName", vi.file_name);
                        vi.version_number = vi.file_name;
                        int rt = (f.contains("releaseType") && f["releaseType"].is_number_integer()) ? f["releaseType"].get<int>() : 1;
                        vi.version_type = (rt == 1) ? "release" : (rt == 2 ? "beta" : "alpha");
                        vi.date_published = short_date(safe_str(f, "fileDate"));
                        vi.downloads = safe_u64(f, "downloadCount");
                        vi.file_size = safe_u64(f, "fileLength");
                        if (f.contains("gameVersions") && f["gameVersions"].is_array()) {
                            for (const auto& gv : f["gameVersions"]) {
                                if (!gv.is_string()) continue;
                                std::string s = gv.get<std::string>();
                                std::string sl = Lower(s);
                                if (sl == "fabric" || sl == "quilt" || sl == "forge" || sl == "neoforge") {
                                    vi.loaders.push_back(sl);
                                    all_ldr.insert(sl);
                                } else if (!s.empty() && std::isdigit(static_cast<unsigned char>(s[0]))) {
                                    vi.game_versions.push_back(s);
                                    all_gv.insert(s);
                                }
                            }
                        }
                        out_details.versions.push_back(std::move(vi));
                    }
                }
                for (const auto& g : all_gv) out_details.game_versions.push_back(g);
                for (const auto& l : all_ldr) out_details.loaders.push_back(l);
            } catch (...) {}
        }
        return true;
    }

    // Default: Modrinth v2 — fetch project, members, versions, and dependencies in parallel!
    const std::string enc_id = http::Client::UrlEncode(project_id);
    http::Response r_proj, r_mem, r_ver, r_dep;
    std::thread t1([&]() { r_proj = http::Client::Get("https://api.modrinth.com/v2/project/" + enc_id); });
    std::thread t2([&]() { r_mem = http::Client::Get("https://api.modrinth.com/v2/project/" + enc_id + "/members"); });
    std::thread t3([&]() { r_ver = http::Client::Get("https://api.modrinth.com/v2/project/" + enc_id + "/version"); });
    std::thread t4([&]() { r_dep = http::Client::Get("https://api.modrinth.com/v2/project/" + enc_id + "/dependencies"); });
    t1.join(); t2.join(); t3.join(); t4.join();

    if (!r_proj.Ok()) {
        out_error = r_proj.error.empty()
                        ? ("Modrinth project request failed (HTTP " + std::to_string(r_proj.status_code) + ").")
                        : r_proj.error;
        return false;
    }

    try {
        auto p = json::parse(r_proj.body);
        out_details.project_id = safe_str(p, "id", project_id);
        out_details.slug = safe_str(p, "slug");
        out_details.project_type = safe_str(p, "project_type", "mod");
        out_details.title = safe_str(p, "title", "Untitled");
        out_details.summary = safe_str(p, "description");
        out_details.body = safe_str(p, "body");
        out_details.body_is_html = false;
        out_details.icon_url = safe_str(p, "icon_url");
        out_details.client_side = safe_str(p, "client_side", "unknown");
        out_details.server_side = safe_str(p, "server_side", "unknown");
        out_details.downloads = safe_u64(p, "downloads");
        out_details.followers = safe_u64(p, "followers");
        out_details.published = short_date(safe_str(p, "published"));
        out_details.updated = short_date(safe_str(p, "updated"));

        std::string url_seg = out_details.project_type;
        if (url_seg == "shader") url_seg = "shader";
        out_details.project_url = "https://modrinth.com/" + url_seg + "/" +
                                  (out_details.slug.empty() ? out_details.project_id : out_details.slug);

        if (p.contains("license") && p["license"].is_object()) {
            out_details.license_id = safe_str(p["license"], "id");
            out_details.license_name = safe_str(p["license"], "name");
            out_details.license_url = safe_str(p["license"], "url");
        }

        std::set<std::string> seen_cats;
        auto pull_cats = [&](const char* key) {
            if (p.contains(key) && p[key].is_array()) {
                for (const auto& c : p[key]) {
                    if (!c.is_string()) continue;
                    std::string s = c.get<std::string>();
                    if (!s.empty() && seen_cats.insert(s).second) out_details.categories.push_back(s);
                }
            }
        };
        pull_cats("categories");
        pull_cats("additional_categories");

        if (p.contains("loaders") && p["loaders"].is_array()) {
            for (const auto& l : p["loaders"]) {
                if (l.is_string()) out_details.loaders.push_back(l.get<std::string>());
            }
        }
        if (p.contains("game_versions") && p["game_versions"].is_array()) {
            for (const auto& gv : p["game_versions"]) {
                if (gv.is_string()) out_details.game_versions.push_back(gv.get<std::string>());
            }
            std::reverse(out_details.game_versions.begin(), out_details.game_versions.end());
        }

        auto add_opt_link = [&](const char* key, const char* label) {
            std::string u = safe_str(p, key);
            if (!u.empty()) out_details.links.push_back({label, u});
        };
        out_details.links.push_back({"Modrinth Page", out_details.project_url});
        add_opt_link("issues_url", "Issues");
        add_opt_link("source_url", "Source");
        add_opt_link("wiki_url", "Wiki");
        add_opt_link("discord_url", "Discord");

        if (p.contains("donation_urls") && p["donation_urls"].is_array()) {
            for (const auto& dn : p["donation_urls"]) {
                std::string u = safe_str(dn, "url");
                std::string pl = safe_str(dn, "platform", "Donate");
                if (!u.empty()) out_details.donation_links.push_back({pl, u});
            }
        }

        if (p.contains("gallery") && p["gallery"].is_array()) {
            for (const auto& g : p["gallery"]) {
                ProjectGalleryImage gi;
                gi.url = safe_str(g, "url");
                gi.raw_url = safe_str(g, "raw_url", gi.url);
                gi.title = safe_str(g, "title");
                gi.description = safe_str(g, "description");
                gi.created = short_date(safe_str(g, "created"));
                gi.featured = (g.contains("featured") && g["featured"].is_boolean()) ? g["featured"].get<bool>() : false;
                gi.ordering = (g.contains("ordering") && g["ordering"].is_number_integer()) ? g["ordering"].get<int>() : 0;
                if (!gi.url.empty()) out_details.gallery.push_back(std::move(gi));
            }
            std::sort(out_details.gallery.begin(), out_details.gallery.end(), [](const auto& a, const auto& b) {
                if (a.featured != b.featured) return a.featured > b.featured;
                return a.ordering < b.ordering;
            });
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Modrinth project JSON: ") + e.what();
        return false;
    }

    if (r_mem.Ok()) {
        try {
            auto arr = json::parse(r_mem.body);
            if (arr.is_array()) {
                for (const auto& m : arr) {
                    if (!m.contains("user") || !m["user"].is_object()) continue;
                    ProjectMemberInfo mi;
                    mi.username = safe_str(m["user"], "username");
                    mi.role = safe_str(m, "role", "Member");
                    mi.avatar_url = safe_str(m["user"], "avatar_url");
                    if (!mi.username.empty()) out_details.members.push_back(std::move(mi));
                }
                std::stable_sort(out_details.members.begin(), out_details.members.end(), [](const auto& a, const auto& b) {
                    auto rank = [](const std::string& r) {
                        std::string rl = Lower(r);
                        if (rl.find("owner") != std::string::npos || rl.find("lead") != std::string::npos) return 0;
                        if (rl.find("maintain") != std::string::npos || rl.find("dev") != std::string::npos) return 1;
                        return 2;
                    };
                    return rank(a.role) < rank(b.role);
                });
            }
        } catch (...) {}
    }

    std::map<std::string, std::string> dep_type_by_pid;
    if (r_ver.Ok()) {
        try {
            auto arr = json::parse(r_ver.body);
            if (arr.is_array()) {
                for (const auto& v : arr) {
                    ProjectVersionInfo vi;
                    vi.version_id = safe_str(v, "id");
                    vi.name = safe_str(v, "name");
                    vi.version_number = safe_str(v, "version_number");
                    vi.version_type = safe_str(v, "version_type", "release");
                    vi.changelog = safe_str(v, "changelog");
                    vi.date_published = short_date(safe_str(v, "date_published"));
                    vi.downloads = safe_u64(v, "downloads");
                    vi.featured = (v.contains("featured") && v["featured"].is_boolean()) ? v["featured"].get<bool>() : false;
                    if (v.contains("game_versions") && v["game_versions"].is_array()) {
                        for (const auto& gv : v["game_versions"]) {
                            if (gv.is_string()) vi.game_versions.push_back(gv.get<std::string>());
                        }
                    }
                    if (v.contains("loaders") && v["loaders"].is_array()) {
                        for (const auto& l : v["loaders"]) {
                            if (l.is_string()) vi.loaders.push_back(l.get<std::string>());
                        }
                    }
                    if (v.contains("files") && v["files"].is_array() && !v["files"].empty()) {
                        const json* chosen = &v["files"][0];
                        for (const auto& f : v["files"]) {
                            if (f.is_object() && f.contains("primary") && f["primary"].is_boolean() && f["primary"].get<bool>()) {
                                chosen = &f;
                                break;
                            }
                        }
                        vi.file_name = safe_str(*chosen, "filename");
                        vi.file_size = safe_u64(*chosen, "size");
                    }
                    if (v.contains("dependencies") && v["dependencies"].is_array()) {
                        for (const auto& d : v["dependencies"]) {
                            std::string dpid = safe_str(d, "project_id");
                            std::string dtype = safe_str(d, "dependency_type", "optional");
                            if (!dpid.empty()) {
                                vi.dependencies.push_back({dpid, dtype});
                                if (dep_type_by_pid.find(dpid) == dep_type_by_pid.end() || dtype == "required") {
                                    dep_type_by_pid[dpid] = dtype;
                                }
                            }
                        }
                    }
                    if (!vi.version_id.empty()) out_details.versions.push_back(std::move(vi));
                    if (out_details.versions.size() >= 120) break;
                }
            }
        } catch (...) {}
    }

    if (r_dep.Ok()) {
        try {
            auto jd = json::parse(r_dep.body);
            if (jd.contains("projects") && jd["projects"].is_array()) {
                for (const auto& dp : jd["projects"]) {
                    ProjectDependencyInfo di;
                    di.project_id = safe_str(dp, "id");
                    di.slug = safe_str(dp, "slug");
                    di.title = safe_str(dp, "title");
                    di.project_type = safe_str(dp, "project_type", "mod");
                    di.icon_url = safe_str(dp, "icon_url");
                    auto it = dep_type_by_pid.find(di.project_id);
                    di.dependency_type = (it != dep_type_by_pid.end()) ? it->second : "optional";
                    if (!di.project_id.empty() && !di.title.empty()) {
                        out_details.dependencies.push_back(std::move(di));
                    }
                    if (out_details.dependencies.size() >= 24) break;
                }
                std::stable_sort(out_details.dependencies.begin(), out_details.dependencies.end(), [](const auto& a, const auto& b) {
                    auto r = [](const std::string& t) {
                        if (t == "required") return 0;
                        if (t == "optional") return 1;
                        if (t == "incompatible") return 2;
                        return 3;
                    };
                    return r(a.dependency_type) < r(b.dependency_type);
                });
            }
        } catch (...) {}
    }

    return true;
}

bool ModPlatform::FetchVersionDetails(const std::string& platform,
                                      const std::string& project_id,
                                      const std::string& version_id,
                                      const std::string& cf_api_key,
                                      ProjectVersionInfo& out_version,
                                      bool& out_is_html,
                                      std::string& out_error) {
    out_version = ProjectVersionInfo{};
    out_is_html = false;
    if (version_id.empty()) {
        out_error = "Missing version ID.";
        return false;
    }

    auto short_date = [](const std::string& iso) -> std::string {
        return iso.size() >= 10 ? iso.substr(0, 10) : iso;
    };
    auto safe_str = [](const json& obj, const char* key, const std::string& fallback = "") -> std::string {
        if (obj.is_object() && obj.contains(key) && obj[key].is_string()) {
            return obj[key].get<std::string>();
        }
        return fallback;
    };
    auto safe_u64 = [](const json& obj, const char* key) -> uint64_t {
        if (obj.is_object() && obj.contains(key) && obj[key].is_number()) {
            double v = obj[key].get<double>();
            return v > 0 ? static_cast<uint64_t>(v) : 0;
        }
        return 0;
    };

    const std::string plat = Lower(platform.empty() ? "modrinth" : platform);
    if (plat == "curseforge") {
        if (cf_api_key.empty()) {
            out_error = "CurseForge API key is required to load CurseForge version changelogs.";
            return false;
        }
        const std::map<std::string, std::string> hdrs = {{"x-api-key", cf_api_key}, {"Accept", "application/json"}};
        const std::string enc_pid = http::Client::UrlEncode(project_id);
        const std::string enc_vid = http::Client::UrlEncode(version_id);

        http::Response r_file, r_ch;
        std::thread t1([&]() { r_file = http::Client::Get("https://api.curseforge.com/v1/mods/" + enc_pid + "/files/" + enc_vid, hdrs); });
        std::thread t2([&]() { r_ch = http::Client::Get("https://api.curseforge.com/v1/mods/" + enc_pid + "/files/" + enc_vid + "/changelog", hdrs); });
        t1.join(); t2.join();

        if (!r_file.Ok() && !r_ch.Ok()) {
            out_error = "Could not load CurseForge version details.";
            return false;
        }
        if (r_file.Ok()) {
            try {
                auto jf = json::parse(r_file.body);
                const auto& f = jf.at("data");
                out_version.version_id = std::to_string(safe_u64(f, "id"));
                out_version.file_name = safe_str(f, "fileName");
                out_version.name = safe_str(f, "displayName", out_version.file_name);
                out_version.version_number = out_version.file_name;
                int rt = (f.contains("releaseType") && f["releaseType"].is_number_integer()) ? f["releaseType"].get<int>() : 1;
                out_version.version_type = (rt == 1) ? "release" : (rt == 2 ? "beta" : "alpha");
                out_version.date_published = short_date(safe_str(f, "fileDate"));
                out_version.downloads = safe_u64(f, "downloadCount");
                out_version.file_size = safe_u64(f, "fileLength");
                if (f.contains("gameVersions") && f["gameVersions"].is_array()) {
                    for (const auto& gv : f["gameVersions"]) {
                        if (!gv.is_string()) continue;
                        std::string s = gv.get<std::string>();
                        std::string sl = Lower(s);
                        if (sl == "fabric" || sl == "quilt" || sl == "forge" || sl == "neoforge") {
                            out_version.loaders.push_back(sl);
                        } else if (!s.empty() && std::isdigit(static_cast<unsigned char>(s[0]))) {
                            out_version.game_versions.push_back(s);
                        }
                    }
                }
            } catch (...) {}
        }
        if (r_ch.Ok()) {
            try {
                auto jc = json::parse(r_ch.body);
                if (jc.contains("data") && jc["data"].is_string()) {
                    out_version.changelog = jc["data"].get<std::string>();
                    out_is_html = true;
                }
            } catch (...) {}
        }
        return true;
    }

    auto resp = http::Client::Get("https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(version_id));
    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Modrinth version request failed (HTTP " + std::to_string(resp.status_code) + ").")
                        : resp.error;
        return false;
    }
    try {
        auto v = json::parse(resp.body);
        out_version.version_id = safe_str(v, "id", version_id);
        out_version.name = safe_str(v, "name");
        out_version.version_number = safe_str(v, "version_number");
        out_version.version_type = safe_str(v, "version_type", "release");
        out_version.changelog = safe_str(v, "changelog");
        out_version.date_published = short_date(safe_str(v, "date_published"));
        out_version.downloads = safe_u64(v, "downloads");
        if (v.contains("game_versions") && v["game_versions"].is_array()) {
            for (const auto& gv : v["game_versions"]) {
                if (gv.is_string()) out_version.game_versions.push_back(gv.get<std::string>());
            }
        }
        if (v.contains("loaders") && v["loaders"].is_array()) {
            for (const auto& l : v["loaders"]) {
                if (l.is_string()) out_version.loaders.push_back(l.get<std::string>());
            }
        }
        if (v.contains("files") && v["files"].is_array() && !v["files"].empty()) {
            const json* chosen = &v["files"][0];
            for (const auto& f : v["files"]) {
                if (f.is_object() && f.contains("primary") && f["primary"].is_boolean() && f["primary"].get<bool>()) {
                    chosen = &f;
                    break;
                }
            }
            out_version.file_name = safe_str(*chosen, "filename");
            out_version.file_size = safe_u64(*chosen, "size");
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Modrinth version JSON: ") + e.what();
        return false;
    }
}

bool ModPlatform::FetchProjectVersions(const std::string& platform,
                                       const std::string& project_id,
                                       const std::string& cf_api_key,
                                       std::vector<ProjectVersionInfo>& out_versions,
                                       std::string& out_error) {
    out_versions.clear();
    if (project_id.empty()) {
        out_error = "Missing project ID.";
        return false;
    }

    auto short_date = [](const std::string& iso) -> std::string {
        return iso.size() >= 10 ? iso.substr(0, 10) : iso;
    };
    auto safe_str = [](const json& obj, const char* key, const std::string& fallback = "") -> std::string {
        if (obj.is_object() && obj.contains(key) && obj[key].is_string()) {
            return obj[key].get<std::string>();
        }
        return fallback;
    };
    auto safe_u64 = [](const json& obj, const char* key) -> uint64_t {
        if (obj.is_object() && obj.contains(key) && obj[key].is_number()) {
            double v = obj[key].get<double>();
            return v > 0 ? static_cast<uint64_t>(v) : 0;
        }
        return 0;
    };

    const std::string plat = Lower(platform.empty() ? "modrinth" : platform);
    if (plat == "curseforge") {
        if (cf_api_key.empty()) {
            out_error = "CurseForge API key is required to load CurseForge versions.";
            return false;
        }
        const std::string url = "https://api.curseforge.com/v1/mods/" + http::Client::UrlEncode(project_id) + "/files?pageSize=50";
        auto resp = http::Client::Get(url, {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = resp.error.empty()
                            ? ("CurseForge versions request failed (HTTP " + std::to_string(resp.status_code) + ").")
                            : resp.error;
            return false;
        }
        try {
            auto j = json::parse(resp.body);
            if (j.contains("data") && j["data"].is_array()) {
                for (const auto& f : j["data"]) {
                    ProjectVersionInfo vi;
                    vi.version_id = std::to_string(safe_u64(f, "id"));
                    vi.file_name = safe_str(f, "fileName");
                    vi.name = safe_str(f, "displayName", vi.file_name);
                    vi.version_number = vi.name;
                    int rt = (f.contains("releaseType") && f["releaseType"].is_number_integer()) ? f["releaseType"].get<int>() : 1;
                    vi.version_type = (rt == 1) ? "release" : (rt == 2 ? "beta" : "alpha");
                    vi.date_published = short_date(safe_str(f, "fileDate"));
                    vi.downloads = safe_u64(f, "downloadCount");
                    vi.file_size = safe_u64(f, "fileLength");
                    if (f.contains("gameVersions") && f["gameVersions"].is_array()) {
                        for (const auto& gv : f["gameVersions"]) {
                            if (!gv.is_string()) continue;
                            std::string s = gv.get<std::string>();
                            std::string sl = Lower(s);
                            if (sl == "fabric" || sl == "quilt" || sl == "forge" || sl == "neoforge") {
                                vi.loaders.push_back(sl);
                            } else if (!s.empty() && std::isdigit(static_cast<unsigned char>(s[0]))) {
                                vi.game_versions.push_back(s);
                            }
                        }
                    }
                    if (!vi.version_id.empty()) out_versions.push_back(std::move(vi));
                }
            }
            return true;
        } catch (const std::exception& e) {
            out_error = std::string("Failed to parse CurseForge versions JSON: ") + e.what();
            return false;
        }
    }

    auto resp = http::Client::Get("https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(project_id) + "/version");
    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Modrinth versions request failed (HTTP " + std::to_string(resp.status_code) + ").")
                        : resp.error;
        return false;
    }
    try {
        auto arr = json::parse(resp.body);
        if (arr.is_array()) {
            for (const auto& v : arr) {
                ProjectVersionInfo vi;
                vi.version_id = safe_str(v, "id");
                vi.name = safe_str(v, "name");
                vi.version_number = safe_str(v, "version_number");
                vi.version_type = safe_str(v, "version_type", "release");
                vi.date_published = short_date(safe_str(v, "date_published"));
                vi.downloads = safe_u64(v, "downloads");
                if (v.contains("game_versions") && v["game_versions"].is_array()) {
                    for (const auto& gv : v["game_versions"]) {
                        if (gv.is_string()) vi.game_versions.push_back(gv.get<std::string>());
                    }
                }
                if (v.contains("loaders") && v["loaders"].is_array()) {
                    for (const auto& l : v["loaders"]) {
                        if (l.is_string()) vi.loaders.push_back(Lower(l.get<std::string>()));
                    }
                }
                if (v.contains("files") && v["files"].is_array() && !v["files"].empty()) {
                    const json* chosen = &v["files"][0];
                    for (const auto& f : v["files"]) {
                        if (f.is_object() && f.contains("primary") && f["primary"].is_boolean() && f["primary"].get<bool>()) {
                            chosen = &f;
                            break;
                        }
                    }
                    vi.file_name = safe_str(*chosen, "filename");
                    vi.file_size = safe_u64(*chosen, "size");
                }
                if (!vi.version_id.empty()) out_versions.push_back(std::move(vi));
                if (out_versions.size() >= 100) break;
            }
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Modrinth versions JSON: ") + e.what();
        return false;
    }
}

bool ModPlatform::InstallDatapackToWorld(const std::string& platform,
                                         const std::string& project_id,
                                         const std::filesystem::path& world_datapacks_dir,
                                         const std::string& mc_version,
                                         const std::string& cf_api_key,
                                         std::string& out_installed_filename,
                                         std::string& out_error,
                                         const std::string& specific_version_id) {
    std::string dl_url, expected_sha1;
    std::string file_name;
    bool ok = (Lower(platform) == "curseforge")
                  ? SelectCurseForgeFile(project_id, "datapack", mc_version, "", cf_api_key,
                                         dl_url, file_name, out_error, specific_version_id, nullptr, nullptr, nullptr, &expected_sha1)
                  : SelectModrinthVersionFile(project_id, "datapack", mc_version, "datapack",
                                              dl_url, file_name, out_error, specific_version_id, nullptr, nullptr, nullptr, &expected_sha1);
    if (!ok) return false;

    std::error_code ec;
    std::filesystem::create_directories(world_datapacks_dir, ec);
    auto dest_path = world_datapacks_dir / file_name;
    if (!http::Client::DownloadFile(dl_url, dest_path, out_error, nullptr, nullptr, {}, expected_sha1)) {
        return false;
    }
    out_installed_filename = file_name;
    return true;
}

std::string ModPlatform::FetchProjectIconUrl(const std::string& platform,
                                             const std::string& project_id,
                                             const std::string& cf_api_key) {
    if (project_id.empty()) return {};
    if (Lower(platform) == "curseforge") {
        if (cf_api_key.empty()) return {};
        auto resp = http::Client::Get(
            "https://api.curseforge.com/v1/mods/" + http::Client::UrlEncode(project_id),
            {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
        if (!resp.Ok()) return {};
        try {
            auto j = json::parse(resp.body);
            if (j.contains("data") && j["data"].is_object() && j["data"].contains("logo") && j["data"]["logo"].is_object()) {
                const auto& logo = j["data"]["logo"];
                if (logo.contains("url") && logo["url"].is_string() && !logo["url"].get<std::string>().empty()) {
                    return logo["url"].get<std::string>();
                }
                if (logo.contains("thumbnailUrl") && logo["thumbnailUrl"].is_string()) {
                    return logo["thumbnailUrl"].get<std::string>();
                }
            }
        } catch (...) {}
        return {};
    }

    auto resp = http::Client::Get("https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(project_id));
    if (!resp.Ok()) return {};
    try {
        auto j = json::parse(resp.body);
        if (j.contains("icon_url") && j["icon_url"].is_string()) {
            return j["icon_url"].get<std::string>();
        }
    } catch (...) {}
    return {};
}

bool ModPlatform::FetchModpackVersions(const std::string& platform,
                                       const std::string& project_id,
                                       const std::string& cf_api_key,
                                       std::vector<ModpackVersionInfo>& out_versions,
                                       std::string& out_error) {
    out_versions.clear();
    if (project_id.empty()) {
        out_error = "No modpack project ID associated with this instance.";
        return false;
    }

    if (Lower(platform) == "curseforge") {
        if (cf_api_key.empty()) {
            out_error = "Enter a CurseForge API key in Settings to fetch CurseForge modpack versions.";
            return false;
        }
        std::string url = "https://api.curseforge.com/v1/mods/" + http::Client::UrlEncode(project_id) + "/files?pageSize=40";
        auto resp = http::Client::Get(url, {{"x-api-key", cf_api_key}, {"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = "CurseForge versions request failed (HTTP " + std::to_string(resp.status_code) + ").";
            return false;
        }
        try {
            auto j = json::parse(resp.body);
            if (j.contains("data") && j["data"].is_array()) {
                for (const auto& f : j["data"]) {
                    ModpackVersionInfo vi;
                    vi.version_id = std::to_string(f.value("id", 0));
                    vi.version_number = f.value("displayName", f.value("fileName", ""));
                    vi.name = vi.version_number;
                    if (f.contains("gameVersions") && f["gameVersions"].is_array()) {
                        for (const auto& gv : f["gameVersions"]) {
                            std::string s = gv.get<std::string>();
                            if (!s.empty() && std::isdigit(static_cast<unsigned char>(s[0])) && vi.mc_version.empty()) {
                                vi.mc_version = s;
                            } else if (Lower(s) == "fabric" || Lower(s) == "quilt" || Lower(s) == "forge" || Lower(s) == "neoforge") {
                                vi.loader = s;
                            }
                        }
                    }
                    out_versions.push_back(std::move(vi));
                }
            }
            return true;
        } catch (const std::exception& e) {
            out_error = std::string("Failed to parse CurseForge versions: ") + e.what();
            return false;
        }
    }

    auto resp = http::Client::Get("https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(project_id) + "/version");
    if (!resp.Ok()) {
        out_error = "Modrinth versions request failed (HTTP " + std::to_string(resp.status_code) + ").";
        return false;
    }
    try {
        auto arr = json::parse(resp.body);
        if (arr.is_array()) {
            for (const auto& v : arr) {
                ModpackVersionInfo vi;
                vi.version_id = v.value("id", "");
                vi.version_number = v.value("version_number", "");
                vi.name = v.value("name", vi.version_number);
                if (v.contains("game_versions") && v["game_versions"].is_array() && !v["game_versions"].empty()) {
                    vi.mc_version = v["game_versions"][0].get<std::string>();
                }
                if (v.contains("loaders") && v["loaders"].is_array() && !v["loaders"].empty()) {
                    vi.loader = v["loaders"][0].get<std::string>();
                }
                if (!vi.version_id.empty()) {
                    out_versions.push_back(std::move(vi));
                }
                if (out_versions.size() >= 40) break;
            }
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Modrinth versions: ") + e.what();
        return false;
    }
}

bool ModPlatform::DownloadAndExtractModpack(
    const std::string& platform,
    const std::string& project_id,
    const std::string& mc_version_filter,
    const std::string& cf_api_key,
    std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
    ModProgressCallback on_progress,
    const std::atomic<bool>& cancel_flag,
    InstalledModpackSpec& out_spec,
    std::string& out_error,
    const std::string& specific_version_id,
    bool reconfigure_existing) {
    if (on_progress) on_progress("Resolving modpack archive...", 4);

    std::string dl_url, expected_sha1;
    std::string file_name;
    std::string resolved_vid;
    std::string resolved_vnum;
    bool ok = (Lower(platform) == "curseforge")
                  ? SelectCurseForgeFile(project_id, "modpack", mc_version_filter, "", cf_api_key, dl_url, file_name, out_error, specific_version_id, &resolved_vid, &resolved_vnum, nullptr, &expected_sha1)
                  : SelectModrinthVersionFile(project_id, "modpack", mc_version_filter, "", dl_url, file_name, out_error, specific_version_id, &resolved_vid, &resolved_vnum, nullptr, &expected_sha1);
    if (!ok) return false;

    auto temp_archive = paths::DataDir() / "cache" / file_name;
    std::error_code ec;
    std::filesystem::create_directories(temp_archive.parent_path(), ec);

    if (on_progress) on_progress("Downloading modpack archive " + file_name + "...", 6);
    auto dl_cb = [&](uint64_t done_b, uint64_t total_b) {
        if (!on_progress) return;
        int pct = 6;
        if (total_b > 0) {
            pct = 6 + static_cast<int>((static_cast<double>(done_b) / static_cast<double>(total_b)) * 12.0);
        }
        on_progress("Downloading archive " + file_name + "...", std::clamp(pct, 6, 18));
    };
    if (!http::Client::DownloadFile(dl_url, temp_archive, out_error, dl_cb, &cancel_flag, {}, expected_sha1)) {
        return false;
    }

    bool installed = InstallModpackArchive(
        temp_archive, cf_api_key, std::move(create_instance_dir_fn), std::move(on_progress), cancel_flag, out_spec, out_error, reconfigure_existing);
    out_spec.version_id = resolved_vid;
    out_spec.version_number = resolved_vnum;
    std::filesystem::remove(temp_archive, ec);
    return installed;
}

bool ModPlatform::InstallModpackArchive(
    const std::filesystem::path& archive_path,
    const std::string& cf_api_key,
    std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
    ModProgressCallback on_progress,
    const std::atomic<bool>& cancel_flag,
    InstalledModpackSpec& out_spec,
    std::string& out_error,
    bool reconfigure_existing) {
    mz_zip_archive zip{};
    const std::string archive_str = archive_path.string();
    if (!mz_zip_reader_init_file(&zip, archive_str.c_str(), 0)) {
        out_error = "Could not open modpack archive: " + archive_str;
        return false;
    }

    std::string mr_index;
    std::string cf_manifest;
    std::string blaze_meta;

    const bool is_mrpack = ReadZipEntryText(zip, "modrinth.index.json", mr_index);
    const bool is_cfpack = !is_mrpack && ReadZipEntryText(zip, "manifest.json", cf_manifest);
    const bool is_blazepack = !is_mrpack && !is_cfpack && ReadZipEntryText(zip, "blaze-instance.json", blaze_meta);

    if (!is_mrpack && !is_cfpack && !is_blazepack) {
        mz_zip_reader_end(&zip);
        out_error = "Archive is not a valid Modrinth (.mrpack), CurseForge (manifest.json), or Blaze instance export.";
        return false;
    }

    if (is_mrpack) {
        try {
            auto idx = json::parse(mr_index);
            out_spec = InstalledModpackSpec{};
            out_spec.name = idx.value("name", archive_path.stem().string());
            if (idx.contains("dependencies") && idx["dependencies"].is_object()) {
                const auto& deps = idx["dependencies"];
                out_spec.mc_version = deps.value("minecraft", "1.21.4");
                if (deps.contains("fabric-loader")) {
                    out_spec.loader = "Fabric";
                    out_spec.loader_version = deps["fabric-loader"].get<std::string>();
                } else if (deps.contains("quilt-loader")) {
                    out_spec.loader = "Quilt";
                    out_spec.loader_version = deps["quilt-loader"].get<std::string>();
                } else if (deps.contains("neoforge")) {
                    out_spec.loader = "NeoForge";
                    out_spec.loader_version = deps["neoforge"].get<std::string>();
                } else if (deps.contains("forge")) {
                    out_spec.loader = "Forge";
                    out_spec.loader_version = deps["forge"].get<std::string>();
                }
            }

            std::filesystem::path game_dir = create_instance_dir_fn(out_spec);
            const auto canonical_game = std::filesystem::weakly_canonical(game_dir);
            const auto old_modpack_files = reconfigure_existing ? EnsureModpackFilesManifest(game_dir) : ModpackFileMap{};
            ModpackFileMap expected_managed;

            std::vector<PackDownloadTask> tasks;
            if (idx.contains("files") && idx["files"].is_array()) {
                for (const auto& f : idx["files"]) {
                    if (f.contains("env") && f["env"].is_object()) {
                        if (f["env"].value("client", "required") == "unsupported") continue;
                    }
                    std::string rel = f.value("path", "");
                    std::replace(rel.begin(), rel.end(), '\\', '/');
                    if (rel.empty() || rel.find("..") != std::string::npos || rel.front() == '/') continue;
                    if (!f.contains("downloads") || !f["downloads"].is_array() || f["downloads"].empty()) continue;

                    std::error_code ec;
                    auto target = std::filesystem::weakly_canonical(game_dir / rel, ec);
                    if (target.string().rfind(canonical_game.string(), 0) != 0) continue;

                    RecordManagedFile(rel, expected_managed);

                    PackDownloadTask t;
                    t.url = f["downloads"][0].get<std::string>();
                    if (f.contains("hashes") && f["hashes"].is_object()) {
                        t.sha1 = f["hashes"].value("sha1", "");
                    }
                    t.expected_size = f.value("fileSize", static_cast<uint64_t>(0));
                    t.preserve_disabled_dest = reconfigure_existing;
                    t.dest = target;
                    tasks.push_back(std::move(t));
                }
            }

            if (!DownloadTasksParallel(tasks, on_progress, cancel_flag, 20, 68, out_error,
                                       &out_spec.kept_files, &out_spec.downloaded_files)) {
                mz_zip_reader_end(&zip);
                return false;
            }

            if (on_progress) on_progress("Extracting modpack overrides...", 90);
            if (!ExtractZipPrefix(zip, "overrides/", game_dir, out_error, reconfigure_existing, &expected_managed) ||
                !ExtractZipPrefix(zip, "client-overrides/", game_dir, out_error, reconfigure_existing, &expected_managed)) {
                mz_zip_reader_end(&zip);
                return false;
            }

            if (reconfigure_existing) {
                if (on_progress) on_progress("Removing obsolete mods from previous version...", 95);
                out_spec.removed_files = PruneObsoleteManagedFiles(game_dir, expected_managed, old_modpack_files);
            }
            SaveModpackFilesManifest(game_dir, expected_managed);

            mz_zip_reader_end(&zip);
            if (on_progress) on_progress("Modpack ready", 100);
            return true;
        } catch (const std::exception& e) {
            mz_zip_reader_end(&zip);
            out_error = std::string("Failed to parse modrinth.index.json: ") + e.what();
            return false;
        }
    }

    if (is_blazepack) {
        try {
            auto bj = json::parse(blaze_meta);
            out_spec = InstalledModpackSpec{};
            out_spec.is_modpack = false;
            out_spec.name = bj.value("name", archive_path.stem().string());
            out_spec.mc_version = bj.value("mc_version", "1.21.4");
            out_spec.loader = bj.value("loader", "Vanilla");
            out_spec.loader_version = bj.value("loader_version", "");

            std::filesystem::path game_dir = create_instance_dir_fn(out_spec);
            if (on_progress) on_progress("Extracting exported Blaze instance...", 50);
            if (!ExtractZipPrefix(zip, "minecraft/", game_dir, out_error)) {
                mz_zip_reader_end(&zip);
                return false;
            }
            mz_zip_reader_end(&zip);
            if (on_progress) on_progress("Instance imported", 100);
            return true;
        } catch (const std::exception& e) {
            mz_zip_reader_end(&zip);
            out_error = std::string("Invalid Blaze export metadata: ") + e.what();
            return false;
        }
    }

    // CurseForge manifest.json modpack
    try {
        auto mj = json::parse(cf_manifest);
        out_spec = InstalledModpackSpec{};
        out_spec.name = mj.value("name", archive_path.stem().string());
        std::string overrides_folder = mj.value("overrides", "overrides");
        if (!overrides_folder.empty() && overrides_folder.back() != '/') overrides_folder.push_back('/');

        if (mj.contains("minecraft") && mj["minecraft"].is_object()) {
            const auto& mc = mj["minecraft"];
            out_spec.mc_version = mc.value("version", "1.21.4");
            if (mc.contains("modLoaders") && mc["modLoaders"].is_array() && !mc["modLoaders"].empty()) {
                std::string lid = mc["modLoaders"][0].value("id", "");
                size_t dash = lid.find('-');
                std::string prefix = Lower(dash == std::string::npos ? lid : lid.substr(0, dash));
                std::string ver = (dash == std::string::npos) ? "" : lid.substr(dash + 1);
                if (prefix == "fabric") {
                    out_spec.loader = "Fabric";
                    out_spec.loader_version = ver;
                } else if (prefix == "quilt") {
                    out_spec.loader = "Quilt";
                    out_spec.loader_version = ver;
                } else if (prefix == "neoforge") {
                    out_spec.loader = "NeoForge";
                    out_spec.loader_version = ver;
                } else if (prefix == "forge") {
                    out_spec.loader = "Forge";
                    out_spec.loader_version = ver;
                }
            }
        }

        std::filesystem::path game_dir = create_instance_dir_fn(out_spec);
        std::error_code ec;
        std::filesystem::create_directories(game_dir / "mods", ec);
        const auto old_modpack_files = reconfigure_existing ? EnsureModpackFilesManifest(game_dir) : ModpackFileMap{};
        ModpackFileMap expected_managed;

        if (mj.contains("files") && mj["files"].is_array() && !mj["files"].empty()) {
            if (cf_api_key.empty()) {
                mz_zip_reader_end(&zip);
                out_error = "CurseForge modpack requires a CurseForge API key in Settings to resolve mod file URLs.";
                return false;
            }

            if (on_progress) on_progress("Resolving CurseForge modpack files...", 18);
            json file_ids = json::array();
            for (const auto& f : mj["files"]) {
                if (!f.value("required", true)) continue;
                int fid = f.value("fileID", 0);
                if (fid > 0) file_ids.push_back(fid);
            }

            json req_body = {{"fileIds", file_ids}};
            auto batch_resp = http::Client::PostJson(
                "https://api.curseforge.com/v1/mods/files",
                req_body.dump(),
                {{"x-api-key", cf_api_key}});
            if (!batch_resp.Ok()) {
                mz_zip_reader_end(&zip);
                out_error = "Failed to query CurseForge modpack files (HTTP " + std::to_string(batch_resp.status_code) + ").";
                return false;
            }

            auto bj = json::parse(batch_resp.body);
            std::vector<PackDownloadTask> tasks;
            if (bj.contains("data") && bj["data"].is_array()) {
                for (const auto& fd : bj["data"]) {
                    int fid = fd.value("id", 0);
                    std::string fname = fd.value("fileName", "");
                    std::string durl = fd["downloadUrl"].is_string() ? fd["downloadUrl"].get<std::string>() : "";
                    if (durl.empty()) durl = BuildForgeCdnFallbackUrl(fid, fname);
                    if (durl.empty() || fname.empty()) continue;

                    std::string subfolder = "mods";
                    if (fname.size() > 4 && Lower(fname.substr(fname.size() - 4)) == ".zip") {
                        subfolder = "resourcepacks";
                    }

                    RecordManagedFile(subfolder + "/" + fname, expected_managed);

                    PackDownloadTask t;
                    t.url = durl;
                    t.expected_size = fd.value("fileLength", static_cast<uint64_t>(0));
                    if (fd.contains("hashes") && fd["hashes"].is_array()) {
                        for (const auto& h : fd["hashes"]) {
                            if (h.value("algo", 0) == 1 && h.contains("value") && h["value"].is_string()) {
                                t.sha1 = h["value"].get<std::string>();
                                break;
                            }
                        }
                    }
                    t.preserve_disabled_dest = reconfigure_existing;
                    t.dest = game_dir / subfolder / fname;
                    tasks.push_back(std::move(t));
                }
            }

            if (!DownloadTasksParallel(tasks, on_progress, cancel_flag, 25, 63, out_error,
                                       &out_spec.kept_files, &out_spec.downloaded_files)) {
                mz_zip_reader_end(&zip);
                return false;
            }
        }

        if (on_progress) on_progress("Extracting CurseForge overrides...", 90);
        if (!ExtractZipPrefix(zip, overrides_folder, game_dir, out_error, reconfigure_existing, &expected_managed)) {
            mz_zip_reader_end(&zip);
            return false;
        }

        if (reconfigure_existing) {
            if (on_progress) on_progress("Removing obsolete mods from previous version...", 95);
            out_spec.removed_files = PruneObsoleteManagedFiles(game_dir, expected_managed, old_modpack_files);
        }
        SaveModpackFilesManifest(game_dir, expected_managed);

        mz_zip_reader_end(&zip);
        if (on_progress) on_progress("Modpack ready", 100);
        return true;
    } catch (const std::exception& e) {
        mz_zip_reader_end(&zip);
        out_error = std::string("Failed to parse CurseForge manifest.json: ") + e.what();
        return false;
    }
}

bool ModPlatform::ExportModrinthMrpack(const std::filesystem::path& game_dir,
                                       const std::filesystem::path& destination_mrpack,
                                       const MrpackExportOptions& options,
                                       ModProgressCallback on_progress,
                                       MrpackExportResult& out_result,
                                       std::string& out_error) {
    out_result = MrpackExportResult{};
    auto report = [&](const std::string& st, int pct) {
        if (on_progress) on_progress(st, pct);
    };

    std::error_code ec;
    if (!std::filesystem::exists(game_dir, ec)) {
        out_error = "Instance game directory does not exist.";
        return false;
    }

    report("Scanning instance mods, resource packs, and shaders...", 8);

    struct ScannedContent {
        std::string rel_path; // e.g. "mods/sodium.jar"
        std::filesystem::path full_path;
        uint64_t file_size = 0;
        std::string sha1;
        std::string sha512;
    };

    std::vector<ScannedContent> content_files;
    for (const char* cat : {"mods", "resourcepacks", "shaderpacks"}) {
        auto dir = game_dir / cat;
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fname = entry.path().filename().string();
            if (fname.empty() || fname.front() == '.') continue;
            // Skip disabled items when exporting a clean modpack
            if (StripDisabledSuffix(fname) != fname) continue;
            if (std::string(cat) == "mods") {
                std::string low = Lower(fname);
                if (low.size() < 4 || low.substr(low.size() - 4) != ".jar") continue;
            }
            ScannedContent sc;
            sc.rel_path = std::string(cat) + "/" + fname;
            sc.full_path = entry.path();
            sc.file_size = entry.file_size(ec);
            content_files.push_back(std::move(sc));
        }
    }

    // Hash all candidate files (SHA-1 for Modrinth lookup + SHA-512 for mrpack spec)
    report("Hashing " + std::to_string(content_files.size()) + " content file(s)...", 18);
    std::vector<std::string> all_sha1;
    all_sha1.reserve(content_files.size());
    for (size_t i = 0; i < content_files.size(); ++i) {
        if (auto h1 = crypto::Sha1FileHex(content_files[i].full_path)) {
            content_files[i].sha1 = *h1;
            all_sha1.push_back(*h1);
        }
        if (auto h512 = crypto::Sha512FileHex(content_files[i].full_path)) {
            content_files[i].sha512 = *h512;
        }
        if (!content_files.empty() && ((i % 10) == 0 || i + 1 == content_files.size())) {
            int pct = 18 + static_cast<int>((static_cast<double>(i + 1) / content_files.size()) * 22.0);
            report("Hashing content (" + std::to_string(i + 1) + "/" + std::to_string(content_files.size()) + ")...", pct);
        }
    }

    // Batch-resolve Modrinth CDN download URLs in chunks of 100 hashes
    struct ResolvedMrFile {
        std::string url;
        std::string sha1;
        std::string sha512;
        uint64_t size = 0;
    };
    std::map<std::string, ResolvedMrFile> resolved_by_sha1;
    if (!all_sha1.empty()) {
        report("Resolving Modrinth CDN download entries...", 44);
        for (size_t start = 0; start < all_sha1.size(); start += 100) {
            size_t end = std::min(all_sha1.size(), start + 100);
            json req_hashes = json::array();
            for (size_t k = start; k < end; ++k) req_hashes.push_back(all_sha1[k]);
            json payload = {{"hashes", req_hashes}, {"algorithm", "sha1"}};
            auto resp = http::Client::PostJson(
                "https://api.modrinth.com/v2/version_files",
                payload.dump(),
                std::map<std::string, std::string>{{"User-Agent", "BlazeLauncher/0.2.0 (mrpack-export)"}});
            if (!resp.Ok()) continue;
            try {
                auto vj = json::parse(resp.body);
                if (!vj.is_object()) continue;
                for (auto it = vj.begin(); it != vj.end(); ++it) {
                    const std::string hash_key = Lower(it.key());
                    const auto& ver_obj = it.value();
                    if (!ver_obj.contains("files") || !ver_obj["files"].is_array()) continue;
                    for (const auto& fobj : ver_obj["files"]) {
                        std::string f_sha1;
                        std::string f_sha512;
                        if (fobj.contains("hashes") && fobj["hashes"].is_object()) {
                            f_sha1 = Lower(fobj["hashes"].value("sha1", ""));
                            f_sha512 = Lower(fobj["hashes"].value("sha512", ""));
                        }
                        if (f_sha1 == hash_key || (f_sha1.empty() && fobj.value("primary", false))) {
                            std::string dl_url = fobj.value("url", "");
                            if (!dl_url.empty()) {
                                ResolvedMrFile rf;
                                rf.url = dl_url;
                                rf.sha1 = !f_sha1.empty() ? f_sha1 : hash_key;
                                rf.sha512 = f_sha512;
                                rf.size = fobj.value("size", static_cast<uint64_t>(0));
                                resolved_by_sha1[hash_key] = std::move(rf);
                                break;
                            }
                        }
                    }
                }
            } catch (...) {}
        }
    }

    // Build Modrinth dependencies object (resolve loader version if blank on a modded instance)
    report("Building modrinth.index.json manifest...", 56);
    json deps = json::object();
    deps["minecraft"] = options.mc_version.empty() ? "1.21.4" : options.mc_version;

    std::string low_ldr = Lower(options.loader);
    std::string dep_key;
    if (low_ldr == "fabric") dep_key = "fabric-loader";
    else if (low_ldr == "quilt") dep_key = "quilt-loader";
    else if (low_ldr == "forge") dep_key = "forge";
    else if (low_ldr == "neoforge") dep_key = "neoforge";

    if (!dep_key.empty()) {
        std::string ldr_ver = options.loader_version;
        if (ldr_ver.empty()) {
            std::vector<std::string> fetched;
            std::string lerr;
            if (mojang::LoaderInstaller::FetchLoaderVersions(options.loader, options.mc_version, fetched, lerr) &&
                !fetched.empty()) {
                ldr_ver = fetched.front();
            }
        }
        if (!ldr_ver.empty()) {
            deps[dep_key] = ldr_ver;
        }
    }

    json files_arr = json::array();
    std::vector<ScannedContent> override_content;
    for (const auto& sc : content_files) {
        auto it = resolved_by_sha1.find(sc.sha1);
        if (it != resolved_by_sha1.end() && !it->second.url.empty()) {
            const auto& rf = it->second;
            std::string h512 = !rf.sha512.empty() ? rf.sha512 : sc.sha512;
            json hashes_obj = {{"sha1", rf.sha1}};
            if (!h512.empty()) hashes_obj["sha512"] = h512;
            files_arr.push_back({
                {"path", sc.rel_path},
                {"hashes", hashes_obj},
                {"env", {{"client", "required"}, {"server", "required"}}},
                {"downloads", json::array({rf.url})},
                {"fileSize", rf.size > 0 ? rf.size : sc.file_size}
            });
            ++out_result.indexed_files;
        } else {
            override_content.push_back(sc);
        }
    }

    json index_json = {
        {"formatVersion", 1},
        {"game", "minecraft"},
        {"versionId", options.version_id.empty() ? "1.0.0" : options.version_id},
        {"name", options.pack_name.empty() ? "Blaze Modpack" : options.pack_name},
        {"summary", options.summary},
        {"files", files_arr},
        {"dependencies", deps}
    };

    if (!destination_mrpack.parent_path().empty()) {
        std::filesystem::create_directories(destination_mrpack.parent_path(), ec);
    }
    std::filesystem::remove(destination_mrpack, ec);

    mz_zip_archive zip{};
    const std::string zip_str = destination_mrpack.string();
    if (!mz_zip_writer_init_file(&zip, zip_str.c_str(), 0)) {
        out_error = "Could not create .mrpack archive at: " + zip_str;
        return false;
    }

    std::string index_str = index_json.dump(2);
    if (!mz_zip_writer_add_mem(&zip, "modrinth.index.json", index_str.data(), index_str.size(), MZ_DEFAULT_COMPRESSION)) {
        mz_zip_writer_end(&zip);
        std::filesystem::remove(destination_mrpack, ec);
        out_error = "Failed to write modrinth.index.json into .mrpack archive.";
        return false;
    }

    // Collect all override files to pack
    std::vector<std::pair<std::string, std::filesystem::path>> override_entries;
    for (const auto& sc : override_content) {
        override_entries.emplace_back("overrides/" + sc.rel_path, sc.full_path);
    }

    auto collect_dir = [&](const std::filesystem::path& dir, const std::string& zip_prefix) {
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) return;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(
                 dir, std::filesystem::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (entry.path().filename().string() == "session.lock") continue;
            auto rel = std::filesystem::relative(entry.path(), dir, ec);
            if (ec || rel.empty()) continue;
            override_entries.emplace_back(zip_prefix + "/" + rel.generic_string(), entry.path());
        }
    };

    if (options.include_configs) {
        collect_dir(game_dir / "config", "overrides/config");
        for (const char* single_file : {"options.txt", "servers.dat"}) {
            auto fp = game_dir / single_file;
            if (std::filesystem::exists(fp, ec) && std::filesystem::is_regular_file(fp, ec)) {
                override_entries.emplace_back(std::string("overrides/") + single_file, fp);
            }
        }
    }
    if (options.include_saves) {
        collect_dir(game_dir / "saves", "overrides/saves");
    }

    const size_t total_ov = override_entries.size();
    for (size_t i = 0; i < total_ov; ++i) {
        const auto& [entry_name, src_path] = override_entries[i];
        if (!mz_zip_writer_add_file(&zip,
                                    entry_name.c_str(),
                                    src_path.string().c_str(),
                                    nullptr,
                                    0,
                                    MZ_DEFAULT_COMPRESSION)) {
            mz_zip_writer_end(&zip);
            std::filesystem::remove(destination_mrpack, ec);
            out_error = "Failed adding override file: " + entry_name;
            return false;
        }
        ++out_result.override_files;
        if ((i % 8) == 0 || i + 1 == total_ov) {
            int pct = 60 + static_cast<int>((static_cast<double>(i + 1) / std::max<size_t>(1, total_ov)) * 36.0);
            report("Packing overrides (" + std::to_string(i + 1) + "/" + std::to_string(total_ov) + ")...", pct);
        }
    }

    report("Finalizing .mrpack archive...", 98);
    if (!mz_zip_writer_finalize_archive(&zip)) {
        mz_zip_writer_end(&zip);
        std::filesystem::remove(destination_mrpack, ec);
        out_error = "Failed to finalize .mrpack archive.";
        return false;
    }

    mz_zip_writer_end(&zip);
    report("Exported .mrpack successfully.", 100);
    return true;
}

} // namespace blaze::mods
