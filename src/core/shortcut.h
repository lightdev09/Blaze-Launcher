#pragma once

#include <filesystem>
#include <string>

namespace blaze::shortcut {

// Creates a Windows Desktop .lnk shortcut that launches BlazeLauncher.exe --launch "<instance_id>"
// Uses `icon_ico_path` when non-empty and present on disk, otherwise falls back to BlazeLauncher.exe icon.
bool CreateInstanceDesktopShortcut(const std::string& instance_id,
                                   const std::string& instance_name,
                                   const std::filesystem::path& icon_ico_path,
                                   std::filesystem::path& out_shortcut_path,
                                   std::string& out_error);

} // namespace blaze::shortcut
