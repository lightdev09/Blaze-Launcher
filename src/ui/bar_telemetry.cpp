#include "ui/bar_telemetry.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <psapi.h>
#include <tlhelp32.h>
#endif

#include <algorithm>

namespace blaze::ui {

namespace {

constexpr size_t kMaxStoredLogEntries = 6000;
constexpr size_t kHistoryCapacity = 60;

QString NormalizeExceptionSignature(const QString& msg) {
    static const QRegularExpression reHex(QStringLiteral("0x[0-9a-fA-F]+"));
    static const QRegularExpression reNum(QStringLiteral("\\b\\d+\\b"));
    QString s = msg.trimmed().left(180);
    s.replace(reHex, QStringLiteral("0x#"));
    s.replace(reNum, QStringLiteral("#"));
    return s;
}

QString ExtractModTag(const QString& thread, const QString& body) {
    // Fabric / Quilt style: "(modname)" right after [Thread/LEVEL]
    static const QRegularExpression reParen(QStringLiteral("^\\(([a-zA-Z0-9_\\-\\. ]{2,32})\\):?\\s*"));
    const auto m1 = reParen.match(body);
    if (m1.hasMatch()) {
        const QString candidate = m1.captured(1).trimmed();
        if (candidate.compare(QStringLiteral("Minecraft"), Qt::CaseInsensitive) != 0) {
            return candidate;
        }
    }

    // Bracketed logger prefix: "[modname]" or "[Mod Name]"
    static const QRegularExpression reBracket(QStringLiteral("^\\[([a-zA-Z0-9_\\-\\. ]{2,28})\\]"));
    const auto m2 = reBracket.match(body);
    if (m2.hasMatch()) {
        const QString candidate = m2.captured(1).trimmed();
        if (candidate.compare(QStringLiteral("CHAT"), Qt::CaseInsensitive) != 0 &&
            candidate.compare(QStringLiteral("System"), Qt::CaseInsensitive) != 0 &&
            candidate.compare(QStringLiteral("STDERR"), Qt::CaseInsensitive) != 0 &&
            candidate.compare(QStringLiteral("STDOUT"), Qt::CaseInsensitive) != 0) {
            return candidate;
        }
    }

    // Java stack trace package hint: "at com.example.modid.Foo.bar(...)"
    static const QRegularExpression rePkg(
        QStringLiteral("\\bat\\s+(?:com|org|net|io|dev|me)\\.([a-zA-Z0-9_]+)\\.([a-zA-Z0-9_]+)"));
    const auto m3 = rePkg.match(body);
    if (m3.hasMatch()) {
        const QString p1 = m3.captured(1).toLower();
        const QString p2 = m3.captured(2).toLower();
        if (p1 != QStringLiteral("mojang") && p1 != QStringLiteral("minecraft") &&
            p1 != QStringLiteral("google") && p1 != QStringLiteral("apache") &&
            p1 != QStringLiteral("lwjgl") && p1 != QStringLiteral("netty")) {
            return (p1 == QStringLiteral("fabricmc") || p1 == QStringLiteral("minecraftforge") ||
                    p1 == QStringLiteral("neoforged")) ? p2 : p1;
        }
    }

    // Named non-vanilla worker threads (e.g. "Sodium ...", "Iris ...", "Create ...")
    if (!thread.isEmpty() &&
        !thread.startsWith(QStringLiteral("Render"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Server"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Worker"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("main"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Netty"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("IO-"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Sound"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Chunk"), Qt::CaseInsensitive) &&
        !thread.startsWith(QStringLiteral("Datafixer"), Qt::CaseInsensitive)) {
        return thread.section(' ', 0, 0).section('-', 0, 0).left(20);
    }

    return {};
}

QString FormatDurationHMS(qint64 totalSec) {
    if (totalSec < 0) return QStringLiteral("--");
    const qint64 h = totalSec / 3600;
    const qint64 m = (totalSec % 3600) / 60;
    const qint64 s = totalSec % 60;
    if (h > 0) {
        return QStringLiteral("%1h %2m %3s").arg(h).arg(m, 2, 10, QLatin1Char('0')).arg(s, 2, 10, QLatin1Char('0'));
    }
    return QStringLiteral("%1m %2s").arg(m).arg(s, 2, 10, QLatin1Char('0'));
}

#ifdef _WIN32
struct McWindowFindCtx {
    DWORD pid = 0;
    HWND hwnd = nullptr;
    QString preferredName;
};

bool IsJavaProcessPid(DWORD pid) {
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!h) return false;
    wchar_t buf[MAX_PATH * 2];
    DWORD len = static_cast<DWORD>(std::size(buf));
    const bool ok = QueryFullProcessImageNameW(h, 0, buf, &len) != 0;
    CloseHandle(h);
    if (!ok) return false;
    const QString exe = QFileInfo(QString::fromWCharArray(buf, static_cast<int>(len))).fileName().toLower();
    return exe == QStringLiteral("javaw.exe") || exe == QStringLiteral("java.exe");
}

BOOL CALLBACK EnumMcWindowsProc(HWND hwnd, LPARAM lParam) {
    auto* ctx = reinterpret_cast<McWindowFindCtx*>(lParam);
    if (!IsWindowVisible(hwnd)) return TRUE;

    wchar_t cls[128] = {};
    wchar_t title[256] = {};
    GetClassNameW(hwnd, cls, 128);
    GetWindowTextW(hwnd, title, 256);

    const QString clsStr = QString::fromWCharArray(cls);
    const QString titleStr = QString::fromWCharArray(title);
    const bool looksLikeMc = clsStr.startsWith(QStringLiteral("GLFW"), Qt::CaseInsensitive) ||
                             titleStr.contains(QStringLiteral("Minecraft"), Qt::CaseInsensitive) ||
                             (!ctx->preferredName.isEmpty() && titleStr.contains(ctx->preferredName, Qt::CaseInsensitive));
    if (!looksLikeMc) return TRUE;

    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid == 0 || !IsJavaProcessPid(pid)) return TRUE;

    ctx->pid = pid;
    ctx->hwnd = hwnd;
    return FALSE; // found
}

int CountThreadsForPid(DWORD pid) {
    int count = 0;
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    THREADENTRY32 te{};
    te.dwSize = sizeof(te);
    if (Thread32First(snap, &te)) {
        do {
            if (te.th32OwnerProcessID == pid) ++count;
        } while (Thread32Next(snap, &te));
    }
    CloseHandle(snap);
    return count;
}

uint64_t FileTimeToUint64(const FILETIME& ft) {
    ULARGE_INTEGER uli;
    uli.LowPart = ft.dwLowDateTime;
    uli.HighPart = ft.dwHighDateTime;
    return static_cast<uint64_t>(uli.QuadPart);
}
#endif

} // namespace

BarTelemetry::BarTelemetry(QObject* parent) : QObject(parent) {
    sessions_.push_back(SessionInfo{QStringLiteral("startup"), QStringLiteral("Startup"), QStringLiteral("--"), 0, 0});

    log_timer_.setInterval(500);
    connect(&log_timer_, &QTimer::timeout, this, &BarTelemetry::PollLogs);

    perf_timer_.setInterval(1000);
    connect(&perf_timer_, &QTimer::timeout, this, &BarTelemetry::PollPerformance);
}

BarTelemetry::~BarTelemetry() {
    log_timer_.stop();
    perf_timer_.stop();
}

void BarTelemetry::setTargetInstance(const QString& gameDir,
                                     const QString& instanceName,
                                     int ramAllocatedMb,
                                     bool isRunning) {
    const bool dirChanged = (gameDir != game_dir_);
    game_dir_ = gameDir;
    instance_name_ = instanceName;
    ram_allocated_mb_ = std::max(512, ramAllocatedMb);
    target_running_ = isRunning;

    if (dirChanged) {
        log_file_path_ = game_dir_.isEmpty() ? QString() : QDir(game_dir_).filePath(QStringLiteral("logs/latest.log"));
        ResetLogState();
        attached_pid_ = 0;
        process_attached_ = false;
        cpu_history_.clear();
        ram_history_.clear();
        ram_peak_mb_ = 0;
        unresponsive_seconds_ = 0;
        window_responding_ = true;
        dismissWatchdog();
        watchdog_dismissed_for_incident_ = false;
        PollLogs();
    }

    if (!game_dir_.isEmpty()) {
        if (!log_timer_.isActive()) log_timer_.start();
    } else {
        log_timer_.stop();
    }

    if (target_running_) {
        if (!perf_timer_.isActive()) perf_timer_.start();
        PollPerformance();
    } else {
        perf_timer_.stop();
        process_attached_ = false;
        attached_pid_ = 0;
        cpu_percent_ = 0.0;
        ram_used_mb_ = 0;
        ram_private_mb_ = 0;
        thread_count_ = 0;
        handle_count_ = 0;
        uptime_text_ = QStringLiteral("--");
        window_responding_ = true;
        unresponsive_seconds_ = 0;
        if (watchdog_alert_active_) {
            watchdog_alert_active_ = false;
            emit watchdogUpdated();
        }
        emit perfUpdated();
    }
}

void BarTelemetry::ResetLogState() {
    entries_.clear();
    sessions_.clear();
    sessions_.push_back(SessionInfo{QStringLiteral("startup"), QStringLiteral("Startup"), QStringLiteral("--"), 0, 0});
    error_count_ = 0;
    warn_count_ = 0;
    chat_count_ = 0;
    mod_count_ = 0;
    log_file_offset_ = 0;
    partial_line_buf_.clear();
    recent_line_times_.clear();
    recent_error_samples_.clear();
    ++log_revision_;
    emit logsUpdated();
}

void BarTelemetry::clearConsoleBuffer() {
    entries_.clear();
    sessions_.clear();
    sessions_.push_back(SessionInfo{QStringLiteral("startup"), QStringLiteral("Live"), QDateTime::currentDateTime().toString(QStringLiteral("HH:mm:ss")), 0, 0});
    error_count_ = 0;
    warn_count_ = 0;
    chat_count_ = 0;
    mod_count_ = 0;
    ++log_revision_;
    emit logsUpdated();
}

void BarTelemetry::StartNewSession(const QString& kind, const QString& label, const QString& timeStr) {
    if (!sessions_.empty() && sessions_.back().kind == kind && sessions_.back().label == label) {
        return;
    }
    // Replace empty initial placeholder if it has 0 lines
    if (sessions_.size() == 1 && sessions_[0].lineCount == 0 && sessions_[0].kind == QStringLiteral("startup")) {
        sessions_[0].kind = kind;
        sessions_[0].label = label;
        sessions_[0].startTime = timeStr;
        return;
    }
    sessions_.push_back(SessionInfo{kind, label, timeStr, 0, 0});
}

void BarTelemetry::IngestLine(const QString& rawLine, qint64 nowMs, bool isLiveTail) {
    QString line = rawLine;
    while (line.endsWith('\r') || line.endsWith('\n')) line.chop(1);
    if (line.isEmpty()) return;

    // Parse standard Minecraft log prefix: [HH:MM:SS] [Thread/LEVEL]: Message
    static const QRegularExpression reStd(
        QStringLiteral("^\\[(\\d{2}:\\d{2}:\\d{2})\\]\\s+\\[([^\\]/]+)/(INFO|WARN|ERROR|FATAL|DEBUG|TRACE)\\]:?\\s*(.*)$"));
    const auto m = reStd.match(line);

    QString timeStr;
    QString thread;
    QString levelStr = QStringLiteral("info");
    QString body = line;

    if (m.hasMatch()) {
        timeStr = m.captured(1);
        thread = m.captured(2).trimmed();
        const QString rawLvl = m.captured(3);
        body = m.captured(4);
        if (rawLvl == QStringLiteral("ERROR") || rawLvl == QStringLiteral("FATAL")) levelStr = QStringLiteral("error");
        else if (rawLvl == QStringLiteral("WARN")) levelStr = QStringLiteral("warn");
        else levelStr = QStringLiteral("info");
    } else {
        // Continuation stack trace line inherits error level if it looks like an exception/trace
        const QString trimmed = line.trimmed();
        if (trimmed.startsWith(QStringLiteral("at ")) ||
            trimmed.startsWith(QStringLiteral("Caused by:")) ||
            trimmed.contains(QStringLiteral("Exception")) ||
            trimmed.contains(QStringLiteral("Error:"))) {
            levelStr = QStringLiteral("error");
        } else if (!entries_.empty()) {
            levelStr = entries_.back().level;
        }
        timeStr = !entries_.empty() ? entries_.back().time : QStringLiteral("--:--:--");
    }

    // Chat detection ([CHAT] prefix in client logs)
    if (body.startsWith(QStringLiteral("[CHAT] "))) {
        levelStr = QStringLiteral("chat");
        body = body.mid(7);
    }

    // Detect World & Server Join/Leave markers to cleanly split sessions!
    static const QRegularExpression reServerConnect(QStringLiteral("Connecting to ([^,\\s]+)(?:,\\s*(\\d+))?"));
    static const QRegularExpression reWorldLevel(QStringLiteral("ServerLevel\\[([^\\]]+)\\]"));
    static const QRegularExpression reAdvancements(QStringLiteral("Loaded \\d+ advancements"));

    if (body.contains(QStringLiteral("Connecting to "))) {
        const auto mc = reServerConnect.match(body);
        if (mc.hasMatch()) {
            StartNewSession(QStringLiteral("server"), QStringLiteral("Server: ") + mc.captured(1), timeStr);
        }
    } else if (body.contains(QStringLiteral("Starting integrated minecraft server"))) {
        StartNewSession(QStringLiteral("world"), QStringLiteral("Singleplayer"), timeStr);
    } else if (body.contains(QStringLiteral("ServerLevel["))) {
        const auto mw = reWorldLevel.match(body);
        if (mw.hasMatch() && !sessions_.empty() && sessions_.back().kind == QStringLiteral("world") &&
            sessions_.back().label == QStringLiteral("Singleplayer")) {
            sessions_.back().label = QStringLiteral("World: ") + mw.captured(1);
        }
    } else if (body.contains(QStringLiteral("Stopping singleplayer server")) ||
               body.contains(QStringLiteral("Stopping server")) ||
               body.contains(QStringLiteral("Disconnecting")) ||
               body.contains(QStringLiteral("Lost connection"))) {
        // Keep the disconnect line inside the departing session; next menu/join starts fresh
    } else if (reAdvancements.match(body).hasMatch() && !sessions_.empty() &&
               sessions_.back().kind == QStringLiteral("startup")) {
        StartNewSession(QStringLiteral("world"), QStringLiteral("World Session"), timeStr);
    }

    const QString modTag = ExtractModTag(thread, body);
    const int curSession = std::max(0, static_cast<int>(sessions_.size()) - 1);

    LogEntry entry;
    entry.sessionIdx = curSession;
    entry.time = timeStr;
    entry.level = levelStr;
    entry.thread = thread;
    entry.modTag = modTag;
    entry.text = body;
    entry.raw = line;

    entries_.push_back(std::move(entry));
    if (entries_.size() > kMaxStoredLogEntries) {
        entries_.erase(entries_.begin(), entries_.begin() + 500);
    }

    sessions_[curSession].lineCount++;
    if (levelStr == QStringLiteral("error")) {
        ++error_count_;
        sessions_[curSession].errorCount++;
    } else if (levelStr == QStringLiteral("warn")) {
        ++warn_count_;
    } else if (levelStr == QStringLiteral("chat")) {
        ++chat_count_;
    }
    if (!modTag.isEmpty()) ++mod_count_;

    if (isLiveTail) {
        recent_line_times_.push_back(nowMs);
        if (levelStr == QStringLiteral("error")) {
            recent_error_samples_.push_back(SpamSample{
                nowMs,
                NormalizeExceptionSignature(body),
                modTag,
                body.left(140)
            });
        }
    }
}

void BarTelemetry::CheckSpamWatchdog(qint64 nowMs) {
    // Prune older than 3s
    while (!recent_line_times_.empty() && (nowMs - recent_line_times_.front()) > 1000) {
        recent_line_times_.pop_front();
    }
    while (!recent_error_samples_.empty() && (nowMs - recent_error_samples_.front().ms) > 3000) {
        recent_error_samples_.pop_front();
    }

    lines_per_sec_ = static_cast<int>(recent_line_times_.size());
    errors_per_sec_ = static_cast<int>(recent_error_samples_.size()) / 3;

    if (!target_running_) return;

    // Count repeated identical exception signatures in the 3-second sliding window
    QHash<QString, int> sigCounts;
    QString worstSig;
    QString worstMod;
    QString worstPreview;
    int worstCount = 0;

    for (const auto& s : recent_error_samples_) {
        const int c = ++sigCounts[s.sig];
        if (c > worstCount) {
            worstCount = c;
            worstSig = s.sig;
            worstMod = s.modTag;
            worstPreview = s.preview;
        }
    }

    const int totalRecentErr = static_cast<int>(recent_error_samples_.size());
    if (worstCount >= 25 || totalRecentErr >= 60) {
        const int rate = std::max(1, std::max(worstCount, totalRecentErr) / 3);
        const QString culprit = worstMod.isEmpty() ? QStringLiteral("Unknown Mod") : worstMod;
        TriggerWatchdog(
            QStringLiteral("spam"),
            QStringLiteral("Exception Spam Detected"),
            QStringLiteral("%1 (%2/sec): %3").arg(culprit).arg(rate).arg(worstPreview),
            culprit,
            rate);
    } else if (watchdog_kind_ == QStringLiteral("spam") && totalRecentErr < 5) {
        // Spam subsided -> re-arm for future incidents
        watchdog_dismissed_for_incident_ = false;
    }
}

void BarTelemetry::TriggerWatchdog(const QString& kind, const QString& title, const QString& detail,
                                   const QString& culprit, int spamRate) {
    if (watchdog_dismissed_for_incident_ && watchdog_kind_ == kind) return;
    const bool changed = (!watchdog_alert_active_ || watchdog_kind_ != kind ||
                          watchdog_detail_ != detail || watchdog_spam_rate_ != spamRate);
    watchdog_alert_active_ = true;
    watchdog_kind_ = kind;
    watchdog_title_ = title;
    watchdog_detail_ = detail;
    watchdog_culprit_ = culprit;
    watchdog_spam_rate_ = spamRate;
    if (changed) emit watchdogUpdated();
}

void BarTelemetry::dismissWatchdog() {
    if (!watchdog_alert_active_) return;
    watchdog_alert_active_ = false;
    watchdog_dismissed_for_incident_ = true;
    emit watchdogUpdated();
}

void BarTelemetry::PollLogs() {
    if (log_file_path_.isEmpty()) return;
    QFile f(log_file_path_);
    if (!f.exists() || !f.open(QIODevice::ReadOnly)) return;

    const qint64 fsize = f.size();
    const bool initialRead = (log_file_offset_ == 0 && entries_.empty());
    if (fsize < log_file_offset_) {
        // Log rotated / new Minecraft launch started!
        ResetLogState();
    }

    // On initial attach to a giant log file, tail the last 512 KiB so UI loads instantly
    if (log_file_offset_ == 0 && fsize > 512 * 1024) {
        log_file_offset_ = fsize - 512 * 1024;
    }

    if (fsize > log_file_offset_) {
        f.seek(log_file_offset_);
        const QByteArray chunk = f.read(std::min<qint64>(fsize - log_file_offset_, 256 * 1024));
        log_file_offset_ += chunk.size();

        partial_line_buf_.append(chunk);
        const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
        int start = 0;
        int nlIdx = partial_line_buf_.indexOf('\n', start);
        bool anyAdded = false;
        while (nlIdx >= 0) {
            const QByteArray lineBytes = partial_line_buf_.mid(start, nlIdx - start);
            IngestLine(QString::fromUtf8(lineBytes), nowMs, !initialRead);
            anyAdded = true;
            start = nlIdx + 1;
            nlIdx = partial_line_buf_.indexOf('\n', start);
        }
        if (start > 0) partial_line_buf_.remove(0, start);

        CheckSpamWatchdog(nowMs);
        if (anyAdded) {
            ++log_revision_;
            emit logsUpdated();
        }
    } else {
        CheckSpamWatchdog(QDateTime::currentMSecsSinceEpoch());
    }
}

void BarTelemetry::PollPerformance() {
#ifdef _WIN32
    // System RAM telemetry
    MEMORYSTATUSEX memSt{};
    memSt.dwLength = sizeof(memSt);
    if (GlobalMemoryStatusEx(&memSt)) {
        sys_ram_total_mb_ = static_cast<int>(memSt.ullTotalPhys / (1024ULL * 1024ULL));
        sys_ram_used_mb_ = static_cast<int>((memSt.ullTotalPhys - memSt.ullAvailPhys) / (1024ULL * 1024ULL));
    }

    // Locate Minecraft Java process & main GLFW window
    McWindowFindCtx findCtx;
    findCtx.preferredName = instance_name_;
    EnumWindows(EnumMcWindowsProc, reinterpret_cast<LPARAM>(&findCtx));

    if (findCtx.pid == 0) {
        process_attached_ = false;
        attached_pid_ = 0;
        cpu_percent_ = 0.0;
        window_responding_ = true;
        unresponsive_seconds_ = 0;
        emit perfUpdated();
        return;
    }

    if (findCtx.pid != attached_pid_) {
        attached_pid_ = findCtx.pid;
        last_proc_kernel_ = 0;
        last_proc_user_ = 0;
        last_cpu_sample_ms_ = 0;
        ram_peak_mb_ = 0;
    }
    process_attached_ = true;

    // 1. Freeze / Hung Window Detection
    bool responding = true;
    if (findCtx.hwnd != nullptr) {
        if (IsHungAppWindow(findCtx.hwnd)) {
            responding = false;
        } else {
            DWORD_PTR res = 0;
            if (SendMessageTimeoutW(findCtx.hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG | SMTO_BLOCK, 300, &res) == 0) {
                responding = false;
            }
        }
    }
    window_responding_ = responding;
    if (!responding) {
        ++unresponsive_seconds_;
        if (unresponsive_seconds_ >= 4) {
            TriggerWatchdog(
                QStringLiteral("freeze"),
                QStringLiteral("Minecraft Not Responding"),
                QStringLiteral("Game window frozen for %1s — analyze logs or kill process").arg(unresponsive_seconds_),
                QStringLiteral("Render Thread"),
                0);
        }
    } else {
        unresponsive_seconds_ = 0;
        if (watchdog_kind_ == QStringLiteral("freeze")) {
            watchdog_dismissed_for_incident_ = false;
            if (watchdog_alert_active_) {
                watchdog_alert_active_ = false;
                emit watchdogUpdated();
            }
        }
    }

    // 2. Process CPU, RAM, Handles, Threads, Uptime
    HANDLE hProc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ, FALSE, attached_pid_);
    if (!hProc) {
        hProc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, attached_pid_);
    }
    if (hProc) {
        PROCESS_MEMORY_COUNTERS_EX pmc{};
        pmc.cb = sizeof(pmc);
        if (K32GetProcessMemoryInfo(hProc, reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&pmc), sizeof(pmc))) {
            ram_used_mb_ = static_cast<int>(pmc.WorkingSetSize / (1024ULL * 1024ULL));
            ram_private_mb_ = static_cast<int>(pmc.PrivateUsage / (1024ULL * 1024ULL));
            ram_peak_mb_ = std::max(ram_peak_mb_, static_cast<int>(pmc.PeakWorkingSetSize / (1024ULL * 1024ULL)));
        }

