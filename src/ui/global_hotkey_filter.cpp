#include "ui/global_hotkey_filter.h"

#include <QByteArray>

#include <algorithm>
#include <cctype>
#include <sstream>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <tlhelp32.h>
#include <unordered_map>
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
    HideDimScrim();
#ifdef _WIN32
    if (scrim_hwnd_ != 0) {
        HWND hw = reinterpret_cast<HWND>(scrim_hwnd_);
        if (::IsWindow(hw)) {
            ::DestroyWindow(hw);
        }
        scrim_hwnd_ = 0;
    }
#endif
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

uint32_t GlobalHotkeyFilter::GetForegroundWindowInfo(uintptr_t& out_hwnd) {
    out_hwnd = 0;
#ifdef _WIN32
    HWND fg = ::GetForegroundWindow();
    if (!fg) return 0;
    DWORD pid = 0;
    ::GetWindowThreadProcessId(fg, &pid);
    out_hwnd = reinterpret_cast<uintptr_t>(fg);
    return static_cast<uint32_t>(pid);
#else
    return 0;
#endif
}

bool GlobalHotkeyFilter::IsPidMatchingOrChildOf(uint32_t target_pid,
                                                const std::vector<uint32_t>& root_pids,
                                                uint32_t& out_matched_root) {
    out_matched_root = 0;
    if (target_pid == 0 || root_pids.empty()) return false;
    for (uint32_t r : root_pids) {
        if (r != 0 && r == target_pid) {
            out_matched_root = r;
            return true;
        }
    }
#ifdef _WIN32
    // Walk parent process chain (handles wrapper scripts spawning javaw.exe)
    HANDLE snap = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    std::unordered_map<uint32_t, uint32_t> parent_of;
    PROCESSENTRY32W pe{};
    pe.dwSize = sizeof(pe);
    if (::Process32FirstW(snap, &pe)) {
        do {
            parent_of[static_cast<uint32_t>(pe.th32ProcessID)] =
                static_cast<uint32_t>(pe.th32ParentProcessID);
        } while (::Process32NextW(snap, &pe));
    }
    ::CloseHandle(snap);

    uint32_t cur = target_pid;
    for (int hop = 0; hop < 5; ++hop) {
        auto it = parent_of.find(cur);
        if (it == parent_of.end() || it->second == 0 || it->second == cur) break;
        cur = it->second;
        for (uint32_t r : root_pids) {
            if (r != 0 && r == cur) {
                out_matched_root = r;
                return true;
            }
        }
    }
#endif
    return false;
}

bool GlobalHotkeyFilter::GetMonitorRectForWindow(uintptr_t hwnd_val,
                                                 int& out_x,
                                                 int& out_y,
                                                 int& out_w,
                                                 int& out_h) {
#ifdef _WIN32
    HWND hw = reinterpret_cast<HWND>(hwnd_val);
    HMONITOR mon = (hw && ::IsWindow(hw))
                       ? ::MonitorFromWindow(hw, MONITOR_DEFAULTTONEAREST)
                       : ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
    if (!mon) return false;
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (!::GetMonitorInfoW(mon, &mi)) return false;
    out_x = mi.rcMonitor.left;
    out_y = mi.rcMonitor.top;
    out_w = mi.rcMonitor.right - mi.rcMonitor.left;
    out_h = mi.rcMonitor.bottom - mi.rcMonitor.top;
    return out_w > 0 && out_h > 0;
#else
    (void)hwnd_val;
    out_x = 0; out_y = 0; out_w = 1920; out_h = 1080;
    return false;
#endif
}

#ifdef _WIN32
namespace {

constexpr wchar_t kScrimClassName[] = L"BlazeBarDimScrimWindow";

LRESULT CALLBACK BlazeScrimWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == WM_MOUSEACTIVATE) {
        return MA_NOACTIVATE;
    }
    if (msg == WM_LBUTTONDOWN || msg == WM_RBUTTONDOWN) {
        auto* cb = reinterpret_cast<std::function<void()>*>(::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (cb && *cb) {
            (*cb)();
        }
        return 0;
    }
    if (msg == WM_ERASEBKGND) {
        RECT rc{};
        ::GetClientRect(hwnd, &rc);
        ::FillRect(reinterpret_cast<HDC>(wParam), &rc, static_cast<HBRUSH>(::GetStockObject(BLACK_BRUSH)));
        return 1;
    }
    if (msg == WM_PAINT) {
        PAINTSTRUCT ps{};
        HDC hdc = ::BeginPaint(hwnd, &ps);
        ::FillRect(hdc, &ps.rcPaint, static_cast<HBRUSH>(::GetStockObject(BLACK_BRUSH)));
        ::EndPaint(hwnd, &ps);
        return 0;
    }
    return ::DefWindowProcW(hwnd, msg, wParam, lParam);
}

