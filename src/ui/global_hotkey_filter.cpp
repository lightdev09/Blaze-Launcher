#include "ui/global_hotkey_filter.h"

#include <QByteArray>

#include <algorithm>
#include <cctype>
#include <sstream>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#endif

namespace blaze::ui {

namespace {

std::string TrimUpper(std::string s) {
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.front()))) s.erase(s.begin());
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.back()))) s.pop_back();
    for (char& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

} // namespace

GlobalHotkeyFilter::~GlobalHotkeyFilter() {
    UnregisterAll();
}

void GlobalHotkeyFilter::SetCallbacks(std::function<void()> on_blaze_bar, std::function<void()> on_privacy) {
    on_blaze_bar_ = std::move(on_blaze_bar);
    on_privacy_ = std::move(on_privacy);
}

bool GlobalHotkeyFilter::ParseShortcutString(const std::string& shortcut,
                                             unsigned int& out_modifiers,
                                             unsigned int& out_vk,
                                             std::string& out_normalized) {
    out_modifiers = 0;
    out_vk = 0;
    out_normalized.clear();
#ifdef _WIN32
    std::vector<std::string> tokens;
    std::stringstream ss(shortcut);
    std::string part;
    while (std::getline(ss, part, '+')) {
        std::string t = TrimUpper(part);
        if (!t.empty()) tokens.push_back(std::move(t));
    }
    if (tokens.empty()) return false;

    bool has_ctrl = false, has_alt = false, has_shift = false, has_win = false;
    std::string key_tok;
    for (const auto& t : tokens) {
        if (t == "CTRL" || t == "CONTROL") {
            has_ctrl = true;
        } else if (t == "ALT") {
            has_alt = true;
        } else if (t == "SHIFT") {
            has_shift = true;
        } else if (t == "WIN" || t == "META" || t == "SUPER") {
            has_win = true;
        } else {
            key_tok = t;
        }
    }
    if (key_tok.empty()) return false;

    unsigned int vk = 0;
    std::string key_label = key_tok;
    if (key_tok.size() == 1 && key_tok[0] >= 'A' && key_tok[0] <= 'Z') {
        vk = static_cast<unsigned int>(key_tok[0]);
    } else if (key_tok.size() == 1 && key_tok[0] >= '0' && key_tok[0] <= '9') {
        vk = static_cast<unsigned int>(key_tok[0]);
    } else if (key_tok == "TAB") {
        vk = VK_TAB;
        key_label = "Tab";
    } else if (key_tok == "SPACE") {
        vk = VK_SPACE;
        key_label = "Space";
    } else if (key_tok == "`" || key_tok == "TILDE" || key_tok == "GRAVE") {
        vk = VK_OEM_3;
        key_label = "`";
    } else if (key_tok.size() >= 2 && key_tok[0] == 'F') {
        try {
            int fnum = std::stoi(key_tok.substr(1));
            if (fnum >= 1 && fnum <= 24) {
                vk = static_cast<unsigned int>(VK_F1 + (fnum - 1));
                key_label = "F" + std::to_string(fnum);
            }
        } catch (...) {}
    }

    if (vk == 0) return false;
    // Require at least one modifier for non-Function keys so normal typing is never intercepted
    const bool is_fn_key = (vk >= VK_F1 && vk <= VK_F24);
    if (!is_fn_key && !has_ctrl && !has_alt && !has_win) {
        return false;
    }

    unsigned int mods = MOD_NOREPEAT;
    if (has_ctrl) mods |= MOD_CONTROL;
    if (has_alt) mods |= MOD_ALT;
    if (has_shift) mods |= MOD_SHIFT;
    if (has_win) mods |= MOD_WIN;

    std::string norm;
    if (has_ctrl) norm += "Ctrl+";
    if (has_alt) norm += "Alt+";
    if (has_shift) norm += "Shift+";
    if (has_win) norm += "Win+";
    norm += key_label;

    out_modifiers = mods;
    out_vk = vk;
    out_normalized = std::move(norm);
    return true;
#else
    (void)shortcut;
    return false;
#endif
}

bool GlobalHotkeyFilter::RegisterBlazeBarHotkey(const std::string& shortcut, std::string& out_normalized) {
#ifdef _WIN32
    if (bar_registered_) {
        ::UnregisterHotKey(nullptr, kBlazeBarHotkeyId);
        bar_registered_ = false;
    }
    unsigned int mods = 0, vk = 0;
    if (!ParseShortcutString(shortcut, mods, vk, out_normalized)) {
        return false;
    }
    if (::RegisterHotKey(nullptr, kBlazeBarHotkeyId, mods, vk) != 0) {
        bar_registered_ = true;
        return true;
    }
    return false;
#else
    (void)shortcut;
    (void)out_normalized;
    return false;
#endif
}