        FILETIME ftCreate{}, ftExit{}, ftKernel{}, ftUser{};
        if (GetProcessTimes(hProc, &ftCreate, &ftExit, &ftKernel, &ftUser)) {
            const uint64_t kNow = FileTimeToUint64(ftKernel);
            const uint64_t uNow = FileTimeToUint64(ftUser);
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();

            if (last_cpu_sample_ms_ > 0 && nowMs > last_cpu_sample_ms_) {
                SYSTEM_INFO si{};
                GetSystemInfo(&si);
                const double cores = std::max(1.0, static_cast<double>(si.dwNumberOfProcessors));
                const uint64_t procDelta100ns = (kNow - last_proc_kernel_) + (uNow - last_proc_user_);
                const double elapsed100ns = static_cast<double>(nowMs - last_cpu_sample_ms_) * 10000.0;
                const double pct = (static_cast<double>(procDelta100ns) / (elapsed100ns * cores)) * 100.0;
                cpu_percent_ = std::clamp(pct, 0.0, 100.0);
            }
            last_proc_kernel_ = kNow;
            last_proc_user_ = uNow;
            last_cpu_sample_ms_ = nowMs;

            FILETIME ftSysNow{};
            GetSystemTimeAsFileTime(&ftSysNow);
            const uint64_t age100ns = FileTimeToUint64(ftSysNow) - FileTimeToUint64(ftCreate);
            uptime_text_ = FormatDurationHMS(static_cast<qint64>(age100ns / 10000000ULL));
        }

