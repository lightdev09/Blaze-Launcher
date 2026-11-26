#pragma once

#include <filesystem>
#include <string>

namespace blaze::paths {

// Directory containing the running BlazeLauncher.exe
std::filesystem::path ExeDir();

// Root data directory (%APPDATA%/BlazeLauncher on Windows)
std::filesystem::path DataDir();

// UI assets directory next to the executable
std::filesystem::path AssetsUiDir();

// Shared Mojang caches
std::filesystem::path VersionsDir();
std::filesystem::path LibrariesDir();
std::filesystem::path AssetsDir();
std::filesystem::path InstancesDir();
std::filesystem::path RuntimesDir();
std::filesystem::path SkinsCacheDir();

// Config files
std::filesystem::path ConfigFile();
std::filesystem::path AccountsFile();
std::filesystem::path InstancesFile();

// Ensure all base directories exist
void EnsureBaseDirs();

// UTF-8 <-> UTF-16 helpers for Windows APIs
std::wstring Utf8ToWide(const std::string& utf8);
std::string WideToUtf8(const std::wstring& wide);

} // namespace blaze::paths
