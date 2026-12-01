#include "mojang/downloader.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "core/zip_util.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <chrono>
#include <fstream>
#include <mutex>
#include <thread>
#include <vector>

namespace blaze::mojang {

namespace {

using json = nlohmann::json;

bool IsFileValid(const DownloadItem& item, bool verify_sha1) {
    std::error_code ec;
    if (!std::filesystem::exists(item.path, ec)) return false;
    auto sz = std::filesystem::file_size(item.path, ec);
    if (ec) return false;
    if (item.size > 0) {
        if (sz != item.size) return false;
    } else if (sz == 0) {
        return false;
    }
    if (verify_sha1 && !item.sha1.empty()) {
        auto h = crypto::Sha1FileHex(item.path);
        if (!h || *h != item.sha1) return false;
    }
    return true;
}

bool DownloadWithRetry(const DownloadItem& item, const std::atomic<bool>& cancel_flag, std::string& out_error) {
    for (int attempt = 0; attempt < 3; ++attempt) {
        if (cancel_flag.load()) {
            out_error = "Download cancelled.";
            return false;
        }
        std::string err;
        if (http::Client::DownloadFile(item.url, item.path, err, nullptr, &cancel_flag)) {
            if (item.sha1.empty()) return true;
            auto h = crypto::Sha1FileHex(item.path);
            if (h && *h == item.sha1) return true;
            out_error = "SHA-1 mismatch for " + item.path.filename().string();
        } else {
            out_error = err;
        }
    }
    return false;
}

bool DownloadBatchParallel(const std::string& stage_name,
                           const std::vector<DownloadItem>& items,
                           int base_done,
                           int grand_total,
                           const DownloadProgressCallback& on_progress,
                           const std::atomic<bool>& cancel_flag,
                           bool verify_sha1,
                           std::string& out_error) {
    if (items.empty()) return true;

    // Fast pre-filter: skip already-valid files without spawning threads or spamming UI callbacks!
    std::vector<size_t> missing_indices;
    if (!verify_sha1) {
        missing_indices.reserve(64);
        for (size_t i = 0; i < items.size(); ++i) {
            if (cancel_flag.load()) {
                out_error = "Download cancelled.";
                return false;
            }
            if (!IsFileValid(items[i], false)) {
                missing_indices.push_back(i);
            }
        }
        if (missing_indices.empty()) {
            if (on_progress) {
                int done = base_done + static_cast<int>(items.size());
                float pct = (grand_total > 0) ? (100.0f * static_cast<float>(done) / static_cast<float>(grand_total)) : 100.0f;
                on_progress({stage_name, done, grand_total, pct});
            }
            return true;
        }
    } else {
        missing_indices.resize(items.size());
        for (size_t i = 0; i < items.size(); ++i) missing_indices[i] = i;
    }

    const int already_valid = static_cast<int>(items.size() - missing_indices.size());
    std::atomic<size_t> next_idx{0};
    std::atomic<int> completed{already_valid};
    std::atomic<bool> failed{false};
    std::mutex err_mutex;
    std::mutex report_mutex;
    auto last_report = std::chrono::steady_clock::now() - std::chrono::milliseconds(200);
    std::string first_error;

    auto report = [&](bool force) {
        if (!on_progress) return;
        std::lock_guard<std::mutex> rlk(report_mutex);
        auto now = std::chrono::steady_clock::now();
        if (!force && (now - last_report) < std::chrono::milliseconds(75)) return;
        last_report = now;
        int done = base_done + completed.load();
        DownloadProgress p;
        p.stage = stage_name;
        p.completed_files = done;
        p.total_files = grand_total;
        p.percent = (grand_total > 0) ? (100.0f * static_cast<float>(done) / static_cast<float>(grand_total)) : 100.0f;
        on_progress(p);
    };

    const unsigned int worker_count = std::min<unsigned int>(16U, std::max<unsigned int>(1U, static_cast<unsigned int>(missing_indices.size())));
    std::vector<std::thread> workers;
    workers.reserve(worker_count);

    for (unsigned int w = 0; w < worker_count; ++w) {
        workers.emplace_back([&]() {
            for (;;) {
                if (cancel_flag.load() || failed.load()) return;
                size_t slot = next_idx.fetch_add(1);
                if (slot >= missing_indices.size()) return;

                const auto& item = items[missing_indices[slot]];
                if (!verify_sha1 || !IsFileValid(item, true)) {
                    std::string err;
                    if (!DownloadWithRetry(item, cancel_flag, err)) {
                        failed.store(true);
                        std::lock_guard<std::mutex> lock(err_mutex);
                        if (first_error.empty()) first_error = err;
                        return;
                    }
                }
                completed.fetch_add(1);
                report(false);
            }
        });
    }

    for (auto& t : workers) {
        if (t.joinable()) t.join();
    }

    report(true);

    if (cancel_flag.load()) {
        out_error = "Download cancelled.";
        return false;
    }
    if (failed.load()) {
        out_error = first_error.empty() ? "One or more files failed to download." : first_error;
        return false;
    }
    return true;
}

} // namespace

bool GameDownloader::PrepareVersion(const VersionDetails& details,
                                    DownloadProgressCallback on_progress,
                                    const std::atomic<bool>& cancel_flag,
                                    std::string& out_error,
                                    bool full_hash_verify) {
    paths::EnsureBaseDirs();

    // 1. Ensure Asset Index JSON is downloaded
    if (!details.asset_index_file.url.empty() && !IsFileValid(details.asset_index_file, full_hash_verify)) {
        if (on_progress) {
            on_progress({"Fetching asset index...", 0, 1, 4.0f});
        }
        if (!DownloadWithRetry(details.asset_index_file, cancel_flag, out_error)) {
            return false;
        }
    }

    // Check fast asset-index verified stamp so repeat launches skip parsing & statting 4,000+ asset files!
    std::error_code ec;
    auto asset_stamp = details.asset_index_file.path;
    asset_stamp += ".verified";
    const bool assets_fast_stamped =
        !full_hash_verify &&
        !details.asset_index_file.path.empty() &&
        std::filesystem::exists(asset_stamp, ec) &&
        std::filesystem::exists(paths::AssetsDir() / "objects", ec);

    // Parse asset objects only if not fast-stamped (or when performing full integrity repair)
    std::vector<DownloadItem> asset_items;
    if (!assets_fast_stamped && !details.asset_index_file.path.empty() && std::filesystem::exists(details.asset_index_file.path, ec)) {
        std::ifstream ifs(details.asset_index_file.path);
        if (ifs) {
            try {
                json idx_json;
                ifs >> idx_json;
                if (idx_json.contains("objects") && idx_json["objects"].is_object()) {
                    asset_items.reserve(idx_json["objects"].size());
                    for (auto it = idx_json["objects"].begin(); it != idx_json["objects"].end(); ++it) {
                        std::string hash = it.value().value("hash", "");
                        uint64_t size = it.value().value("size", static_cast<uint64_t>(0));
                        if (hash.size() < 2) continue;
                        std::string prefix = hash.substr(0, 2);
                        DownloadItem di;
                        di.url = "https://resources.download.minecraft.net/" + prefix + "/" + hash;
                        di.sha1 = hash;
                        di.size = size;
                        di.path = paths::AssetsDir() / "objects" / prefix / hash;
                        asset_items.push_back(std::move(di));
                    }
                }
            } catch (const std::exception& e) {
                out_error = std::string("Failed to parse asset index: ") + e.what();
                return false;
            }
        }
    }

    // Build core files batch (client JAR + downloadable libraries + native JARs)
    std::vector<DownloadItem> core_items;
    core_items.reserve(1 + details.libraries.size() + details.natives.size());
    if (!details.client_jar.url.empty()) {
        core_items.push_back(details.client_jar);
    }
    for (const auto& lib : details.libraries) {
        if (!lib.url.empty()) {
            core_items.push_back(lib);
        }
    }
    for (const auto& nat : details.natives) {
        if (!nat.file.url.empty()) {
            core_items.push_back(nat.file);
        }
    }

    const int grand_total = static_cast<int>(core_items.size() + asset_items.size());

    // 2. Download missing client JAR & libraries
    if (!DownloadBatchParallel("Downloading game & libraries...",
                               core_items,
                               0,
                               grand_total,
                               on_progress,
                               cancel_flag,
                               full_hash_verify,
                               out_error)) {
        return false;
    }

    // 3. Download missing assets (skipped in <1ms when already verified!)
    if (!asset_items.empty()) {
        if (!DownloadBatchParallel("Verifying & downloading assets...",
                                   asset_items,
                                   static_cast<int>(core_items.size()),
                                   grand_total,
                                   on_progress,
                                   cancel_flag,
                                   full_hash_verify,
                                   out_error)) {
            return false;
        }
        // Mark asset index verified so subsequent launches are instant
        if (!details.asset_index_file.path.empty()) {
            std::ofstream stamp_ofs(asset_stamp, std::ios::trunc);
            if (stamp_ofs) stamp_ofs << details.asset_index_id << "\n";
        }
    }

    // 4. Extract legacy native DLLs (only if missing or full verify requested)
    auto natives_dir = paths::VersionsDir() / details.id / "natives";
    std::filesystem::create_directories(natives_dir, ec);
    if (!details.natives.empty()) {
        auto nat_stamp = natives_dir / ".natives_ok";
        if (full_hash_verify || !std::filesystem::exists(nat_stamp, ec)) {
            if (on_progress) {
                on_progress({"Extracting native libraries...", grand_total, grand_total, 99.0f});
            }
            for (const auto& nat : details.natives) {
                if (!zip::ExtractArchive(nat.file.path, natives_dir, nat.exclude_prefixes, out_error)) {
                    return false;
                }
            }
            std::ofstream nofs(nat_stamp, std::ios::trunc);
            if (nofs) nofs << "ok\n";
        }
    }

    if (on_progress) {
        on_progress({"Ready to launch!", grand_total, grand_total, 100.0f});
    }
    return true;
}

bool GameDownloader::DownloadManagedJava(const std::string& component,
                                         DownloadProgressCallback on_progress,
                                         const std::atomic<bool>& cancel_flag,
                                         std::filesystem::path& out_java_exe,
                                         std::string& out_error) {
    paths::EnsureBaseDirs();
    auto rt_root = paths::RuntimesDir() / component;
    auto java_exe = rt_root / "bin" / "java.exe";

    if (on_progress) {
        on_progress({"Fetching Mojang Java runtime index (" + component + ")...", 0, 1, 2.0f});
    }

    constexpr const char* kJavaAllUrl =
        "https://piston-meta.mojang.com/v1/products/java-runtime/2ec0cc96c44e5a76b9c8b7c39df7210883d12871/all.json";
    auto all_resp = http::Client::Get(kJavaAllUrl);
    if (!all_resp.Ok()) {
        out_error = "Failed to fetch Mojang Java runtime manifest: " +
                    (all_resp.error.empty() ? ("HTTP " + std::to_string(all_resp.status_code)) : all_resp.error);
        return false;
    }

    std::string manifest_url;
    try {
        auto j = json::parse(all_resp.body);
        const std::string plat = "windows-x64";
        if (!j.contains(plat) || !j[plat].contains(component) || j[plat][component].empty()) {
            out_error = "Mojang Java runtime '" + component + "' not found for " + plat;
            return false;
        }
        manifest_url = j[plat][component][0].at("manifest").at("url").get<std::string>();
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Java runtime index: ") + e.what();
        return false;
    }

    auto man_resp = http::Client::Get(manifest_url);
    if (!man_resp.Ok()) {
        out_error = "Failed to fetch Java component manifest: " +
                    (man_resp.error.empty() ? ("HTTP " + std::to_string(man_resp.status_code)) : man_resp.error);
        return false;
    }

    std::vector<DownloadItem> files;
    std::error_code ec;
    std::filesystem::create_directories(rt_root, ec);

    try {
        auto mj = json::parse(man_resp.body);
        if (mj.contains("files") && mj["files"].is_object()) {
            for (auto it = mj["files"].begin(); it != mj["files"].end(); ++it) {
                const std::string rel = it.key();
                const auto& entry = it.value();
                const std::string type = entry.value("type", "");
                auto dest = rt_root / rel;
                if (type == "directory") {
                    std::filesystem::create_directories(dest, ec);
                } else if (type == "file" && entry.contains("downloads") && entry["downloads"].contains("raw")) {
                    const auto& raw = entry["downloads"]["raw"];
                    DownloadItem di;
                    di.url = raw.at("url").get<std::string>();
                    di.sha1 = raw.value("sha1", "");
                    di.size = raw.value("size", static_cast<uint64_t>(0));
                    di.path = dest;
                    files.push_back(std::move(di));
                }
            }
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Java component files: ") + e.what();
        return false;
    }

    if (!DownloadBatchParallel("Downloading Java runtime (" + component + ")...",
                               files,
                               0,
                               static_cast<int>(files.size()),
                               on_progress,
                               cancel_flag,
                               false,
                               out_error)) {
        return false;
    }

    if (!std::filesystem::exists(java_exe, ec)) {
        out_error = "Downloaded Java runtime is missing bin/java.exe";
        return false;
    }
    out_java_exe = java_exe;
    return true;
}

} // namespace blaze::mojang