        DWORD handles = 0;
        if (GetProcessHandleCount(hProc, &handles)) {
            handle_count_ = static_cast<int>(handles);
        }
        CloseHandle(hProc);
    }

    thread_count_ = CountThreadsForPid(attached_pid_);

    cpu_history_.push_back(cpu_percent_);
    if (cpu_history_.size() > kHistoryCapacity) cpu_history_.pop_front();
    ram_history_.push_back(ram_used_mb_);
    if (ram_history_.size() > kHistoryCapacity) ram_history_.pop_front();

    emit perfUpdated();
#endif
}

bool BarTelemetry::forceKillGame() {
#ifdef _WIN32
    if (attached_pid_ == 0) {
        McWindowFindCtx findCtx;
        findCtx.preferredName = instance_name_;
        EnumWindows(EnumMcWindowsProc, reinterpret_cast<LPARAM>(&findCtx));
        attached_pid_ = findCtx.pid;
    }
    if (attached_pid_ == 0) return false;
    HANDLE hProc = OpenProcess(PROCESS_TERMINATE, FALSE, attached_pid_);
    if (!hProc) return false;
    const bool ok = TerminateProcess(hProc, 1) != 0;
    CloseHandle(hProc);
    if (ok) {
        attached_pid_ = 0;
        process_attached_ = false;
        watchdog_alert_active_ = false;
        emit watchdogUpdated();
        emit perfUpdated();
    }
    return ok;
#else
    return false;
#endif
}