bool GlobalHotkeyFilter::RegisterPrivacyHotkey(const std::string& shortcut, std::string& out_normalized) {
#ifdef _WIN32
    if (privacy_registered_) {
        ::UnregisterHotKey(nullptr, kPrivacyHotkeyId);
        privacy_registered_ = false;
    }
    unsigned int mods = 0, vk = 0;
    if (!ParseShortcutString(shortcut, mods, vk, out_normalized)) {
        return false;
    }
    if (::RegisterHotKey(nullptr, kPrivacyHotkeyId, mods, vk) != 0) {
        privacy_registered_ = true;
        return true;
    }
    return false;
#else
    (void)shortcut;
    (void)out_normalized;
    return false;
#endif
}

void GlobalHotkeyFilter::UnregisterAll() {
#ifdef _WIN32
    if (bar_registered_) {
        ::UnregisterHotKey(nullptr, kBlazeBarHotkeyId);
        bar_registered_ = false;
    }
    if (privacy_registered_) {
        ::UnregisterHotKey(nullptr, kPrivacyHotkeyId);
        privacy_registered_ = false;
    }
#endif
}

uintptr_t GlobalHotkeyFilter::CaptureExternalForegroundWindow() {
#ifdef _WIN32
    HWND fg = ::GetForegroundWindow();
    if (!fg) return 0;
    DWORD pid = 0;
    ::GetWindowThreadProcessId(fg, &pid);
    if (pid == 0 || pid == ::GetCurrentProcessId()) {
        return 0; // Foreground window is already Blaze Launcher itself
    }
    return reinterpret_cast<uintptr_t>(fg);
#else
    return 0;
#endif
}

void GlobalHotkeyFilter::RestoreForegroundWindow(uintptr_t hwnd_val) {
#ifdef _WIN32
    if (hwnd_val == 0) return;
    HWND fg = reinterpret_cast<HWND>(hwnd_val);
    if (::IsWindow(fg) && ::IsWindowVisible(fg)) {
        ::SetForegroundWindow(fg);
    }
#else
    (void)hwnd_val;
#endif
}

void GlobalHotkeyFilter::DetachAndPinOverlayWindow(uintptr_t hwnd_val) {
#ifdef _WIN32
    if (hwnd_val == 0) return;
    HWND hw = reinterpret_cast<HWND>(hwnd_val);
    if (!::IsWindow(hw)) return;
    // Strip any owner window so activating Blaze Bar NEVER pulls the main launcher above Minecraft
    ::SetWindowLongPtrW(hw, GWLP_HWNDPARENT, 0);
    LONG_PTR ex = ::GetWindowLongPtrW(hw, GWL_EXSTYLE);
    ex |= (WS_EX_TOPMOST | WS_EX_TOOLWINDOW);
    ex &= ~WS_EX_APPWINDOW;
    ::SetWindowLongPtrW(hw, GWL_EXSTYLE, ex);
    ::SetWindowPos(hw, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
#else
    (void)hwnd_val;
#endif
}

void GlobalHotkeyFilter::ActivateOverlayOnly(uintptr_t hwnd_val) {
#ifdef _WIN32
    if (hwnd_val == 0) return;
    HWND hw = reinterpret_cast<HWND>(hwnd_val);
    if (!::IsWindow(hw)) return;
    DetachAndPinOverlayWindow(hwnd_val);
    ::ShowWindow(hw, SW_SHOW);
    ::SetWindowPos(hw, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
    ::SetForegroundWindow(hw);
#else
    (void)hwnd_val;
#endif
}

bool GlobalHotkeyFilter::nativeEventFilter(const QByteArray& eventType, void* message, qintptr* result) {
#ifdef _WIN32
    if (eventType == "windows_generic_MSG" || eventType == "windows_dispatcher_MSG") {
        MSG* msg = static_cast<MSG*>(message);
        if (msg && msg->message == WM_HOTKEY) {
            const int id = static_cast<int>(msg->wParam);
            if (id == kBlazeBarHotkeyId) {
                if (on_blaze_bar_) on_blaze_bar_();
                if (result) *result = 0;
                return true;
            }
            if (id == kPrivacyHotkeyId) {
                if (on_privacy_) on_privacy_();
                if (result) *result = 0;
                return true;
            }
        }
    }
#else
    (void)eventType;
    (void)message;
    (void)result;
#endif
    return false;
}

} // namespace blaze::ui
