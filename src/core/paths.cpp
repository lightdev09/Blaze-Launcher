#include "core/paths.h"

#include <cstdlib>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#endif

namespace blaze::paths {

std::wstring Utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return {};
#ifdef _WIN32
    int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    if (len <= 0) return {};
    std::wstring wide(static_cast<size_t>(len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(), len);
    return wide;
#else
    return std::wstring(utf8.begin(), utf8.end());
#endif
}

std::string WideToUtf8(const std::wstring& wide) {
    if (wide.empty()) return {};
#ifdef _WIN32
    int len = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    if (len <= 0) return {};
    std::string utf8(static_cast<size_t>(len), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), utf8.data(), len, nullptr, nullptr);
    return utf8;
#else
    return std::string(wide.begin(), wide.end());
#endif
}

std::filesystem::path ExeDir() {
#ifdef _WIN32
    std::vector<wchar_t> buf(32768, L'\0');
    DWORD len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
    if (len > 0 && len < buf.size()) {
        return std::filesystem::path(std::wstring(buf.data(), len)).parent_path();
    }
#endif
    return std::filesystem::current_path();
}

std::filesystem::path DataDir() {
#ifdef _WIN32
    if (const wchar_t* appdata = _wgetenv(L"APPDATA"); appdata && *appdata) {
        return std::filesystem::path(appdata) / L"BlazeLauncher";
    }
#else
    if (const char* home = std::getenv("HOME"); home && *home) {
        return std::filesystem::path(home) / ".local" / "share" / "BlazeLauncher";
    }
#endif
    return ExeDir() / "blaze_data";
}

std::filesystem::path AssetsUiDir() {
    auto next_to_exe = ExeDir() / "assets" / "ui";
    if (std::filesystem::exists(next_to_exe)) {
        return next_to_exe;
    }
    auto cwd_assets = std::filesystem::current_path() / "assets" / "ui";
    if (std::filesystem::exists(cwd_assets)) {
        return cwd_assets;
    }
    return next_to_exe;
}

std::filesystem::path VersionsDir() { return DataDir() / "versions"; }
std::filesystem::path LibrariesDir() { return DataDir() / "libraries"; }
std::filesystem::path AssetsDir() { return DataDir() / "assets"; }
std::filesystem::path InstancesDir() { return DataDir() / "instances"; }
std::filesystem::path RuntimesDir() { return DataDir() / "runtime"; }
std::filesystem::path SkinsCacheDir() { return DataDir() / "cache" / "skins"; }

std::filesystem::path ConfigFile() { return DataDir() / "config.json"; }
std::filesystem::path AccountsFile() { return DataDir() / "accounts.json"; }
std::filesystem::path InstancesFile() { return DataDir() / "instances.json"; }

void EnsureBaseDirs() {
    std::error_code ec;
    std::filesystem::create_directories(DataDir(), ec);
    std::filesystem::create_directories(VersionsDir(), ec);
    std::filesystem::create_directories(LibrariesDir(), ec);
    std::filesystem::create_directories(AssetsDir() / "indexes", ec);
    std::filesystem::create_directories(AssetsDir() / "objects", ec);
    std::filesystem::create_directories(InstancesDir(), ec);
    std::filesystem::create_directories(RuntimesDir(), ec);
    std::filesystem::create_directories(SkinsCacheDir(), ec);
}

} // namespace blaze::paths