QString BarTelemetry::MaskPrivateText(const QString& input) const {
    static const QRegularExpression reIp(QStringLiteral("\\b(?:\\d{1,3}\\.){3}\\d{1,3}(?::\\d+)?\\b"));
    static const QRegularExpression reUserPath(QStringLiteral("([A-Za-z]:\\\\Users\\\\)[^\\\\/\\s]+"),
                                               QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression reHost(QStringLiteral("(Connecting to\\s+)([^,\\s]+)"),
                                           QRegularExpression::CaseInsensitiveOption);
    QString out = input;
    out.replace(reIp, QStringLiteral("[IP HIDDEN]"));
    out.replace(reUserPath, QStringLiteral("\\1[USER]"));
    out.replace(reHost, QStringLiteral("\\1[SERVER HIDDEN]"));
    return out;
}

QVariantList BarTelemetry::sessions() const {
    QVariantList out;
    for (size_t i = 0; i < sessions_.size(); ++i) {
        const auto& s = sessions_[i];
        QVariantMap m;
        m[QStringLiteral("index")] = static_cast<int>(i);
        m[QStringLiteral("kind")] = s.kind;
        m[QStringLiteral("label")] = s.label;
        m[QStringLiteral("startTime")] = s.startTime;
        m[QStringLiteral("lineCount")] = s.lineCount;
        m[QStringLiteral("errorCount")] = s.errorCount;
        out.push_back(m);
    }
    return out;
}

QVariantList BarTelemetry::cpuHistory() const {
    QVariantList out;
    out.reserve(static_cast<int>(cpu_history_.size()));
    for (double v : cpu_history_) out.push_back(v);
    return out;
}

QVariantList BarTelemetry::ramHistory() const {
    QVariantList out;
    out.reserve(static_cast<int>(ram_history_.size()));
    for (int v : ram_history_) out.push_back(v);
    return out;
}

QVariantMap BarTelemetry::filterLogs(int sessionIndex,
                                     bool showErrors,
                                     bool showWarns,
                                     bool showChat,
                                     bool showInfo,
                                     bool modOnly,
                                     const QString& query,
                                     bool useRegex,
                                     bool privacyMask,
                                     int maxEntries) const {
    QVariantList rows;
    QString regexError;
    QRegularExpression rx;
    const QString trimmedQ = query.trimmed();
    const bool hasQuery = !trimmedQ.isEmpty();

    if (hasQuery && useRegex) {
        rx = QRegularExpression(trimmedQ, QRegularExpression::CaseInsensitiveOption);
        if (!rx.isValid()) {
            regexError = rx.errorString();
        }
    }

    int totalMatched = 0;
    std::vector<const LogEntry*> matched;
    matched.reserve(std::min<size_t>(entries_.size(), 1024));

    for (const auto& e : entries_) {
        if (sessionIndex >= 0 && e.sessionIdx != sessionIndex) continue;
        if (e.level == QStringLiteral("error") && !showErrors) continue;
        if (e.level == QStringLiteral("warn")  && !showWarns)  continue;
        if (e.level == QStringLiteral("chat")  && !showChat)   continue;
        if (e.level == QStringLiteral("info")  && !showInfo)   continue;
        if (modOnly && e.modTag.isEmpty()) continue;

        if (hasQuery) {
            if (useRegex) {
                if (!rx.isValid()) continue;
                if (!rx.match(e.text).hasMatch() && !rx.match(e.modTag).hasMatch()) continue;
            } else {
                if (!e.text.contains(trimmedQ, Qt::CaseInsensitive) &&
                    !e.modTag.contains(trimmedQ, Qt::CaseInsensitive)) {
                    continue;
                }
            }
        }
        ++totalMatched;
        matched.push_back(&e);
    }

    const int limit = std::clamp(maxEntries, 50, 2000);
    const size_t startIdx = matched.size() > static_cast<size_t>(limit)
                                ? (matched.size() - static_cast<size_t>(limit))
                                : 0;
    for (size_t i = startIdx; i < matched.size(); ++i) {
        const LogEntry* e = matched[i];
        QVariantMap row;
        row[QStringLiteral("time")] = e->time;
        row[QStringLiteral("level")] = e->level;
        row[QStringLiteral("modTag")] = e->modTag;
        row[QStringLiteral("text")] = privacyMask ? MaskPrivateText(e->text) : e->text;
        rows.push_back(row);
    }

    QVariantMap result;
    result[QStringLiteral("entries")] = rows;
    result[QStringLiteral("matchedCount")] = totalMatched;
    result[QStringLiteral("regexError")] = regexError;
    return result;
}

QString BarTelemetry::formatFilteredText(int sessionIndex,
                                         bool showErrors,
                                         bool showWarns,
                                         bool showChat,
                                         bool showInfo,
                                         bool modOnly,
                                         const QString& query,
                                         bool useRegex,
                                         bool privacyMask) const {
    const QVariantMap res = filterLogs(sessionIndex, showErrors, showWarns, showChat, showInfo,
                                       modOnly, query, useRegex, privacyMask, 2000);
    const QVariantList list = res.value(QStringLiteral("entries")).toList();
    QStringList out;
    out.reserve(list.size());
    for (const auto& v : list) {
        const QVariantMap m = v.toMap();
        const QString mod = m.value(QStringLiteral("modTag")).toString();
        out.push_back(QStringLiteral("[%1] [%2]%3 %4")
                          .arg(m.value(QStringLiteral("time")).toString(),
                               m.value(QStringLiteral("level")).toString().toUpper(),
                               mod.isEmpty() ? QString() : (QStringLiteral(" (") + mod + QStringLiteral(")")),
                               m.value(QStringLiteral("text")).toString()));
    }
    return out.join(QLatin1Char('\n'));
}

} // namespace blaze::ui
