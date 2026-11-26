#pragma once

#include <filesystem>
#include <string>

namespace blaze::shortcut {

// Creates a Windows Desktop .lnk shortcut that launches BlazeLauncher.exe --launch "<instance_id>"
bool CreateInstanceDesktopShortcut(const std::string& instance_id,
                                   const std::string& instance_name,
                                   std::filesystem::path& out_shortcut_path,
                                   std::string& out_error);

} // namespace blaze::shortcut