void EnsureScrimClassRegistered() {
    static bool registered = false;
    if (registered) return;
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = BlazeScrimWndProc;
    wc.hInstance = ::GetModuleHandleW(nullptr);
    wc.hCursor = ::LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = static_cast<HBRUSH>(::GetStockObject(BLACK_BRUSH));
    wc.lpszClassName = kScrimClassName;
    ::RegisterClassExW(&wc);
    registered = true;
}

} // namespace
#endif

void GlobalHotkeyFilter::ShowDimScrim(int x, int y, int w, int h, int dim_percent, std::function<void()> on_click, uintptr_t insert_after_hwnd) {
    on_scrim_click_ = std::move(on_click);
    UpdateDimScrim(x, y, w, h, dim_percent, insert_after_hwnd);
}

void GlobalHotkeyFilter::UpdateDimScrim(int x, int y, int w, int h, int dim_percent, uintptr_t insert_after_hwnd) {
#ifdef _WIN32
    const int clamped = std::clamp(dim_percent, 0, 70);
    if (w <= 0 || h <= 0) {
        HideDimScrim();
        return;
    }
    EnsureScrimClassRegistered();
    HWND hw = reinterpret_cast<HWND>(scrim_hwnd_);
    if (!hw || !::IsWindow(hw)) {
        hw = ::CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            kScrimClassName,
            L"",
            WS_POPUP,
            x, y, w, h,
            nullptr, nullptr, ::GetModuleHandleW(nullptr), nullptr);
        if (!hw) return;
        scrim_hwnd_ = reinterpret_cast<uintptr_t>(hw);
    }
    ::SetWindowLongPtrW(hw, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&on_scrim_click_));
    const BYTE alpha = static_cast<BYTE>((clamped * 255) / 100);
    ::SetLayeredWindowAttributes(hw, 0, alpha, LWA_ALPHA);
    HWND z_after = HWND_TOPMOST;
    if (insert_after_hwnd != 0) {
        HWND ref = reinterpret_cast<HWND>(insert_after_hwnd);
        if (::IsWindow(ref)) z_after = ref;
    }
    ::SetWindowPos(hw, z_after, x, y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    ::ShowWindow(hw, SW_SHOWNOACTIVATE);
    ::InvalidateRect(hw, nullptr, TRUE);
#else
    (void)x; (void)y; (void)w; (void)h; (void)dim_percent; (void)insert_after_hwnd;
#endif
}

void GlobalHotkeyFilter::SetDimScrimAlphaByte(uint8_t alpha) {
#ifdef _WIN32
    if (scrim_hwnd_ != 0) {
        HWND hw = reinterpret_cast<HWND>(scrim_hwnd_);
        if (::IsWindow(hw)) {
            ::SetLayeredWindowAttributes(hw, 0, static_cast<BYTE>(alpha), LWA_ALPHA);
        }
    }
#else
    (void)alpha;
#endif
}

void GlobalHotkeyFilter::HideDimScrim() {
#ifdef _WIN32
    if (scrim_hwnd_ != 0) {
        HWND hw = reinterpret_cast<HWND>(scrim_hwnd_);
        if (::IsWindow(hw)) {
            ::ShowWindow(hw, SW_HIDE);
        }
    }
#endif
}

void GlobalHotkeyFilter::MoveWindowFast(uintptr_t hwnd_val, int px_x, int px_y) {
#ifdef _WIN32
    if (hwnd_val == 0) return;
    HWND hw = reinterpret_cast<HWND>(hwnd_val);
    if (!::IsWindow(hw)) return;
    ::SetWindowPos(hw, nullptr, px_x, px_y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
#else
    (void)hwnd_val; (void)px_x; (void)px_y;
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
