#pragma once

#include <QAbstractNativeEventFilter>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace blaze::ui {

// Lightweight Win32 global hotkey filter (uses RegisterHotKey + WM_HOTKEY on Qt's main event loop).
// Zero DLL injection, zero background threads, compatible with Sodium/Iris/anti-cheat.
class GlobalHotkeyFilter : public QAbstractNativeEventFilter {
public:
    static constexpr int kBlazeBarHotkeyId = 0xB1A2;
    static constexpr int kPrivacyHotkeyId = 0xB1A3;

    GlobalHotkeyFilter() = default;
    ~GlobalHotkeyFilter() override;

    void SetCallbacks(std::function<void()> on_blaze_bar, std::function<void()> on_privacy);

    // Parses readable shortcut strings like "Alt+B", "Alt+Shift+P", "Ctrl+Shift+B", "F9".
    static bool ParseShortcutString(const std::string& shortcut,
                                    unsigned int& out_modifiers,
                                    unsigned int& out_vk,
                                    std::string& out_normalized);

    bool RegisterBlazeBarHotkey(const std::string& shortcut, std::string& out_normalized);
    bool RegisterPrivacyHotkey(const std::string& shortcut, std::string& out_normalized);
    void UnregisterAll();

    bool IsBlazeBarRegistered() const { return bar_registered_; }
    bool IsPrivacyRegistered() const { return privacy_registered_; }

    // Captures the currently focused external window (e.g. Minecraft) before showing Blaze Bar,
    // and restores focus smoothly when Blaze Bar closes.
    static uintptr_t CaptureExternalForegroundWindow();
    static uint32_t GetForegroundWindowInfo(uintptr_t& out_hwnd);
    static bool IsPidMatchingOrChildOf(uint32_t target_pid, const std::vector<uint32_t>& root_pids, uint32_t& out_matched_root);
    static bool GetMonitorRectForWindow(uintptr_t hwnd, int& out_x, int& out_y, int& out_w, int& out_h);
    static void RestoreForegroundWindow(uintptr_t hwnd);
    static void DetachAndPinOverlayWindow(uintptr_t hwnd);
    static void ActivateOverlayOnly(uintptr_t hwnd);
    static void MoveWindowFast(uintptr_t hwnd, int px_x, int px_y);

    // Flicker-free native Win32 WS_EX_LAYERED dim scrim behind Blaze Bar across Minecraft's monitor.
    void ShowDimScrim(int x, int y, int w, int h, int dim_percent, std::function<void()> on_click, uintptr_t insert_after_hwnd = 0);
    void UpdateDimScrim(int x, int y, int w, int h, int dim_percent, uintptr_t insert_after_hwnd = 0);
    void SetDimScrimAlphaByte(uint8_t alpha);
    void HideDimScrim();

    bool nativeEventFilter(const QByteArray& eventType, void* message, qintptr* result) override;

private:
    std::function<void()> on_blaze_bar_;
    std::function<void()> on_privacy_;
    std::function<void()> on_scrim_click_;
    bool bar_registered_ = false;
    bool privacy_registered_ = false;
    uintptr_t scrim_hwnd_ = 0;
};

} // namespace blaze::ui
