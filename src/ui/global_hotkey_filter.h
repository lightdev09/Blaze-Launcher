#pragma once

#include <QAbstractNativeEventFilter>

#include <cstdint>
#include <functional>
#include <string>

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
    static void RestoreForegroundWindow(uintptr_t hwnd);
    static void DetachAndPinOverlayWindow(uintptr_t hwnd);
    static void ActivateOverlayOnly(uintptr_t hwnd);

    bool nativeEventFilter(const QByteArray& eventType, void* message, qintptr* result) override;

private:
    std::function<void()> on_blaze_bar_;
    std::function<void()> on_privacy_;
    bool bar_registered_ = false;
    bool privacy_registered_ = false;
};

} // namespace blaze::ui
