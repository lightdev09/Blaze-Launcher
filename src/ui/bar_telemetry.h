#pragma once

#include <QDateTime>
#include <QHash>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <cstdint>
#include <deque>
#include <vector>

namespace blaze::ui {

// Standalone live telemetry, log session splitter, and freeze/spam watchdog for Blaze Bar.
// Exposed to QML as `barTelemetry` without modifying BlazeBackend.
class BarTelemetry final : public QObject {
    Q_OBJECT

    // Console / Log properties
    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY logsUpdated)
    Q_PROPERTY(int totalLineCount READ totalLineCount NOTIFY logsUpdated)
    Q_PROPERTY(int errorCount READ errorCount NOTIFY logsUpdated)
    Q_PROPERTY(int warnCount READ warnCount NOTIFY logsUpdated)
    Q_PROPERTY(int chatCount READ chatCount NOTIFY logsUpdated)
    Q_PROPERTY(int modCount READ modCount NOTIFY logsUpdated)
    Q_PROPERTY(int logRevision READ logRevision NOTIFY logsUpdated)
    Q_PROPERTY(QString logFilePath READ logFilePath NOTIFY logsUpdated)

    // Performance / Process properties
    Q_PROPERTY(bool processAttached READ processAttached NOTIFY perfUpdated)
    Q_PROPERTY(qint64 processPid READ processPid NOTIFY perfUpdated)
    Q_PROPERTY(double cpuPercent READ cpuPercent NOTIFY perfUpdated)
    Q_PROPERTY(int ramUsedMb READ ramUsedMb NOTIFY perfUpdated)
    Q_PROPERTY(int ramPrivateMb READ ramPrivateMb NOTIFY perfUpdated)
    Q_PROPERTY(int ramPeakMb READ ramPeakMb NOTIFY perfUpdated)
    Q_PROPERTY(int ramAllocatedMb READ ramAllocatedMb NOTIFY perfUpdated)
    Q_PROPERTY(int sysRamUsedMb READ sysRamUsedMb NOTIFY perfUpdated)
    Q_PROPERTY(int sysRamTotalMb READ sysRamTotalMb NOTIFY perfUpdated)
    Q_PROPERTY(int threadCount READ threadCount NOTIFY perfUpdated)
    Q_PROPERTY(int handleCount READ handleCount NOTIFY perfUpdated)
    Q_PROPERTY(QString uptimeText READ uptimeText NOTIFY perfUpdated)
    Q_PROPERTY(int linesPerSec READ linesPerSec NOTIFY perfUpdated)
    Q_PROPERTY(int errorsPerSec READ errorsPerSec NOTIFY perfUpdated)
    Q_PROPERTY(QVariantList cpuHistory READ cpuHistory NOTIFY perfUpdated)
    Q_PROPERTY(QVariantList ramHistory READ ramHistory NOTIFY perfUpdated)
    Q_PROPERTY(bool windowResponding READ windowResponding NOTIFY perfUpdated)
    Q_PROPERTY(int unresponsiveSeconds READ unresponsiveSeconds NOTIFY perfUpdated)

    // Watchdog alert pill properties
    Q_PROPERTY(bool watchdogAlertActive READ watchdogAlertActive NOTIFY watchdogUpdated)
    Q_PROPERTY(QString watchdogKind READ watchdogKind NOTIFY watchdogUpdated)       // "" | "freeze" | "spam"
    Q_PROPERTY(QString watchdogTitle READ watchdogTitle NOTIFY watchdogUpdated)
    Q_PROPERTY(QString watchdogDetail READ watchdogDetail NOTIFY watchdogUpdated)
    Q_PROPERTY(QString watchdogCulprit READ watchdogCulprit NOTIFY watchdogUpdated)
    Q_PROPERTY(int watchdogSpamRate READ watchdogSpamRate NOTIFY watchdogUpdated)

public:
    explicit BarTelemetry(QObject* parent = nullptr);
    ~BarTelemetry() override;

    // Bind to the active Blaze Bar instance (called from QML whenever activeBarInstance changes)
    Q_INVOKABLE void setTargetInstance(const QString& gameDir,
                                       const QString& instanceName,
                                       int ramAllocatedMb,
                                       bool isRunning);

    // Filter parsed log entries by session, level chips, mod-only toggle, search/regex, and privacy mode
    Q_INVOKABLE QVariantMap filterLogs(int sessionIndex,
                                       bool showErrors,
                                       bool showWarns,
                                       bool showChat,
                                       bool showInfo,
                                       bool modOnly,
                                       const QString& query,
                                       bool useRegex,
                                       bool privacyMask,
                                       int maxEntries = 800) const;

    // Format filtered entries as plain text for clipboard export
    Q_INVOKABLE QString formatFilteredText(int sessionIndex,
                                           bool showErrors,
                                           bool showWarns,
                                           bool showChat,
                                           bool showInfo,
                                           bool modOnly,
                                           const QString& query,
                                           bool useRegex,
                                           bool privacyMask) const;

    // Clear in-memory log buffer (does not delete latest.log on disk)
    Q_INVOKABLE void clearConsoleBuffer();

