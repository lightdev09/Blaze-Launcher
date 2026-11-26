#include "mojang/loader_installer.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <fstream>
#include <sstream>

namespace blaze::mojang {

namespace {

using json = nlohmann::json;

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string MavenToPath(const std::string& coords) {
    std::vector<std::string> parts;
    std::stringstream ss(coords);
    std::string seg;
    while (std::getline(ss, seg, ':')) parts.push_back(seg);
    if (parts.size() < 3) return {};

    std::string group = parts[0];
    for (char& c : group) {
        if (c == '.') c = '/';
    }
    std::string artifact = parts[1];
    std::string version = parts[2];
    std::string file = artifact + "-" + version;
    if (parts.size() >= 4 && !parts[3].empty()) {
        file += "-" + parts[3];
    }
    file += ".jar";
    return group + "/" + artifact + "/" + version + "/" + file;
}

std::string MetaBaseUrl(const std::string& loader_lower) {
    if (loader_lower == "quilt") return "https://meta.quiltmc.org/v3";
    return "https://meta.fabricmc.net/v2";
}

std::string DefaultMavenBase(const std::string& loader_lower) {
    if (loader_lower == "quilt") return "https://maven.quiltmc.org/repository/release/";
    return "https://maven.fabricmc.net/";
}

void AppendProfileArgs(const json& arr, std::vector<std::string>& out) {
    if (!arr.is_array()) return;
    for (const auto& item : arr) {
        if (item.is_string()) {
            out.push_back(item.get<std::string>());
        }
    }
}

} // namespace

bool LoaderInstaller::FetchLoaderVersions(const std::string& loader,
                                          const std::string& mc_version,
                                          std::vector<std::string>& out_versions,
                                          std::string& out_error) {
    out_versions.clear();
    std::string l = Lower(loader);
    if (l != "fabric" && l != "quilt") {
        return true;
    }

    std::string url = MetaBaseUrl(l) + "/versions/loader/" + http::Client::UrlEncode(mc_version);
    auto resp = http::Client::Get(url);
    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Could not fetch " + loader + " versions for Minecraft " + mc_version +
                           " (HTTP " + std::to_string(resp.status_code) + ")")
                        : resp.error;
        return false;
    }

    try {
        auto arr = json::parse(resp.body);
        if (!arr.is_array()) {
            out_error = "Unexpected loader metadata response.";
            return false;
        }
        for (const auto& entry : arr) {
            if (entry.contains("loader") && entry["loader"].is_object()) {
                std::string ver = entry["loader"].value("version", "");
                if (!ver.empty()) out_versions.push_back(ver);
            }
        }
        if (out_versions.empty()) {
            out_error = loader + " does not list any loader builds for Minecraft " + mc_version + " yet.";
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid loader metadata JSON: ") + e.what();
        return false;
    }
}

bool LoaderInstaller::ApplyLoaderProfile(const std::string& loader,
                                         const std::string& mc_version,
                                         const std::string& requested_loader_version,
                                         VersionDetails& in_out_details,
                                         std::string& out_resolved_loader_version,
                                         std::string& out_error) {
    std::string l = Lower(loader);
    if (l.empty() || l == "vanilla") {
        out_resolved_loader_version.clear();
        return true;
    }

    if (l != "fabric" && l != "quilt") {
        out_error = "Automatic loader installation currently supports Vanilla, Fabric, and Quilt.";
        return false;
    }

    std::string loader_ver = requested_loader_version;
    if (loader_ver.empty() || loader_ver == "latest") {
        std::vector<std::string> available;
        if (!FetchLoaderVersions(loader, mc_version, available, out_error) || available.empty()) {
            return false;
        }
        loader_ver = available.front();
    }
    out_resolved_loader_version = loader_ver;

    std::string profile_id = mc_version + "-" + l + "-" + loader_ver;
    auto profile_dir = paths::VersionsDir() / profile_id;
    std::error_code ec;
    std::filesystem::create_directories(profile_dir, ec);
    auto profile_json_path = profile_dir / (profile_id + ".json");

    if (!std::filesystem::exists(profile_json_path, ec)) {
        std::string url = MetaBaseUrl(l) + "/versions/loader/" +
                          http::Client::UrlEncode(mc_version) + "/" +
                          http::Client::UrlEncode(loader_ver) + "/profile/json";
        if (!http::Client::DownloadFile(url, profile_json_path, out_error)) {
            return false;
        }
    }

    std::ifstream ifs(profile_json_path);
    if (!ifs) {
        out_error = "Could not open cached loader profile JSON: " + profile_json_path.string();
        return false;
    }

    try {
        json pj;
        ifs >> pj;

        std::string main_cls = pj.value("mainClass", "");
        if (!main_cls.empty()) {
            in_out_details.main_class = main_cls;
        }

        // Prepend loader libraries before vanilla libraries so Mixin / ASM overrides win on classpath
        std::vector<DownloadItem> loader_libs;
        if (pj.contains("libraries") && pj["libraries"].is_array()) {
            for (const auto& lib : pj["libraries"]) {
                std::string name = lib.value("name", "");
                std::string rel = MavenToPath(name);
                if (rel.empty()) continue;

                std::string base_url = lib.value("url", "");
                if (base_url.empty()) {
                    if (lib.contains("downloads") && lib["downloads"].contains("artifact") &&
                        lib["downloads"]["artifact"].contains("url")) {
                        base_url = "";
                    } else {
                        base_url = DefaultMavenBase(l);
                    }
                }
                if (!base_url.empty() && base_url.back() != '/') base_url.push_back('/');

                DownloadItem item;
                if (lib.contains("downloads") && lib["downloads"].contains("artifact")) {
                    const auto& art = lib["downloads"]["artifact"];
                    item.url = art.value("url", base_url + rel);
                    item.sha1 = art.value("sha1", "");
                    item.size = art.value("size", static_cast<uint64_t>(0));
                } else {
                    item.url = base_url + rel;
                    item.sha1 = lib.value("sha1", "");
                    item.size = lib.value("size", static_cast<uint64_t>(0));
                }
                item.path = paths::LibrariesDir() / rel;
                loader_libs.push_back(std::move(item));
            }
        }

        if (!loader_libs.empty()) {
            loader_libs.insert(loader_libs.end(),
                               in_out_details.libraries.begin(),
                               in_out_details.libraries.end());
            in_out_details.libraries = std::move(loader_libs);
        }

        if (pj.contains("arguments") && pj["arguments"].is_object()) {
            const auto& args = pj["arguments"];
            if (args.contains("jvm")) AppendProfileArgs(args["jvm"], in_out_details.jvm_args);
            if (args.contains("game")) AppendProfileArgs(args["game"], in_out_details.game_args);
        }

        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse ") + loader + " profile JSON: " + e.what();
        return false;
    }
}

} // namespace blaze::mojang
