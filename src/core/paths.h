#pragma once

#include <filesystem>
#include <functional>
#include <string>

namespace blaze::paths {

// Directory containing the running BlazeLauncher.exe
std::filesystem::path ExeDir();

// Default OS data directory (%APPDATA%/BlazeLauncher on Windows)
std::filesystem::path DefaultDataDir();

// Bootstrap pointer file stored in DefaultDataDir() that remembers custom data_dir relocation
std::filesystem::path StoragePointerFile();

// Load custom storage location from storage_location.json (call once early in main())
void InitDataDir();

// Active root data directory (either DefaultDataDir() or user-relocated custom folder)
std::filesystem::path DataDir();

// True if active DataDir() differs from DefaultDataDir()
bool IsCustomDataDir();

// Persist and switch active DataDir() (empty path resets to DefaultDataDir())
bool SetCustomDataDir(const std::filesystem::path& new_dir, std::string& out_error);

// Relocate Blaze Launcher's data directory (optionally copying existing data & rewriting cached paths)
bool RelocateDataDir(const std::filesystem::path& new_dir,
                     bool copy_existing,
                     bool remove_old_after_copy,
                     std::function<void(const std::string& status, int percent)> on_progress,
                     std::string& out_error);

// UI assets directory next to the executable
std::filesystem::path AssetsUiDir();

// Shared Mojang caches
std::filesystem::path VersionsDir();
std::filesystem::path LibrariesDir();
std::filesystem::path AssetsDir();
std::filesystem::path InstancesDir();
std::filesystem::path SettingsProfilesDir();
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
