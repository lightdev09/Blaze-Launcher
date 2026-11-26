#include "mojang/java_finder.h"
#include "core/paths.h"
#include "core/process.h"

#include <algorithm>
#include <cstdlib>
#include <regex>
#include <set>
#include <sstream>

namespace blaze::mojang {

namespace {

void AddIfJavaExists(const std::filesystem::path& candidate, std::set<std::string>& seen, std::vector<std::filesystem::path>& out) {
    std::error_code ec;
    if (!std::filesystem::exists(candidate, ec) || !std::filesystem::is_regular_file(candidate, ec)) return;
    auto canonical = std::filesystem::weakly_canonical(candidate, ec);
    std::string key = canonical.string();
    std::transform(key.begin(), key.end(), key.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    if (seen.insert(key).second) {
        out.push_back(canonical);
    }
}

void ScanVendorRoot(const std::filesystem::path& root, std::set<std::string>& seen, std::vector<std::filesystem::path>& out) {
    std::error_code ec;
    if (!std::filesystem::exists(root, ec) || !std::filesystem::is_directory(root, ec)) return;
    for (const auto& entry : std::filesystem::directory_iterator(root, ec)) {
        if (!entry.is_directory(ec)) continue;
        AddIfJavaExists(entry.path() / "bin" / "javaw.exe", seen, out);
        AddIfJavaExists(entry.path() / "bin" / "java.exe", seen, out);
        // Official Minecraft launcher nested runtime layout
        AddIfJavaExists(entry.path() / "windows-x64" / entry.path().filename() / "bin" / "javaw.exe", seen, out);
    }
}

} // namespace

std::optional<JavaRuntime> JavaFinder::InspectJava(const std::filesystem::path& java_exe) {
    std::error_code ec;
    if (!std::filesystem::exists(java_exe, ec)) return std::nullopt;

    // Prefer java.exe for `-version` check because javaw.exe suppresses console output on Windows
    std::filesystem::path probe_exe = java_exe;
    if (probe_exe.filename() == "javaw.exe") {
        auto console_sibling = probe_exe.parent_path() / "java.exe";
        if (std::filesystem::exists(console_sibling, ec)) {
            probe_exe = console_sibling;
        }
    }

    std::string output;
    int exit_code = -1;
    if (!proc::RunCaptureOutput(probe_exe, {"-version"}, output, exit_code) || output.empty()) {
        return std::nullopt;
    }

    JavaRuntime rt;
    rt.executable = java_exe;

    std::regex ver_re(R"re(version\s+"([^"]+)")re");
    std::smatch match;
    if (std::regex_search(output, match, ver_re) && match.size() >= 2) {
        rt.version_string = match[1].str();
        std::string v = rt.version_string;
        if (v.rfind("1.", 0) == 0 && v.size() > 2) {
            v = v.substr(2);
        }
        try {
            rt.major_version = std::stoi(v);
        } catch (...) {
            rt.major_version = 0;
        }
    }

    if (output.find("Temurin") != std::string::npos || output.find("Adoptium") != std::string::npos) {
        rt.vendor = "Eclipse Temurin";
    } else if (output.find("Microsoft") != std::string::npos) {
        rt.vendor = "Microsoft OpenJDK";
    } else if (output.find("Zulu") != std::string::npos) {
        rt.vendor = "Azul Zulu";
    } else if (output.find("Graal") != std::string::npos) {
        rt.vendor = "GraalVM";
    } else if (output.find("OpenJDK") != std::string::npos) {
        rt.vendor = "OpenJDK";
    } else {
        rt.vendor = "Java";
    }

    if (rt.major_version <= 0) return std::nullopt;
    return rt;
}

std::vector<JavaRuntime> JavaFinder::DiscoverRuntimes() {
    std::set<std::string> seen;
    std::vector<std::filesystem::path> candidates;

#ifdef _WIN32
    if (const wchar_t* jh = _wgetenv(L"JAVA_HOME"); jh && *jh) {
        std::filesystem::path root(jh);
        AddIfJavaExists(root / "bin" / "javaw.exe", seen, candidates);
        AddIfJavaExists(root / "bin" / "java.exe", seen, candidates);
    }

    if (const wchar_t* path_env = _wgetenv(L"PATH"); path_env && *path_env) {
        std::wstringstream ss(path_env);
        std::wstring part;
        while (std::getline(ss, part, L';')) {
            if (part.empty()) continue;
            std::filesystem::path dir(part);
            AddIfJavaExists(dir / "javaw.exe", seen, candidates);
            AddIfJavaExists(dir / "java.exe", seen, candidates);
        }
    }

    // Scan Blaze Launcher's own managed runtimes first
    ScanVendorRoot(paths::RuntimesDir(), seen, candidates);

    if (const wchar_t* appdata = _wgetenv(L"APPDATA"); appdata && *appdata) {
        std::filesystem::path ad(appdata);
        ScanVendorRoot(ad / "ModrinthApp" / "meta" / "java_versions", seen, candidates);
        ScanVendorRoot(ad / "PrismLauncher" / "java", seen, candidates);
    }

    if (const wchar_t* local_app = _wgetenv(L"LOCALAPPDATA"); local_app && *local_app) {
        std::filesystem::path la(local_app);
        ScanVendorRoot(la / "Programs" / "Eclipse Adoptium", seen, candidates);
        ScanVendorRoot(la / "Programs" / "Java", seen, candidates);
        ScanVendorRoot(la / "Programs" / "Microsoft", seen, candidates);
        ScanVendorRoot(la / "Packages" / "Microsoft.4297127D64EC6_8wekyb3d8bbwe" / "LocalCache" / "Local" / "runtime", seen, candidates);
    }

    if (const wchar_t* pf = _wgetenv(L"ProgramFiles"); pf && *pf) {
        std::filesystem::path p(pf);
        ScanVendorRoot(p / "Eclipse Adoptium", seen, candidates);
        ScanVendorRoot(p / "Java", seen, candidates);
        ScanVendorRoot(p / "Microsoft", seen, candidates);
        ScanVendorRoot(p / "Zulu", seen, candidates);
        ScanVendorRoot(p / "BellSoft", seen, candidates);
        ScanVendorRoot(p / "Minecraft Launcher" / "runtime", seen, candidates);
    }

    if (const wchar_t* pf86 = _wgetenv(L"ProgramFiles(x86)"); pf86 && *pf86) {
        std::filesystem::path p86(pf86);
        ScanVendorRoot(p86 / "Minecraft Launcher" / "runtime", seen, candidates);
    }
#endif

    // Prefer javaw.exe over java.exe when both exist in the exact same bin/ directory
    std::vector<std::filesystem::path> filtered;
    std::set<std::string> bin_dirs_with_javaw;
    for (const auto& c : candidates) {
        if (c.filename() == "javaw.exe") {
            std::string dir = c.parent_path().string();
            std::transform(dir.begin(), dir.end(), dir.begin(), [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
            bin_dirs_with_javaw.insert(dir);
        }
    }
    for (const auto& c : candidates) {
        if (c.filename() == "java.exe") {
            std::string dir = c.parent_path().string();
            std::transform(dir.begin(), dir.end(), dir.begin(), [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
            if (bin_dirs_with_javaw.count(dir)) continue;
        }
        filtered.push_back(c);
    }

    std::vector<JavaRuntime> runtimes;
    for (const auto& exe : filtered) {
        if (auto rt = InspectJava(exe)) {
            runtimes.push_back(std::move(*rt));
        }
    }

    std::sort(runtimes.begin(), runtimes.end(), [](const JavaRuntime& a, const JavaRuntime& b) {
        return a.major_version > b.major_version;
    });
    return runtimes;
}

std::optional<JavaRuntime> JavaFinder::SelectBest(const std::vector<JavaRuntime>& runtimes,
                                                  int required_major,
                                                  const std::string& custom_override_path) {
    if (!custom_override_path.empty()) {
        if (auto custom = InspectJava(std::filesystem::path(custom_override_path))) {
            return custom;
        }
    }
    if (runtimes.empty()) return std::nullopt;

    // 1. Exact major version match
    for (const auto& rt : runtimes) {
        if (rt.major_version == required_major) return rt;
    }
    // 2. Smallest major version >= required_major
    std::optional<JavaRuntime> best_higher;
    for (const auto& rt : runtimes) {
        if (rt.major_version >= required_major) {
            if (!best_higher || rt.major_version < best_higher->major_version) {
                best_higher = rt;
            }
        }
    }
    if (best_higher) return best_higher;

    // Do NOT silently fall back to an older Java (e.g. Java 21 for MC 26.3 which requires Java 25)
    return std::nullopt;
}

} // namespace blaze::mojang
