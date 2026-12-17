#include "ui/blaze_backend.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QRegularExpression>
#include <QSet>
#include <QScreen>
#ifdef _WIN32
#include <windows.h>
#endif

namespace blaze::ui {
namespace {
QString ServerKey(QString address) {
    address = address.trimmed().toLower();
    if (address.endsWith(":25565")) address.chop(6);
    if (address == "127.0.0.1" || address.startsWith("127.0.0.1:")) address.replace(0, 9, "localhost");
    return "server/" + address;
}

// Java's session lock prevents other readers from reading its first byte on Windows.
// Probe read-only so opening the drawer never takes ownership of a world's lock.
bool IsOpenWorld(const std::filesystem::path& world) {
#ifdef _WIN32
    HANDLE f = CreateFileW((world / "session.lock").c_str(), GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return GetLastError() == ERROR_SHARING_VIOLATION;
    DWORD bytes = 0;
    char first;
    const bool locked = !ReadFile(f, &first, 1, &bytes, nullptr) && GetLastError() == ERROR_LOCK_VIOLATION;
    CloseHandle(f);
    return locked;
#else
    return false;
#endif
}
} // namespace

void BlazeBackend::TrackScratchpadServer(const std::string& instance, const QString& line) {
    if (line.contains("[CHAT]")) return;
    static const QRegularExpression connecting(
        R"(\[Render thread/INFO\][^:]*: Connecting to ([^,\s]+),\s*(\d+))");
    const auto match = connecting.match(line);
    if (match.hasMatch()) {
        scratchpad_servers_[instance] = match.captured(1) + ":" + match.captured(2);
    } else if (line.contains("Starting integrated minecraft server", Qt::CaseInsensitive) ||
               line.contains("Disconnected from server") || line.contains("Stopping server")) {
        scratchpad_servers_.erase(instance);
    }
}

QVariantList BlazeBackend::scratchpadTargets(bool inGame) const {
    QVariantList targets;
    QSet<QString> seen;
    QString active;
    auto add = [&](const QString& key, const QString& label) {
        if (seen.contains(key)) return;
        seen.insert(key);
        targets.append(QVariantMap{{"key", key}, {"label", label}});
    };
    add("global", "Global");
    const auto current = inGame ? active_bar_instance_id_ : selectedId().toStdString();
    auto worlds = [&](const std::string& id, const std::string& name, const auto& entries) {
        for (const auto& w : entries) {
            const auto folder = QString::fromStdString(w.folder_name);
            const auto key = "world/" + QString::fromStdString(id) + "/" + folder;
            auto label = QString::fromStdString(w.display_name);
            if (label.isEmpty()) label = folder;
            else if (folder != label) label += " (" + folder + ")";
            add(key, "World · " + label + " — " + QString::fromStdString(name));
            if (inGame && id == current && IsOpenWorld(w.world_dir)) active = key;
        }
    };
    // Include newly created worlds even before the launcher's next background scan.
    if (const auto* inst = instances_.FindById(current)) {
        const auto dir = instances_.InstanceGameDir(*inst);
        worlds(inst->id, inst->name, mojang::WorldScanner::ScanInstanceWorlds(*inst, dir));
        for (const auto& server : mojang::WorldScanner::ScanInstanceServers(*inst, dir)) {
            const auto address = QString::fromStdString(server.address);
            add(ServerKey(address), "Server · " + QString::fromStdString(server.name) + " (" + address + ")");
        }
    }
    for (const auto& group : world_groups_) {
        if (group.instance_id != current) worlds(group.instance_id, group.instance_name, group.worlds);
        for (const auto& server : group.servers) {
            const auto address = QString::fromStdString(server.address);
            add(ServerKey(address), "Server · " + QString::fromStdString(server.name) + " (" + address + ")");
        }
    }
    for (const auto& server : servers_.Servers())
        add(ServerKey("localhost:" + QString::number(server.port)), "Server · " + QString::fromStdString(server.name));
    if (inGame && active.isEmpty()) {
        if (auto it = scratchpad_servers_.find(current); it != scratchpad_servers_.end()) {
            active = ServerKey(it->second);
            add(active, "Server · " + it->second);
        }
    }
    for (auto& item : targets) {
        auto map = item.toMap();
        if (map.value("key").toString() == active) {
            map["active"] = true;
            item = map;
        }
    }
    return targets;
}

void BlazeBackend::setPinIconSize(int size) {
    if (size == pinIconSize()) return;
    instances_.Config().SetPinIconSize(size);
    instances_.SaveConfig();
    emit pinDisplayChanged();
}

void BlazeBackend::setPinPosition(double x, double y) {
    if (!qIsFinite(x) || !qIsFinite(y) || (x == pinX() && y == pinY())) return;
    instances_.Config().SetPinPosition(x, y);
    instances_.SaveConfig();
    emit pinPositionChanged();
}

QVariantMap BlazeBackend::materialOverlayTarget() const {
#ifdef _WIN32
    if (running_processes_.empty()) return {};
    // While the drawer owns focus, use the game that opened it. Still
    // validate the saved window against the running game processes below.
    uintptr_t handle = prev_external_hwnd_;
    DWORD pid = 0;
    if (blaze_bar_visible_) {
        if (!handle || bar_closing_) return {};
        GetWindowThreadProcessId(reinterpret_cast<HWND>(handle), &pid);
    } else {
        pid = GlobalHotkeyFilter::GetForegroundWindowInfo(handle);
    }
    if (!pid || pid == GetCurrentProcessId()) return {};
    const auto hwnd = reinterpret_cast<HWND>(handle);
    RECT client{};
    POINT origin{};
    if (!IsWindowVisible(hwnd) || IsIconic(hwnd) || !GetClientRect(hwnd, &client) || !ClientToScreen(hwnd, &origin)) return {};
    std::vector<uint32_t> roots;
    for (const auto& [id, proc] : running_processes_)
        if (proc && proc->IsRunning() && proc->Pid()) roots.push_back(proc->Pid());
    uint32_t matched = 0;
    if (!GlobalHotkeyFilter::IsPidMatchingOrChildOf(pid, roots, matched)) return {};

    MONITORINFOEXW monitor{};
    monitor.cbSize = sizeof(monitor);
    if (!GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor)) return {};
    for (auto* screen : QGuiApplication::screens()) {
        if (screen->name() != QString::fromWCharArray(monitor.szDevice)) continue;
        const auto scale = screen->devicePixelRatio();
        const auto base = screen->geometry().topLeft();
        for (const auto& [id, proc] : running_processes_) {
            if (!proc || proc->Pid() != matched || (blaze_bar_visible_ && id != active_bar_instance_id_)) continue;
            return {{"instance", QString::fromStdString(id)},
                    {"x", base.x() + qRound((origin.x - monitor.rcMonitor.left) / scale)},
                    {"y", base.y() + qRound((origin.y - monitor.rcMonitor.top) / scale)},
                    {"width", qRound(client.right / scale)}, {"height", qRound(client.bottom / scale)}};
        }
    }
#endif
    return {};
}

bool BlazeBackend::pasteScratchpad(const QString& text, bool openChat) {
    if (text.isEmpty() || text.size() > 256 || !blaze_bar_visible_ || bar_closing_ ||
        !prev_external_hwnd_ || active_bar_instance_id_.empty()) return false;
    const auto proc = running_processes_.find(active_bar_instance_id_);
    if (proc == running_processes_.end() || !proc->second->IsRunning()) return false;
    copyToClipboard(text);
    scratchpad_paste_ = text;
    scratchpad_pid_ = proc->second->Pid();
    scratchpad_open_chat_ = openChat;
    hideBlazeBar();
    return true;
}

void BlazeBackend::DeliverScratchpadPaste(uintptr_t hwnd) {
#ifdef _WIN32
    if (scratchpad_paste_.isEmpty()) return;
    const auto text = scratchpad_paste_;
    scratchpad_paste_.clear();
    auto canPaste = [this, hwnd, pid = scratchpad_pid_, text]() {
        uintptr_t current = 0;
        uint32_t matched = 0;
        const auto foreground = GlobalHotkeyFilter::GetForegroundWindowInfo(current);
        return !blaze_bar_visible_ && current == hwnd &&
               GlobalHotkeyFilter::IsPidMatchingOrChildOf(foreground, {pid}, matched) &&
               QGuiApplication::clipboard()->text() == text;
    };
    // Only paste after the slide has finished and the same game has focus.
    // Recheck after opening chat. Never submit a message or command.
    QTimer::singleShot(75, this, [this, canPaste, open = scratchpad_open_chat_]() {
        if (!canPaste()) return;
        if (open) {
            INPUT chat[2]{};
            chat[0].type = chat[1].type = INPUT_KEYBOARD;
            chat[0].ki.wVk = chat[1].ki.wVk = 'T';
            chat[1].ki.dwFlags = KEYEVENTF_KEYUP;
            if (SendInput(2, chat, sizeof(INPUT)) != 2) return;
        }
        QTimer::singleShot(open ? 180 : 0, this, [canPaste]() {
            if (!canPaste()) return;
            INPUT keys[4]{};
            for (int i = 0; i < 4; ++i) {
                keys[i].type = INPUT_KEYBOARD;
                keys[i].ki.wVk = (i == 0 || i == 3) ? VK_CONTROL : 'V';
                keys[i].ki.dwFlags = i >= 2 ? KEYEVENTF_KEYUP : 0;
            }
            SendInput(4, keys, sizeof(INPUT));
        });
    });
#endif
}
} // namespace blaze::ui