    // Dismiss active watchdog alert until a new incident occurs
    Q_INVOKABLE void dismissWatchdog();

    // Hard-kill fallback for frozen/unresponsive Minecraft process
    Q_INVOKABLE bool forceKillGame();

    QVariantList sessions() const;
    int totalLineCount() const { return static_cast<int>(entries_.size()); }
    int errorCount() const { return error_count_; }
    int warnCount() const { return warn_count_; }
    int chatCount() const { return chat_count_; }
    int modCount() const { return mod_count_; }
    int logRevision() const { return log_revision_; }
    QString logFilePath() const { return log_file_path_; }

    bool processAttached() const { return process_attached_; }
    qint64 processPid() const { return static_cast<qint64>(attached_pid_); }
    double cpuPercent() const { return cpu_percent_; }
    int ramUsedMb() const { return ram_used_mb_; }
    int ramPrivateMb() const { return ram_private_mb_; }
    int ramPeakMb() const { return ram_peak_mb_; }
    int ramAllocatedMb() const { return ram_allocated_mb_; }
    int sysRamUsedMb() const { return sys_ram_used_mb_; }
    int sysRamTotalMb() const { return sys_ram_total_mb_; }
    int threadCount() const { return thread_count_; }
    int handleCount() const { return handle_count_; }
    QString uptimeText() const { return uptime_text_; }
    int linesPerSec() const { return lines_per_sec_; }
    int errorsPerSec() const { return errors_per_sec_; }
    QVariantList cpuHistory() const;
    QVariantList ramHistory() const;
    bool windowResponding() const { return window_responding_; }
    int unresponsiveSeconds() const { return unresponsive_seconds_; }

    bool watchdogAlertActive() const { return watchdog_alert_active_; }
    QString watchdogKind() const { return watchdog_kind_; }
    QString watchdogTitle() const { return watchdog_title_; }
    QString watchdogDetail() const { return watchdog_detail_; }
    QString watchdogCulprit() const { return watchdog_culprit_; }
    int watchdogSpamRate() const { return watchdog_spam_rate_; }

signals:
    void logsUpdated();
    void perfUpdated();
    void watchdogUpdated();

private:
    struct LogEntry {
        int sessionIdx = 0;
        QString time;
        QString level;    // "error" | "warn" | "chat" | "info"
        QString thread;
        QString modTag;
        QString text;
        QString raw;
    };

    struct SessionInfo {
        QString kind;     // "startup" | "world" | "server" | "menu"
        QString label;
        QString startTime;
        int lineCount = 0;
        int errorCount = 0;
    };

    struct SpamSample {
        qint64 ms = 0;
        QString sig;
        QString modTag;
        QString preview;
    };

    void PollLogs();
    void PollPerformance();
    void ResetLogState();
    void IngestLine(const QString& rawLine, qint64 nowMs, bool isLiveTail);
    void StartNewSession(const QString& kind, const QString& label, const QString& timeStr);
    QString MaskPrivateText(const QString& input) const;
    void CheckSpamWatchdog(qint64 nowMs);
    void TriggerWatchdog(const QString& kind, const QString& title, const QString& detail,
                         const QString& culprit, int spamRate);

    QString game_dir_;
    QString instance_name_;
    QString log_file_path_;
    bool target_running_ = false;
    qint64 log_file_offset_ = 0;
    QByteArray partial_line_buf_;

    std::vector<LogEntry> entries_;
    std::vector<SessionInfo> sessions_;
    int error_count_ = 0;
    int warn_count_ = 0;
    int chat_count_ = 0;
    int mod_count_ = 0;
    int log_revision_ = 0;

    // Rate & spam tracking
    std::deque<qint64> recent_line_times_;
    std::deque<SpamSample> recent_error_samples_;
    int lines_per_sec_ = 0;
    int errors_per_sec_ = 0;

    // Performance state
    bool process_attached_ = false;
    uint32_t attached_pid_ = 0;
    uint64_t last_proc_kernel_ = 0;
    uint64_t last_proc_user_ = 0;
    qint64 last_cpu_sample_ms_ = 0;
    double cpu_percent_ = 0.0;
    int ram_used_mb_ = 0;
    int ram_private_mb_ = 0;
    int ram_peak_mb_ = 0;
    int ram_allocated_mb_ = 4096;
    int sys_ram_used_mb_ = 0;
    int sys_ram_total_mb_ = 0;
    int thread_count_ = 0;
    int handle_count_ = 0;
    QString uptime_text_ = QStringLiteral("--");
    std::deque<double> cpu_history_;
    std::deque<int> ram_history_;

    // Responsiveness & Watchdog
    bool window_responding_ = true;
    int unresponsive_seconds_ = 0;
    bool watchdog_alert_active_ = false;
    bool watchdog_dismissed_for_incident_ = false;
    QString watchdog_kind_;
    QString watchdog_title_;
    QString watchdog_detail_;
    QString watchdog_culprit_;
    int watchdog_spam_rate_ = 0;

    QTimer log_timer_;
    QTimer perf_timer_;
};

} // namespace blaze::ui
