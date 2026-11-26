#include "core/shortcut.h"
#include "core/paths.h"

#ifdef _WIN32
#include <windows.h>
#include <objbase.h>
#include <shlobj.h>
#include <shobjidl.h>
#endif

#include <algorithm>

namespace blaze::shortcut {

namespace {

std::string SanitizeShortcutName(const std::string& raw) {
    std::string out;
    out.reserve(raw.size());
    for (char c : raw) {
        if (c == '<' || c == '>' || c == ':' || c == '"' ||
            c == '/' || c == '\\' || c == '|' || c == '?' || c == '*' ||
            static_cast<unsigned char>(c) < 32) {
            out.push_back('_');
        } else {
            out.push_back(c);
        }
    }
    while (!out.empty() && (out.back() == ' ' || out.back() == '.')) {
        out.pop_back();
    }
    if (out.empty()) out = "Minecraft Instance";
    return out;
}

} // namespace

bool CreateInstanceDesktopShortcut(const std::string& instance_id,
                                   const std::string& instance_name,
                                   const std::filesystem::path& icon_ico_path,
                                   std::filesystem::path& out_shortcut_path,
                                   std::string& out_error) {
#ifdef _WIN32
    wchar_t exe_buf[MAX_PATH * 4] = {};
    DWORD exe_len = GetModuleFileNameW(nullptr, exe_buf, static_cast<DWORD>(std::size(exe_buf)));
    if (exe_len == 0 || exe_len >= std::size(exe_buf)) {
        out_error = "Could not determine BlazeLauncher.exe path.";
        return false;
    }
    std::filesystem::path exe_path(exe_buf);
    std::filesystem::path exe_dir = exe_path.parent_path();

    std::filesystem::path desktop_dir;
    PWSTR known_desktop = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &known_desktop)) && known_desktop) {
        desktop_dir = std::filesystem::path(known_desktop);
        CoTaskMemFree(known_desktop);
    } else if (const wchar_t* user_profile = _wgetenv(L"USERPROFILE")) {
        desktop_dir = std::filesystem::path(user_profile) / L"Desktop";
    } else {
        out_error = "Could not resolve Windows Desktop folder.";
        return false;
    }

    std::error_code ec;
    if (!std::filesystem::exists(desktop_dir, ec)) {
        out_error = "Desktop folder does not exist: " + desktop_dir.string();
        return false;
    }

    std::string safe_title = SanitizeShortcutName(instance_name);
    out_shortcut_path = desktop_dir / paths::Utf8ToWide(safe_title + ".lnk");

    HRESULT co_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    const bool must_uninit = (co_hr == S_OK || co_hr == S_FALSE);

    IShellLinkW* shell_link = nullptr;
    HRESULT hr = CoCreateInstance(
        CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_IShellLinkW, reinterpret_cast<void**>(&shell_link));
    if (FAILED(hr) || !shell_link) {
        if (must_uninit) CoUninitialize();
        out_error = "Failed to initialize Windows ShellLink COM object.";
        return false;
    }

    std::wstring args = L"--launch \"" + paths::Utf8ToWide(instance_id) + L"\"";
    std::wstring desc = L"Launch " + paths::Utf8ToWide(instance_name) + L" with Blaze Launcher";

    shell_link->SetPath(exe_path.wstring().c_str());
    shell_link->SetArguments(args.c_str());
    shell_link->SetWorkingDirectory(exe_dir.wstring().c_str());
    shell_link->SetDescription(desc.c_str());

    if (!icon_ico_path.empty() && std::filesystem::exists(icon_ico_path, ec)) {
        shell_link->SetIconLocation(icon_ico_path.wstring().c_str(), 0);
    } else {
        shell_link->SetIconLocation(exe_path.wstring().c_str(), 0);
    }

    IPersistFile* persist_file = nullptr;
    hr = shell_link->QueryInterface(IID_IPersistFile, reinterpret_cast<void**>(&persist_file));
    if (FAILED(hr) || !persist_file) {
        shell_link->Release();
        if (must_uninit) CoUninitialize();
        out_error = "Failed to query IPersistFile for Desktop shortcut.";
        return false;
    }

    hr = persist_file->Save(out_shortcut_path.wstring().c_str(), TRUE);
    persist_file->Release();
    shell_link->Release();
    if (must_uninit) CoUninitialize();

    if (FAILED(hr)) {
        out_error = "Failed to write shortcut file to Desktop.";
        return false;
    }
    return true;
#else
    (void)instance_id;
    (void)instance_name;
    (void)icon_ico_path;
    (void)out_shortcut_path;
    out_error = "Desktop shortcuts are currently implemented on Windows.";
    return false;
#endif
}

} // namespace blaze::shortcut
