#include "ui/blaze_backend.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "core/shortcut.h"
#include "debug/crash_analyzer.h"
#include "instances/snapshot_manager.h"
#include "mojang/downloader.h"
#include "mojang/loader_installer.h"
#include "servers/playit_manager.h"
#include "ui/hero_scene_3d.h"

#include <QBuffer>
#include <QClipboard>
#include <QColor>
#include <QEasingCurve>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QImageReader>
#include <QMetaObject>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QScreen>
#include <QStyleHints>
#include <QUrl>
#include <QVariantMap>
#include <QWindow>

#include <miniz.h>
#include <nlohmann/json.hpp>

#ifdef _WIN32
#include <windows.h>
#include <objbase.h>
#include <shellapi.h>
#include <wincodec.h>
#endif

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <unordered_set>
#include <memory>
#include <mutex>
#include <sstream>
#include <unordered_map>

namespace blaze::ui {

BlazeBackend::BlazeBackend(PlayerHeadProvider* head_provider, QObject* parent)
    : QObject(parent), head_provider_(head_provider) {
    cape_debounce_timer_.setSingleShot(true);
    connect(&cape_debounce_timer_, &QTimer::timeout, this, [this]() {
        FlushPendingCapeEquip();
    });

    log_flush_timer_.setSingleShot(true);

    // Smooth 60-120fps slide-in / slide-out animation for Blaze Bar + synced native dim scrim fade
    connect(&bar_slide_anim_, &QVariantAnimation::valueChanged, this, [this](const QVariant& v) {
        const double t = std::clamp(v.toDouble(), 0.0, 1.0);
        bar_slide_progress_ = t;
        if (overlay_window_) {
            const int px_x = static_cast<int>(
                std::lround(bar_px_hidden_x_ + (bar_px_target_x_ - bar_px_hidden_x_) * t));
            GlobalHotkeyFilter::MoveWindowFast(static_cast<uintptr_t>(overlay_window_->winId()), px_x, bar_px_y_);
        }
        if (hotkey_filter_) {
            const int dim_pct = std::clamp(instances_.Config().blaze_bar_dim_percent, 0, 70);
            if (dim_pct > 0) {
                const uint8_t alpha = static_cast<uint8_t>(std::lround(t * dim_pct * 255.0 / 100.0));
                hotkey_filter_->SetDimScrimAlphaByte(alpha);
            }
        }
    });
    connect(&bar_slide_anim_, &QVariantAnimation::finished, this, [this]() {
        if (!bar_closing_) return;
        bar_closing_ = false;
        bar_slide_progress_ = 0.0;
        if (hotkey_filter_) {
            hotkey_filter_->HideDimScrim();
        }
        if (blaze_bar_visible_) {
            blaze_bar_visible_ = false;
            active_bar_instance_id_.clear();
            emit blazeBarChanged();
        }
        const bool should_restore = bar_pending_restore_focus_;
        bar_pending_restore_focus_ = false;
        const uintptr_t hwnd = prev_external_hwnd_;
        prev_external_hwnd_ = 0;
        if (should_restore && hwnd != 0) {
            QTimer::singleShot(20, this, [hwnd]() {
                GlobalHotkeyFilter::RestoreForegroundWindow(hwnd);
            });
        }
    });
    log_flush_timer_.setInterval(85);
    connect(&log_flush_timer_, &QTimer::timeout, this, [this]() {
        FlushPendingLogs();
    });

    server_stats_timer_.setInterval(1000);
    connect(&server_stats_timer_, &QTimer::timeout, this, [this]() {
        if (!server_running_) {
            server_stats_timer_.stop();
            return;
        }
        proc::ProcessStats st{};
        server_process_.GetStats(st);
        const int64_t now_s = std::chrono::duration_cast<std::chrono::seconds>(
                                  std::chrono::steady_clock::now().time_since_epoch())
                                  .count();
        const int64_t up = (server_started_epoch_sec_ > 0 && now_s >= server_started_epoch_sec_)
                               ? (now_s - server_started_epoch_sec_)
                               : 0;
        const int hrs = static_cast<int>(up / 3600);
        const int mins = static_cast<int>((up % 3600) / 60);
        const int secs = static_cast<int>(up % 60);
        QString up_str = hrs > 0
                             ? QString("%1h %2m %3s").arg(hrs).arg(mins, 2, 10, QLatin1Char('0')).arg(secs, 2, 10, QLatin1Char('0'))
                             : QString("%1m %2s").arg(mins).arg(secs, 2, 10, QLatin1Char('0'));

        const auto* running_srv = servers_.FindById(running_server_id_.toStdString());
        QVariantMap tel;
        tel["ramMb"] = static_cast<int>(st.ram_bytes / (1024ULL * 1024ULL));
        tel["maxRamMb"] = running_srv ? running_srv->ram_mb : 4096;
        tel["cpuPercent"] = std::round(st.cpu_percent * 10.0) / 10.0;
        tel["uptimeText"] = up_str;
        tel["onlineCount"] = server_online_players_.size();
        tel["maxPlayers"] = running_srv ? running_srv->max_players : 20;
        tel["ready"] = server_ready_for_players_;
        server_telemetry_ = tel;
        emit serverTelemetryChanged();
    });
}

BlazeBackend::~BlazeBackend() {
    discord_rpc_.Shutdown();
    cape_debounce_timer_.stop();
    log_flush_timer_.stop();
    server_stats_timer_.stop();
    cancel_download_.store(true);
    cancel_auth_.store(true);
    cancel_server_.store(true);
    cancel_playit_.store(true);
    cancel_port_forward_.store(true);
    cancel_github_auth_.store(true);
    cancel_sync_.store(true);
    for (auto& [id, runner] : running_processes_) {
        if (runner) runner->Stop();
    }
    running_processes_.clear();
    server_process_.Stop();
    playit_process_.Stop();

    if (manifest_thread_.joinable()) manifest_thread_.join();
    if (java_thread_.joinable()) java_thread_.join();
    if (launch_thread_.joinable()) launch_thread_.join();
    if (auth_thread_.joinable()) auth_thread_.join();
    if (mods_thread_.joinable()) mods_thread_.join();
    if (search_thread_.joinable()) search_thread_.join();
    if (snapshot_thread_.joinable()) snapshot_thread_.join();
    if (modpack_versions_thread_.joinable()) modpack_versions_thread_.join();
    if (modpack_update_check_thread_.joinable()) modpack_update_check_thread_.join();
    if (loader_versions_thread_.joinable()) loader_versions_thread_.join();
    if (details_thread_.joinable()) details_thread_.join();
    if (version_changelog_thread_.joinable()) version_changelog_thread_.join();
    if (item_versions_thread_.joinable()) item_versions_thread_.join();
    if (content_sync_thread_.joinable()) content_sync_thread_.join();
    if (icon_backfill_thread_.joinable()) icon_backfill_thread_.join();
    if (skins_thread_.joinable()) skins_thread_.join();
    if (server_thread_.joinable()) server_thread_.join();
    if (server_aux_thread_.joinable()) server_aux_thread_.join();
    if (server_snap_thread_.joinable()) server_snap_thread_.join();
    if (server_hub_thread_.joinable()) server_hub_thread_.join();
    if (server_hub_install_thread_.joinable()) server_hub_install_thread_.join();
    if (server_content_sync_thread_.joinable()) server_content_sync_thread_.join();
    if (auto_sync_servers_thread_.joinable()) auto_sync_servers_thread_.join();
    if (server_platform_versions_thread_.joinable()) server_platform_versions_thread_.join();
    if (playit_thread_.joinable()) playit_thread_.join();
    if (port_forward_thread_.joinable()) port_forward_thread_.join();
    if (voice_tunnel_thread_.joinable()) voice_tunnel_thread_.join();
    {
        std::vector<servers::PortForwardMapping> to_close;
        {
            std::lock_guard<std::mutex> lk(port_mappings_mutex_);
            to_close.swap(active_port_mappings_);
        }
        if (!to_close.empty()) {
            servers::ServerNetworkManager::ClosePortForwarding(to_close);
        }
    }
    if (worlds_thread_.joinable()) worlds_thread_.join();
    if (worlds_scan_thread_.joinable()) worlds_scan_thread_.join();
    if (worlds_ping_thread_.joinable()) worlds_ping_thread_.join();
    if (screenshots_thread_.joinable()) screenshots_thread_.join();
    if (external_import_thread_.joinable()) external_import_thread_.join();
    if (storage_thread_.joinable()) storage_thread_.join();
    if (crash_analysis_thread_.joinable()) crash_analysis_thread_.join();
    if (quick_dep_thread_.joinable()) quick_dep_thread_.join();
    if (github_auth_thread_.joinable()) github_auth_thread_.join();
    if (sync_thread_.joinable()) sync_thread_.join();
    if (sync_analyze_thread_.joinable()) sync_analyze_thread_.join();
    if (sync_update_check_thread_.joinable()) sync_update_check_thread_.join();
    if (sync_preview_thread_.joinable()) sync_preview_thread_.join();
    if (sync_local_check_thread_.joinable()) sync_local_check_thread_.join();
    if (sync_pull_preview_thread_.joinable()) sync_pull_preview_thread_.join();
    if (hotkey_filter_) hotkey_filter_->UnregisterAll();
}

void BlazeBackend::Initialize() {
    paths::EnsureBaseDirs();
    accounts_.Load();
    instances_.Load();
    settings_profiles_.Load();
    servers_.Load();
    github_account_ = instances::GitHubSyncManager::LoadAccount();
    {
        servers::PlayitStoredAccount pacc;
        if (servers::PlayitManager::LoadStoredAccount(pacc)) {
            server_tunnel_linked_ = true;
            server_tunnel_is_guest_ = pacc.is_guest;
        }
    }

    discord_launcher_start_ts_ = std::chrono::duration_cast<std::chrono::seconds>(
                                     std::chrono::system_clock::now().time_since_epoch())
                                     .count();
    discord_rpc_.Start();
    UpdateDiscordPresence();

    AppendLog("[BLAZE] Blaze Launcher v" BLAZE_VERSION_STRING " started (C++20 + Qt 6 Quick + OpenGL 3.3).");
    AppendLog("[BLAZE] Data directory: " + paths::DataDir().string());

    RefreshSkinPreview();
    LoadTrackedContentFast();
    refreshInstanceSchematics();
    UpdateDiscordPresence();
    emit stateChanged();
    emit launchProgressChanged();
    emit contentChanged();
    emit skinsChanged();
    emit serversChanged();
    emit settingsChanged();
    emit settingsProfilesChanged();

    refreshSelectedServerPlayers();
    refreshSelectedServerContent();
    refreshServerSnapshots();
    refreshServerNetworkInfo();

    refreshWorlds();
    SyncInstalledContentAsync();
    BackfillModpackIconsAsync();
    CheckAllModpackUpdatesAsync();
    CheckAllSyncOriginUpdatesAsync();
    if (selectedIsModpack()) {
        fetchSelectedModpackVersions();
    }
    RefreshManifestAsync(true);
    rescanJava();
    ApplyGlobalHotkeys();
    emit blazeBarChanged();
    emit privacyModeChanged();
}

QString BlazeBackend::selectedId() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->id);
    return QString();
}

QString BlazeBackend::selectedName() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->name);
    return QStringLiteral("No Instance");
}

QString BlazeBackend::selectedVersion() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->mc_version);
    return QStringLiteral("-");
}

QString BlazeBackend::selectedLoader() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->loader);
    return QStringLiteral("Vanilla");
}

int BlazeBackend::selectedRamMb() const {
    if (const auto* s = instances_.SelectedInstance()) return s->ram_mb;
    return instances_.Config().default_ram_mb;
}

namespace {

QString DefaultMcIconQmlUrl() {
    return QStringLiteral("qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png");
}

QString FormatPlayTimeLabel(int64_t sec) {
    if (sec <= 0) return QStringLiteral("0m played");
    if (sec < 60) return QStringLiteral("< 1m played");
    if (sec < 3600) return QString("%1m played").arg(sec / 60);
    int64_t hrs = sec / 3600;
    int64_t mins = (sec % 3600) / 60;
    return mins > 0 ? QString("%1h %2m played").arg(hrs).arg(mins) : QString("%1h played").arg(hrs);
}

} // namespace

QString BlazeBackend::selectedPlayTime() const {
    if (const auto* s = instances_.SelectedInstance()) return FormatPlayTimeLabel(s->play_time_seconds);
    return QStringLiteral("0m played");
}

QString BlazeBackend::selectedLastPlayed() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->last_played);
    return QStringLiteral("Never");
}

QString BlazeBackend::selectedGameDir() const {
    if (const auto* s = instances_.SelectedInstance()) {
        return QString::fromStdString(instances_.InstanceGameDir(*s).string());
    }
    return QString::fromStdString(paths::InstancesDir().string());
}

QString BlazeBackend::selectedIconUrl() const {
    if (const auto* s = instances_.SelectedInstance()) {
        std::error_code ec;
        if (!s->icon_path.empty() && std::filesystem::exists(s->icon_path, ec)) {
            return QUrl::fromLocalFile(QString::fromStdString(s->icon_path)).toString();
        }
    }
    return DefaultMcIconQmlUrl();
}

QString BlazeBackend::selectedBannerUrl() const {
    if (const auto* s = instances_.SelectedInstance()) {
        std::error_code ec;
        if (!s->banner_path.empty() && std::filesystem::exists(s->banner_path, ec)) {
            return QUrl::fromLocalFile(QString::fromStdString(s->banner_path)).toString();
        }
    }
    return QString();
}

bool BlazeBackend::selectedIsModpack() const {
    const auto* s = instances_.SelectedInstance();
    return s && !s->modpack_project_id.empty();
}

bool BlazeBackend::selectedModpackUnlocked() const {
    const auto* s = instances_.SelectedInstance();
    return s && s->modpack_unlocked;
}

bool BlazeBackend::selectedModpackLocked() const {
    const auto* s = instances_.SelectedInstance();
    return s && !s->modpack_project_id.empty() && !s->modpack_unlocked;
}

QString BlazeBackend::selectedModpackVersionId() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->modpack_version_id);
    return QString();
}

QString BlazeBackend::selectedModpackVersionName() const {
    if (const auto* s = instances_.SelectedInstance()) return QString::fromStdString(s->modpack_version_name);
    return QString();
}

bool BlazeBackend::selectedHasModpackUpdate() const {
    if (const auto* s = instances_.SelectedInstance()) {
        auto it = modpack_updates_.find(s->id);
        return it != modpack_updates_.end() && it->second.has_update;
    }
    return false;
}

QString BlazeBackend::selectedModpackLatestVersionId() const {
    if (const auto* s = instances_.SelectedInstance()) {
        auto it = modpack_updates_.find(s->id);
        if (it != modpack_updates_.end()) return QString::fromStdString(it->second.latest_version_id);
    }
    return QString();
}

QString BlazeBackend::selectedModpackLatestVersionName() const {
    if (const auto* s = instances_.SelectedInstance()) {
        auto it = modpack_updates_.find(s->id);
        if (it != modpack_updates_.end()) return QString::fromStdString(it->second.latest_version_name);
    }
    return QString();
}

int BlazeBackend::modpackUpdatesCount() const {
    int count = 0;
    for (const auto& inst : instances_.Instances()) {
        auto it = modpack_updates_.find(inst.id);
        if (it != modpack_updates_.end() && it->second.has_update) ++count;
    }
    return count;
}

QVariantMap BlazeBackend::selectedInstanceConfig() const {
    QVariantMap m;
    if (const auto* s = instances_.SelectedInstance()) {
        std::error_code ec;
        const bool has_icon = !s->icon_path.empty() && std::filesystem::exists(s->icon_path, ec);
        const bool has_banner = !s->banner_path.empty() && std::filesystem::exists(s->banner_path, ec);
        m["id"] = QString::fromStdString(s->id);
        m["name"] = QString::fromStdString(s->name);
        m["mcVersion"] = QString::fromStdString(s->mc_version);
        m["loader"] = QString::fromStdString(s->loader);
        m["loaderVersion"] = QString::fromStdString(s->loader_version);
        m["group"] = QString::fromStdString(
            s->group.empty() ? instances::InstanceManager::DefaultGroupForInstance(*s) : s->group);
        m["iconPath"] = QString::fromStdString(s->icon_path);
        m["iconUrl"] = has_icon ? QUrl::fromLocalFile(QString::fromStdString(s->icon_path)).toString() : DefaultMcIconQmlUrl();
        m["hasCustomIcon"] = has_icon;
        m["bannerPath"] = QString::fromStdString(s->banner_path);
        m["bannerUrl"] = has_banner ? QUrl::fromLocalFile(QString::fromStdString(s->banner_path)).toString() : QString();
        m["hasCustomBanner"] = has_banner;
        m["modpackPlatform"] = QString::fromStdString(s->modpack_platform);
        m["modpackProjectId"] = QString::fromStdString(s->modpack_project_id);
        m["modpackVersionId"] = QString::fromStdString(s->modpack_version_id);
        m["modpackVersionName"] = QString::fromStdString(s->modpack_version_name);
        m["isModpack"] = !s->modpack_project_id.empty();
        m["modpackUnlocked"] = s->modpack_unlocked;
        m["modpackLocked"] = !s->modpack_project_id.empty() && !s->modpack_unlocked;
        auto upd_it = modpack_updates_.find(s->id);
        const bool has_mp_upd = (upd_it != modpack_updates_.end() && upd_it->second.has_update);
        m["hasModpackUpdate"] = has_mp_upd;
        m["modpackLatestVersion"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_name) : QString();
        m["modpackLatestVersionId"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_id) : QString();
        m["minRamMb"] = s->min_ram_mb;
        m["ramMb"] = s->ram_mb;
        m["javaPathOverride"] = QString::fromStdString(s->java_path_override);
        m["extraJvmArgs"] = QString::fromStdString(s->extra_jvm_args);
        m["customWindowSize"] = s->custom_window_size;
        m["windowWidth"] = s->window_width;
        m["windowHeight"] = s->window_height;
        m["fullscreen"] = s->fullscreen;
        m["preLaunchCmd"] = QString::fromStdString(s->pre_launch_cmd);
        m["wrapperCmd"] = QString::fromStdString(s->wrapper_cmd);
        m["postExitCmd"] = QString::fromStdString(s->post_exit_cmd);
        m["enableJdwpDebug"] = s->enable_jdwp_debug;
        m["jdwpPort"] = s->jdwp_port;
        m["verboseLogging"] = s->verbose_logging;
        m["playTime"] = FormatPlayTimeLabel(s->play_time_seconds);
        m["snapshotAutoMode"] = QString::fromStdString(s->snapshot_auto_mode.empty() ? "inherit" : s->snapshot_auto_mode);
        m["snapshotMaxAutoOverride"] = s->snapshot_max_auto_override;
        m["snapshotBackupJarsMode"] = QString::fromStdString(s->snapshot_backup_jars_mode.empty() ? "inherit" : s->snapshot_backup_jars_mode);
        m["snapshotIgnoreMode"] = QString::fromStdString(s->snapshot_ignore_mode.empty() ? "inherit" : s->snapshot_ignore_mode);
        m["snapshotIgnorePatterns"] = QString::fromStdString(s->snapshot_ignore_patterns);
        m["syncOriginUrl"] = QString::fromStdString(s->sync_origin_url);
        m["syncOriginBranch"] = QString::fromStdString(s->sync_origin_branch.empty() ? "main" : s->sync_origin_branch);
        m["syncAutoEnabled"] = s->sync_auto_enabled;
        m["syncMode"] = QString::fromStdString(s->sync_mode == "full" ? "full" : "server");
        m["syncIsOwner"] = s->sync_is_owner;
        m["syncCanUpload"] = selectedCanUploadToOrigin();
        auto sit = sync_updates_.find(s->id);
        const bool has_sync_upd = (sit != sync_updates_.end() && sit->second.has_update);
        m["hasSyncUpdate"] = has_sync_upd;
        m["syncUpdateMessage"] = has_sync_upd ? QString::fromStdString(sit->second.message) : QString();
        bool has_local_sync_changes = false;
        if (!s->sync_origin_url.empty()) {
            if (auto lit = local_sync_changes_by_id_.find(s->id); lit != local_sync_changes_by_id_.end()) {
                has_local_sync_changes = lit->second;
            } else {
                has_local_sync_changes = s->sync_last_manifest_hash.empty();
            }
        }
        m["hasLocalSyncChanges"] = has_local_sync_changes;
    }
    return m;
}

namespace {

QImage LoadImageAnyFormat(const std::filesystem::path& file_path) {
    QImage img(QString::fromStdString(file_path.string()));
    if (!img.isNull()) return img;
#ifdef _WIN32
    HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool must_uninit = (co_hr == S_OK || co_hr == S_FALSE);
    IWICImagingFactory* factory = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_IWICImagingFactory, reinterpret_cast<void**>(&factory))) && factory) {
        IWICBitmapDecoder* decoder = nullptr;
        if (SUCCEEDED(factory->CreateDecoderFromFilename(
                file_path.wstring().c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, &decoder)) && decoder) {
            IWICBitmapFrameDecode* frame = nullptr;
            if (SUCCEEDED(decoder->GetFrame(0, &frame)) && frame) {
                IWICFormatConverter* conv = nullptr;
                if (SUCCEEDED(factory->CreateFormatConverter(&conv)) && conv) {
                    if (SUCCEEDED(conv->Initialize(frame, GUID_WICPixelFormat32bppRGBA, WICBitmapDitherTypeNone,
                                                   nullptr, 0.0, WICBitmapPaletteTypeCustom))) {
                        UINT w = 0, h = 0;
                        conv->GetSize(&w, &h);
                        if (w > 0 && h > 0 && w <= 4096 && h <= 4096) {
                            QImage decoded(static_cast<int>(w), static_cast<int>(h), QImage::Format_RGBA8888);
                            if (SUCCEEDED(conv->CopyPixels(nullptr, static_cast<UINT>(decoded.bytesPerLine()),
                                                           static_cast<UINT>(decoded.bytesPerLine() * h), decoded.bits()))) {
                                img = std::move(decoded);
                            }
                        }
                    }
                    conv->Release();
                }
                frame->Release();
            }
            decoder->Release();
        }
        factory->Release();
    }
    if (must_uninit) CoUninitialize();
#endif
    return img;
}

bool WriteMultiSizeIcoFromImage(const QImage& src, const std::filesystem::path& ico_path) {
    if (src.isNull()) return false;
    static constexpr int kSizes[] = {256, 48, 32, 16};
    std::vector<QByteArray> blobs;
    for (int sz : kSizes) {
        QImage scaled = src.scaled(sz, sz, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        QImage square(sz, sz, QImage::Format_RGBA8888);
        square.fill(Qt::transparent);
        int ox = (sz - scaled.width()) / 2;
        int oy = (sz - scaled.height()) / 2;
        for (int y = 0; y < scaled.height(); ++y) {
            for (int x = 0; x < scaled.width(); ++x) {
                square.setPixelColor(ox + x, oy + y, scaled.pixelColor(x, y));
            }
        }
        QByteArray bytes;
        QBuffer buf(&bytes);
        buf.open(QIODevice::WriteOnly);
        square.save(&buf, "PNG");
        if (!bytes.isEmpty()) blobs.push_back(std::move(bytes));
    }
    if (blobs.empty()) return false;

    std::error_code ec;
    std::filesystem::create_directories(ico_path.parent_path(), ec);
    std::ofstream ofs(ico_path, std::ios::binary | std::ios::trunc);
    if (!ofs) return false;

    uint16_t hdr[3] = {0, 1, static_cast<uint16_t>(blobs.size())};
    ofs.write(reinterpret_cast<const char*>(hdr), 6);

    uint32_t offset = static_cast<uint32_t>(6 + blobs.size() * 16);
    for (size_t i = 0; i < blobs.size(); ++i) {
        int sz = kSizes[i];
        uint8_t entry[16]{};
        entry[0] = (sz >= 256) ? 0 : static_cast<uint8_t>(sz);
        entry[1] = (sz >= 256) ? 0 : static_cast<uint8_t>(sz);
        entry[4] = 1;
        entry[6] = 32;
        uint32_t len = static_cast<uint32_t>(blobs[i].size());
        std::memcpy(entry + 8, &len, 4);
        std::memcpy(entry + 12, &offset, 4);
        ofs.write(reinterpret_cast<const char*>(entry), 16);
        offset += len;
    }
    for (const auto& b : blobs) {
        ofs.write(b.constData(), b.size());
    }
    return ofs.good();
}

std::string DownloadAndSaveInstanceIcon(const std::string& icon_url, const std::string& instance_id) {
    if (icon_url.empty() || instance_id.empty()) return {};
    auto icons_dir = paths::DataDir() / "icons";
    std::error_code ec;
    std::filesystem::create_directories(icons_dir, ec);

    auto stamp = std::chrono::duration_cast<std::chrono::milliseconds>(
                     std::chrono::system_clock::now().time_since_epoch())
                     .count();
    auto tmp_dl = icons_dir / (instance_id + "_dl_" + std::to_string(stamp) + ".tmp");
    std::string dl_err;
    if (!http::Client::DownloadFile(icon_url, tmp_dl, dl_err)) {
        std::filesystem::remove(tmp_dl, ec);
        return {};
    }

    QImage img = LoadImageAnyFormat(tmp_dl);
    std::filesystem::remove(tmp_dl, ec);
    if (img.isNull()) return {};

    QImage scaled = (img.width() > 256 || img.height() > 256)
                        ? img.scaled(256, 256, Qt::KeepAspectRatio, Qt::SmoothTransformation)
                        : img;
    auto dst_png = icons_dir / (instance_id + "_icon_" + std::to_string(stamp) + ".png");
    if (!scaled.save(QString::fromStdString(dst_png.string()), "PNG")) {
        return {};
    }
    WriteMultiSizeIcoFromImage(scaled, icons_dir / (instance_id + ".ico"));
    return dst_png.string();
}

std::filesystem::path EnsureInstanceShortcutIco(const instances::Instance& inst) {
    auto icons_dir = paths::DataDir() / "icons";
    std::error_code ec;
    std::filesystem::create_directories(icons_dir, ec);

    if (!inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec)) {
        auto custom_ico = icons_dir / (inst.id + ".ico");
        if (!std::filesystem::exists(custom_ico, ec)) {
            QImage custom_img = LoadImageAnyFormat(inst.icon_path);
            if (!custom_img.isNull()) {
                WriteMultiSizeIcoFromImage(custom_img, custom_ico);
            }
        }
        if (std::filesystem::exists(custom_ico, ec)) return custom_ico;
    }

    auto default_ico = icons_dir / "default_mc_icon.ico";
    if (!std::filesystem::exists(default_ico, ec)) {
        QFile res(QStringLiteral(":/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.ico"));
        if (res.open(QIODevice::ReadOnly)) {
            QByteArray raw = res.readAll();
            std::ofstream ofs(default_ico, std::ios::binary | std::ios::trunc);
            if (ofs) ofs.write(raw.constData(), raw.size());
        }
    }
    return default_ico;
}

bool DecompressGzipBytes(const std::string& raw, std::string& out_text) {
    const auto* p = reinterpret_cast<const uint8_t*>(raw.data());
    const size_t n = raw.size();
    if (n < 18 || p[0] != 0x1F || p[1] != 0x8B || p[2] != 8) return false;
    uint8_t flg = p[3];
    size_t pos = 10;
    if (flg & 0x04) {
        if (pos + 2 > n) return false;
        uint16_t xlen = static_cast<uint16_t>(p[pos] | (p[pos + 1] << 8));
        pos += 2 + xlen;
    }
    if (flg & 0x08) {
        while (pos < n && p[pos] != 0) ++pos;
        ++pos;
    }
    if (flg & 0x10) {
        while (pos < n && p[pos] != 0) ++pos;
        ++pos;
    }
    if (flg & 0x02) pos += 2;
    if (pos + 8 > n) return false;

    size_t out_len = 0;
    void* dec = tinfl_decompress_mem_to_heap(p + pos, n - pos - 8, &out_len, 0);
    if (!dec) return false;
    out_text.assign(static_cast<const char*>(dec), out_len);
    mz_free(dec);
    return true;
}

std::string ToLowerAscii(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

QVariantList BuildContentVariantList(const std::filesystem::path& game_dir,
                                     const std::string& category,
                                     const std::vector<mods::InstalledContentMeta>& tracked,
                                     const mods::ModPlatform::ModpackFileMap& modpack_managed) {
    // O(1) lookup table keyed by lowercase filename for this category
    std::unordered_map<std::string, const mods::InstalledContentMeta*> by_file;
    by_file.reserve(tracked.size());
    for (const auto& tm : tracked) {
        if (tm.category == category) {
            by_file[ToLowerAscii(tm.file_name)] = &tm;
        }
    }

    QVariantList out;
    auto items = instances::InstanceContent::ListItems(game_dir, category);
    out.reserve(static_cast<qsizetype>(items.size()));
    for (const auto& it : items) {
        QVariantMap m;
        m["fileName"] = QString::fromStdString(it.file_name);
        m["displayName"] = QString::fromStdString(it.display_name);
        m["enabled"] = it.enabled;
        m["fromModpack"] = mods::ModPlatform::IsModpackManagedFile(modpack_managed, category, it.display_name);
        QString sz;
        if (it.size_bytes >= 1048576) {
            sz = QString::number(it.size_bytes / 1048576.0, 'f', 2) + " MB";
        } else if (it.size_bytes >= 1024) {
            sz = QString::number(it.size_bytes / 1024.0, 'f', 0) + " KB";
        } else {
            sz = QString::number(it.size_bytes) + " B";
        }
        m["sizeLabel"] = sz;

        bool has_upd = false;
        bool is_pinned = false;
        QString plat_q, pid_q, slug_q, title_q, author_q, icon_url_q, icon_key_q, vid_q, cur_ver_q, lat_ver_q;
        if (auto found = by_file.find(ToLowerAscii(it.display_name)); found != by_file.end()) {
            const auto& tm = *found->second;
            has_upd = tm.has_update;
            is_pinned = tm.pinned;
            plat_q = QString::fromStdString(tm.platform);
            pid_q = QString::fromStdString(tm.project_id);
            slug_q = QString::fromStdString(tm.slug);
            title_q = QString::fromStdString(tm.title);
            author_q = QString::fromStdString(tm.author);
            icon_url_q = QString::fromStdString(tm.icon_url);
            if (!tm.icon_url.empty()) {
                icon_key_q = QString::fromUtf8(
                    QByteArray::fromStdString(tm.icon_url).toBase64(
                        QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
            }
            vid_q = QString::fromStdString(tm.version_id);
            cur_ver_q = QString::fromStdString(tm.version_number);
            lat_ver_q = QString::fromStdString(tm.latest_version_number);
        }
        m["hasUpdate"] = has_upd;
        m["pinned"] = is_pinned;
        m["platform"] = plat_q;
        m["projectId"] = pid_q;
        m["slug"] = slug_q;
        m["projectTitle"] = title_q;
        m["author"] = author_q;
        m["iconUrl"] = icon_url_q;
        m["iconKey"] = icon_key_q;
        m["versionId"] = vid_q;
        m["installedVersion"] = cur_ver_q;
        m["latestVersion"] = lat_ver_q;
        out.append(std::move(m));
    }
    // Keep pinned items at the top of the list while preserving alphabetical order within each group
    std::stable_sort(out.begin(), out.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value("pinned").toBool() && !b.toMap().value("pinned").toBool();
    });
    return out;
}

} // namespace

QVariantList BlazeBackend::instanceMods() const {
    return cached_mods_list_;
}

QVariantList BlazeBackend::instanceResourcePacks() const {
    return cached_rpacks_list_;
}

QVariantList BlazeBackend::instanceShaderPacks() const {
    return cached_shaders_list_;
}

QVariantList BlazeBackend::modSearchResults() const {
    QVariantList enriched;
    enriched.reserve(mod_search_results_.size());
    for (const QVariant& item_v : mod_search_results_) {
        QVariantMap m = item_v.toMap();
        const QString pt = m.value("projectType").toString().toLower();
        QString state = QStringLiteral("none");
        QString inst_ver;
        QString lat_ver;
        QString inst_file;

        if (pt != QStringLiteral("modpack")) {
            const std::string cat = mods::ModPlatform::CategoryForProjectType(pt.toStdString());
            const std::string plat = ToLowerAscii(m.value("platform").toString().toStdString());
            const std::string pid = m.value("projectId").toString().toStdString();
            const std::string slug = ToLowerAscii(m.value("slug").toString().toStdString());

            for (const auto& tm : tracked_content_) {
                if (tm.category != cat) continue;
                bool matched = false;
                if (!tm.project_id.empty() && tm.platform == plat && tm.project_id == pid) {
                    matched = true;
                } else if (!slug.empty() && !tm.slug.empty() && ToLowerAscii(tm.slug) == slug) {
                    matched = true;
                }
                if (matched) {
                    const bool locked_mp_item = selectedModpackLocked() &&
                                                mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat, tm.file_name);
                    state = locked_mp_item
                                ? QStringLiteral("modpack")
                                : (tm.has_update ? QStringLiteral("update") : QStringLiteral("installed"));
                    inst_ver = QString::fromStdString(tm.version_number);
                    lat_ver = QString::fromStdString(tm.latest_version_number);
                    inst_file = QString::fromStdString(tm.file_name);
                    break;
                }
            }
        }

        m["installState"] = state;
        m["installedVersion"] = inst_ver;
        m["latestVersion"] = lat_ver;
        m["installedFileName"] = inst_file;
        enriched.append(m);
    }
    return enriched;
}

namespace {

QString FormatCompactNumber(uint64_t val) {
    if (val >= 1000000) return QString::number(val / 1000000.0, 'f', 1) + QStringLiteral("M");
    if (val >= 1000) return QString::number(val / 1000.0, 'f', 1) + QStringLiteral("K");
    return QString::number(val);
}

QString FormatBytesCompact(uint64_t bytes) {
    if (bytes >= 1048576) return QString::number(bytes / 1048576.0, 'f', 2) + QStringLiteral(" MB");
    if (bytes >= 1024) return QString::number(bytes / 1024.0, 'f', 0) + QStringLiteral(" KB");
    if (bytes > 0) return QString::number(bytes) + QStringLiteral(" B");
    return QStringLiteral("-");
}

QString EncodeModIconKey(const std::string& url, bool full_res = false) {
    if (url.empty()) return QString();
    QString b64 = QString::fromUtf8(
        QByteArray::fromStdString(url).toBase64(
            QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
    return full_res ? (QStringLiteral("full/") + b64) : b64;
}

QString CleanDescriptionForQt(const std::string& raw_body, bool is_html) {
    QString s = QString::fromUtf8(raw_body.data(), static_cast<qsizetype>(raw_body.size()));
    s.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));

    if (is_html) {
        s.remove(QRegularExpression(QStringLiteral("<(script|style|iframe)[^>]*>[\\s\\S]*?</\\1>"),
                                    QRegularExpression::CaseInsensitiveOption));
        s.remove(QRegularExpression(QStringLiteral("<img\\b[^>]*>"),
                                    QRegularExpression::CaseInsensitiveOption));
        return s.trimmed();
    }

    // Markdown path: remove remote inline images/badges (Qt Text doesn't fetch remote <img>;
    // screenshots are displayed natively in full resolution inside the Gallery tab).
    s.replace(QRegularExpression(QStringLiteral("\\[!\\[([^\\]]*)\\]\\([^)]*\\)\\]\\(([^)]+)\\)")),
              QStringLiteral("[\\1](\\2)"));
    s.remove(QRegularExpression(QStringLiteral("!\\[[^\\]]*\\]\\([^)]*\\)")));
    s.replace(QRegularExpression(QStringLiteral("\\[\\s*\\]\\([^)]*\\)")), QString());

    // Convert common HTML tags embedded inside Modrinth Markdown to clean Markdown
    s.replace(QRegularExpression(QStringLiteral("<a\\b[^>]*href=[\"']([^\"']+)[\"'][^>]*>\\s*<img\\b[^>]*alt=[\"']([^\"']+)[\"'][^>]*>\\s*</a>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("[\\2](\\1)"));
    s.remove(QRegularExpression(QStringLiteral("<a\\b[^>]*>\\s*<img\\b[^>]*>\\s*</a>"),
                                QRegularExpression::CaseInsensitiveOption));
    s.remove(QRegularExpression(QStringLiteral("<(img|source|picture|/picture)\\b[^>]*>"),
                                QRegularExpression::CaseInsensitiveOption));

    s.replace(QRegularExpression(QStringLiteral("<h1\\b[^>]*>([\\s\\S]*?)</h1>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n# \\1\n"));
    s.replace(QRegularExpression(QStringLiteral("<h2\\b[^>]*>([\\s\\S]*?)</h2>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n## \\1\n"));
    s.replace(QRegularExpression(QStringLiteral("<h3\\b[^>]*>([\\s\\S]*?)</h3>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n### \\1\n"));
    s.replace(QRegularExpression(QStringLiteral("<h4\\b[^>]*>([\\s\\S]*?)</h4>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n#### \\1\n"));
    s.replace(QRegularExpression(QStringLiteral("<a\\b[^>]*href=[\"']([^\"']+)[\"'][^>]*>([\\s\\S]*?)</a>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("[\\2](\\1)"));
    s.replace(QRegularExpression(QStringLiteral("<(?:strong|b)\\b[^>]*>([\\s\\S]*?)</(?:strong|b)>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("**\\1**"));
    s.replace(QRegularExpression(QStringLiteral("<(?:em|i)\\b[^>]*>([\\s\\S]*?)</(?:em|i)>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("*\\1*"));
    s.replace(QRegularExpression(QStringLiteral("<code\\b[^>]*>([\\s\\S]*?)</code>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("`\\1`"));
    s.replace(QRegularExpression(QStringLiteral("<summary\\b[^>]*>([\\s\\S]*?)</summary>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n**\\1**\n"));
    s.replace(QRegularExpression(QStringLiteral("<br\\s*/?>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n"));
    s.replace(QRegularExpression(QStringLiteral("<hr\\s*/?>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n---\n"));
    s.replace(QRegularExpression(QStringLiteral("<li\\b[^>]*>"), QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n- "));
    s.replace(QRegularExpression(QStringLiteral("</(?:p|div|center|details|ul|ol|blockquote)>"),
                                 QRegularExpression::CaseInsensitiveOption),
              QStringLiteral("\n\n"));
    s.remove(QRegularExpression(QStringLiteral("</?[a-zA-Z][^>]*>")));

    s.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
    s.replace(QStringLiteral("&lt;"), QStringLiteral("<"));
    s.replace(QStringLiteral("&gt;"), QStringLiteral(">"));
    s.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
    s.replace(QStringLiteral("&#39;"), QStringLiteral("'"));
    s.replace(QStringLiteral("&nbsp;"), QStringLiteral(" "));
    s.replace(QRegularExpression(QStringLiteral("\\n{3,}")), QStringLiteral("\n\n"));
    return s.trimmed();
}

QString PrettyCategoryLabel(const std::string& raw) {
    QString s = QString::fromStdString(raw);
    s.replace('-', ' ');
    s.replace('_', ' ');
    QStringList parts = s.split(' ', Qt::SkipEmptyParts);
    for (QString& w : parts) {
        if (!w.isEmpty()) w[0] = w[0].toUpper();
    }
    return parts.join(' ');
}

QString PrettyLoaderLabel(const std::string& raw) {
    const std::string l = ToLowerAscii(raw);
    if (l == "fabric") return QStringLiteral("Fabric");
    if (l == "quilt") return QStringLiteral("Quilt");
    if (l == "forge") return QStringLiteral("Forge");
    if (l == "neoforge") return QStringLiteral("NeoForge");
    if (l == "iris") return QStringLiteral("Iris");
    if (l == "optifine") return QStringLiteral("OptiFine");
    if (l == "minecraft") return QStringLiteral("Minecraft");
    return PrettyCategoryLabel(raw);
}

QVariantMap ConvertProjectDetailsToVariant(const mods::ProjectFullDetails& d) {
    QVariantMap m;
    m["loaded"] = true;
    m["platform"] = QString::fromStdString(d.platform);
    m["projectId"] = QString::fromStdString(d.project_id);
    m["slug"] = QString::fromStdString(d.slug);
    m["projectType"] = QString::fromStdString(d.project_type);
    m["title"] = QString::fromStdString(d.title);
    m["summary"] = QString::fromStdString(d.summary);
    m["body"] = CleanDescriptionForQt(d.body, d.body_is_html);
    m["bodyIsHtml"] = d.body_is_html;
    m["iconUrl"] = QString::fromStdString(d.icon_url);
    m["iconKey"] = EncodeModIconKey(d.icon_url, false);
    m["clientSide"] = QString::fromStdString(d.client_side);
    m["serverSide"] = QString::fromStdString(d.server_side);
    m["licenseId"] = QString::fromStdString(d.license_id);
    m["licenseName"] = QString::fromStdString(d.license_name.empty() ? d.license_id : d.license_name);
    m["licenseUrl"] = QString::fromStdString(d.license_url);
    m["published"] = QString::fromStdString(d.published);
    m["updated"] = QString::fromStdString(d.updated);
    m["projectUrl"] = QString::fromStdString(d.project_url);
    m["downloads"] = static_cast<qulonglong>(d.downloads);
    m["followers"] = static_cast<qulonglong>(d.followers);
    m["downloadsLabel"] = FormatCompactNumber(d.downloads);
    m["followersLabel"] = FormatCompactNumber(d.followers);

    QStringList cats;
    for (const auto& c : d.categories) cats.append(PrettyCategoryLabel(c));
    m["categories"] = cats;

    QStringList gvs;
    for (const auto& g : d.game_versions) gvs.append(QString::fromStdString(g));
    m["gameVersions"] = gvs;

    QStringList ldrs;
    QStringList ldrs_raw;
    for (const auto& l : d.loaders) {
        ldrs.append(PrettyLoaderLabel(l));
        ldrs_raw.append(QString::fromStdString(ToLowerAscii(l)));
    }
    m["loaders"] = ldrs;
    m["loadersRaw"] = ldrs_raw;

    QVariantList links_list;
    for (const auto& lk : d.links) {
        QVariantMap lm;
        lm["label"] = QString::fromStdString(lk.label);
        lm["url"] = QString::fromStdString(lk.url);
        links_list.append(lm);
    }
    m["links"] = links_list;

    QVariantList donate_list;
    for (const auto& dl : d.donation_links) {
        QVariantMap dm;
        dm["label"] = QString::fromStdString(dl.label);
        dm["url"] = QString::fromStdString(dl.url);
        donate_list.append(dm);
    }
    m["donationLinks"] = donate_list;

    QVariantList mem_list;
    for (const auto& mb : d.members) {
        QVariantMap mm;
        mm["username"] = QString::fromStdString(mb.username);
        mm["role"] = QString::fromStdString(mb.role);
        mm["avatarKey"] = EncodeModIconKey(mb.avatar_url, false);
        mem_list.append(mm);
    }
    m["members"] = mem_list;

    QVariantList gal_list;
    for (const auto& gi : d.gallery) {
        QVariantMap gm;
        gm["thumbKey"] = EncodeModIconKey(gi.url, true);
        gm["rawKey"] = EncodeModIconKey(gi.raw_url.empty() ? gi.url : gi.raw_url, true);
        gm["title"] = QString::fromStdString(gi.title);
        gm["description"] = QString::fromStdString(gi.description);
        gm["created"] = QString::fromStdString(gi.created);
        gm["featured"] = gi.featured;
        gal_list.append(gm);
    }
    m["gallery"] = gal_list;

    QVariantList dep_list;
    for (const auto& dp : d.dependencies) {
        QVariantMap dm;
        dm["platform"] = QString::fromStdString(d.platform);
        dm["projectId"] = QString::fromStdString(dp.project_id);
        dm["slug"] = QString::fromStdString(dp.slug);
        dm["title"] = QString::fromStdString(dp.title);
        dm["projectType"] = QString::fromStdString(dp.project_type);
        dm["iconKey"] = EncodeModIconKey(dp.icon_url, false);
        dm["dependencyType"] = QString::fromStdString(dp.dependency_type);
        dep_list.append(dm);
    }
    m["dependencies"] = dep_list;

    QVariantList ver_list;
    QVariantList ch_list;
    for (const auto& vi : d.versions) {
        QVariantMap vm;
        vm["versionId"] = QString::fromStdString(vi.version_id);
        vm["name"] = QString::fromStdString(vi.name.empty() ? vi.version_number : vi.name);
        vm["versionNumber"] = QString::fromStdString(vi.version_number);
        vm["versionType"] = QString::fromStdString(ToLowerAscii(vi.version_type));
        vm["changelog"] = CleanDescriptionForQt(vi.changelog, false);
        vm["datePublished"] = QString::fromStdString(vi.date_published);
        vm["downloads"] = static_cast<qulonglong>(vi.downloads);
        vm["downloadsLabel"] = FormatCompactNumber(vi.downloads);
        vm["fileSizeLabel"] = FormatBytesCompact(vi.file_size);
        vm["fileName"] = QString::fromStdString(vi.file_name);
        vm["featured"] = vi.featured;

        QStringList vgvs;
        for (const auto& g : vi.game_versions) vgvs.append(QString::fromStdString(g));
        vm["gameVersions"] = vgvs;
        if (vgvs.size() <= 3) {
            vm["gameVersionsLabel"] = vgvs.join(QStringLiteral(", "));
        } else {
            vm["gameVersionsLabel"] = vgvs.first() + QStringLiteral(" .. ") + vgvs.last() +
                                      QString(" (+%1)").arg(vgvs.size() - 2);
        }

        QStringList vldrs;
        QStringList vldrs_raw;
        for (const auto& l : vi.loaders) {
            vldrs.append(PrettyLoaderLabel(l));
            vldrs_raw.append(QString::fromStdString(ToLowerAscii(l)));
        }
        vm["loaders"] = vldrs;
        vm["loadersRaw"] = vldrs_raw;
        vm["loadersLabel"] = vldrs.join(QStringLiteral(", "));

        ver_list.append(vm);

        if (!vi.changelog.empty() && ch_list.size() < 40) {
            QVariantMap cm;
            cm["versionId"] = vm["versionId"];
            cm["name"] = vm["name"];
            cm["versionNumber"] = vm["versionNumber"];
            cm["versionType"] = vm["versionType"];
            cm["datePublished"] = vm["datePublished"];
            cm["loadersLabel"] = vm["loadersLabel"];
            cm["gameVersionsLabel"] = vm["gameVersionsLabel"];
            cm["changelog"] = vm["changelog"];
            ch_list.append(cm);
        }
    }
    m["versions"] = ver_list;
    m["changelogs"] = ch_list;
    return m;
}

} // namespace

QVariantMap BlazeBackend::projectDetails() const {
    QVariantMap m = project_details_raw_;
    if (m.isEmpty()) return m;

    const QString pt = m.value("projectType").toString().toLower();
    const std::string plat = ToLowerAscii(m.value("platform").toString().toStdString());
    const std::string pid = m.value("projectId").toString().toStdString();
    const std::string slug = ToLowerAscii(m.value("slug").toString().toStdString());

    QString state = QStringLiteral("none");
    QString inst_vid;
    QString inst_ver;
    QString lat_ver;
    QString inst_file;

    const auto* sel = instances_.SelectedInstance();
    const QString sel_mc = sel ? QString::fromStdString(sel->mc_version) : QString();
    const QString sel_ldr = sel ? QString::fromStdString(ToLowerAscii(sel->loader)) : QStringLiteral("vanilla");

    if (pt == QStringLiteral("modpack")) {
        if (sel && !sel->modpack_project_id.empty() && sel->modpack_project_id == pid) {
            inst_vid = QString::fromStdString(sel->modpack_version_id);
            inst_ver = QString::fromStdString(sel->modpack_version_name);
        }
    } else {
        const std::string cat = mods::ModPlatform::CategoryForProjectType(pt.toStdString());
        for (const auto& tm : tracked_content_) {
            if (tm.category != cat) continue;
            bool matched = false;
            if (!tm.project_id.empty() && tm.platform == plat && tm.project_id == pid) {
                matched = true;
            } else if (!slug.empty() && !tm.slug.empty() && ToLowerAscii(tm.slug) == slug) {
                matched = true;
            }
            if (matched) {
                const bool locked_mp_item = selectedModpackLocked() &&
                                            mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat, tm.file_name);
                state = locked_mp_item
                            ? QStringLiteral("modpack")
                            : (tm.has_update ? QStringLiteral("update") : QStringLiteral("installed"));
                inst_vid = QString::fromStdString(tm.version_id);
                inst_ver = QString::fromStdString(tm.version_number);
                lat_ver = QString::fromStdString(tm.latest_version_number);
                inst_file = QString::fromStdString(tm.file_name);
                break;
            }
        }
    }

    m["installState"] = state;
    m["installedVersionId"] = inst_vid;
    m["installedVersion"] = inst_ver;
    m["latestVersion"] = lat_ver;
    m["installedFileName"] = inst_file;

    // Annotate each version row with live isInstalled + matchesInstance flags
    const QVariantList raw_vers = m.value("versions").toList();
    if (!raw_vers.isEmpty()) {
        QVariantList annotated;
        annotated.reserve(raw_vers.size());
        for (const QVariant& vv : raw_vers) {
            QVariantMap vm = vv.toMap();
            const QString vid = vm.value("versionId").toString();
            const QStringList vgvs = vm.value("gameVersions").toStringList();
            const QStringList vldrs = vm.value("loadersRaw").toStringList();
            const bool ver_match = sel_mc.isEmpty() || vgvs.isEmpty() || vgvs.contains(sel_mc);
            bool ldr_match = true;
            if (pt == QStringLiteral("mod") && sel_ldr != QStringLiteral("vanilla") && !vldrs.isEmpty()) {
                ldr_match = vldrs.contains(sel_ldr);
            }
            vm["isInstalled"] = (!inst_vid.isEmpty() && vid == inst_vid);
            vm["matchesInstance"] = (ver_match && ldr_match);
            annotated.append(vm);
        }
        m["versions"] = annotated;
    }

    return m;
}

QString BlazeBackend::accountName() const {
    if (const auto* a = accounts_.ActiveAccount()) {
        if (devOfflineEnabled() || a->is_microsoft) return QString::fromStdString(a->username);
    }
    return QStringLiteral("Guest");
}

QString BlazeBackend::accountType() const {
    if (const auto* a = accounts_.ActiveAccount()) {
        if (a->is_microsoft) return QStringLiteral("Microsoft Account");
        if (devOfflineEnabled()) return QStringLiteral("Dev Offline Profile");
    }
    return QStringLiteral("Sign in to play");
}

bool BlazeBackend::hasAccount() const {
    const auto* a = accounts_.ActiveAccount();
    return a != nullptr && (devOfflineEnabled() || a->is_microsoft);
}

QString BlazeBackend::activeCapeId() const {
    if (has_pending_cape_) {
        return pending_cape_id_;
    }
    if (const auto* a = accounts_.ActiveAccount()) {
        return QString::fromStdString(a->active_cape_id);
    }
    return QString();
}

bool BlazeBackend::activeSkinSlim() const {
    if (const auto* a = accounts_.ActiveAccount()) {
        return a->skin_slim;
    }
    return false;
}

QVariantList BlazeBackend::skinWardrobe() const {
    QVariantList out;
    auto list = auth::SkinCapeService::LoadWardrobe();
    const auto* acc = accounts_.ActiveAccount();
    const QImage active_img = active_skin_path_.isEmpty() ? QImage() : LoadNormalizedSkinImage(active_skin_path_);

    auto make_portrait_url = [](const QString& png_path, bool slim) {
        QByteArray b64 = png_path.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
        return QString("image://blaze/portrait/file:%1:%2")
            .arg(slim ? QStringLiteral("1") : QStringLiteral("0"), QString::fromUtf8(b64));
    };

    bool active_in_list = false;
    for (const auto& s : list) {
        QString qpath = QString::fromStdString(s.png_path);
        bool is_active = false;
        if (!active_in_list && active_preset_id_.isEmpty() && !active_img.isNull()) {
            is_active = (LoadNormalizedSkinImage(qpath) == active_img);
            if (is_active) active_in_list = true;
        }

        QVariantMap m;
        m["id"] = QString::fromStdString(s.id);
        m["name"] = QString::fromStdString(s.name);
        m["pngPath"] = qpath;
        m["fileUrl"] = QUrl::fromLocalFile(qpath).toString();
        m["portraitUrl"] = make_portrait_url(qpath, s.slim);
        m["slim"] = s.slim;
        m["active"] = is_active;
        out.append(m);
    }

    // Surface an account's existing custom skin at slot 0 only if it is a valid Minecraft skin texture and not yet in wardrobe
    if (!active_in_list && active_preset_id_.isEmpty() && acc && !acc->cached_skin_path.empty()) {
        std::error_code ec;
        if (std::filesystem::exists(acc->cached_skin_path, ec)) {
            QString qpath = QString::fromStdString(acc->cached_skin_path);
            QImage probe(qpath);
            const int pw = probe.width();
            const int ph = probe.height();
            const bool valid_dims = (pw == 64 && (ph == 64 || ph == 32)) || (pw == 128 && (ph == 128 || ph == 64));
            if (valid_dims) {
                QVariantMap m;
                m["id"] = QStringLiteral("__active_profile__");
                m["name"] = QString::fromStdString(acc->username);
                m["pngPath"] = qpath;
                m["fileUrl"] = QUrl::fromLocalFile(qpath).toString();
                m["portraitUrl"] = make_portrait_url(qpath, acc->skin_slim);
                m["slim"] = acc->skin_slim;
                m["active"] = true;
                out.prepend(m);
            }
        }
    }
    return out;
}

QVariantList BlazeBackend::defaultSkins() const {
    struct PresetDef {
        const char* id;
        const char* name;
        bool slim;
    };
    static constexpr PresetDef kPresets[] = {
        {"steve",  "Steve",  false},
        {"alex",   "Alex",   true},
        {"ari",    "Ari",    false},
        {"efe",    "Efe",    true},
        {"kai",    "Kai",    false},
        {"makena", "Makena", true},
        {"noor",   "Noor",   true},
        {"sunny",  "Sunny",  false},
        {"zuri",   "Zuri",   false},
    };
    QVariantList out;
    for (const auto& p : kPresets) {
        QString qid = QString::fromLatin1(p.id);
        QVariantMap m;
        m["id"] = qid;
        m["name"] = QString::fromLatin1(p.name);
        m["slim"] = p.slim;
        m["active"] = (active_preset_id_ == qid);
        m["portraitUrl"] = QString("image://blaze/portrait/preset:%1").arg(qid);
        out.append(m);
    }
    return out;
}

QVariantList BlazeBackend::ownedCapes() const {
    QVariantList out;
    const auto* acc = accounts_.ActiveAccount();
    if (!acc) return out;
    const std::string effective_active_id =
        has_pending_cape_ ? pending_cape_id_.toStdString() : acc->active_cape_id;

    for (const auto& c : acc->capes) {
        QVariantMap m;
        QString cpath = QString::fromStdString(c.cached_path);
        QString portrait_url;
        if (!cpath.isEmpty()) {
            QByteArray b64 = cpath.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
            portrait_url = QStringLiteral("image://blaze/cape/") + QString::fromUtf8(b64);
        }
        m["id"] = QString::fromStdString(c.id);
        m["alias"] = QString::fromStdString(c.alias);
        m["active"] = has_pending_cape_
                          ? (c.id == effective_active_id)
                          : (c.id == acc->active_cape_id || c.state == "ACTIVE");
        m["cachedPath"] = cpath;
        m["fileUrl"] = cpath.isEmpty() ? QString() : QUrl::fromLocalFile(cpath).toString();
        m["portraitUrl"] = portrait_url;
        out.append(m);
    }
    return out;
}

QVariantList BlazeBackend::instances() const {
    QVariantList list;
    const auto* sel = instances_.SelectedInstance();
    std::error_code ec;
    for (const auto& inst : instances_.Instances()) {
        const bool has_icon = !inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec);
        QVariantMap m;
        m["id"] = QString::fromStdString(inst.id);
        m["name"] = QString::fromStdString(inst.name);
        m["mcVersion"] = QString::fromStdString(inst.mc_version);
        m["loader"] = QString::fromStdString(inst.loader);
        m["ramMb"] = inst.ram_mb;
        m["playTime"] = FormatPlayTimeLabel(inst.play_time_seconds);
        m["lastPlayed"] = QString::fromStdString(inst.last_played);
        m["badge"] = QString::fromStdString(inst.badge);
        m["group"] = QString::fromStdString(
            inst.group.empty() ? instances::InstanceManager::DefaultGroupForInstance(inst) : inst.group);
        m["hasCustomIcon"] = has_icon;
        m["iconUrl"] = has_icon ? QUrl::fromLocalFile(QString::fromStdString(inst.icon_path)).toString() : DefaultMcIconQmlUrl();
        m["selected"] = (sel && sel->id == inst.id);
        m["running"] = IsInstanceRunning(inst.id);
        m["isModpack"] = !inst.modpack_project_id.empty();
        m["modpackLocked"] = !inst.modpack_project_id.empty() && !inst.modpack_unlocked;
        auto upd_it = modpack_updates_.find(inst.id);
        const bool has_mp_upd = (upd_it != modpack_updates_.end() && upd_it->second.has_update);
        m["hasModpackUpdate"] = has_mp_upd;
        m["modpackLatestVersion"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_name) : QString();
        m["modpackLatestVersionId"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_id) : QString();
        auto sit = sync_updates_.find(inst.id);
        const bool has_sync_upd = (sit != sync_updates_.end() && sit->second.has_update);
        m["syncOriginUrl"] = QString::fromStdString(inst.sync_origin_url);
        m["syncAutoEnabled"] = inst.sync_auto_enabled;
        m["hasSyncUpdate"] = has_sync_upd;
        m["syncUpdateMessage"] = has_sync_upd ? QString::fromStdString(sit->second.message) : QString();
        list.append(m);
    }
    return list;
}

QStringList BlazeBackend::instanceGroupNames() const {
    QStringList out;
    for (const auto& g : instances_.AllGroups()) {
        out.append(QString::fromStdString(g));
    }
    return out;
}

QVariantList BlazeBackend::groupedInstances() const {
    QVariantList out;
    const auto* sel = instances_.SelectedInstance();
    const auto all_groups = instances_.AllGroups();
    std::error_code ec;

    for (const auto& gname : all_groups) {
        const std::string g_low = ToLowerAscii(gname);
        QVariantList members;
        for (const auto& inst : instances_.Instances()) {
            const std::string ig = inst.group.empty()
                                       ? instances::InstanceManager::DefaultGroupForInstance(inst)
                                       : inst.group;
            if (ToLowerAscii(ig) != g_low) continue;
            const bool has_icon = !inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec);
            QVariantMap m;
            m["id"] = QString::fromStdString(inst.id);
            m["name"] = QString::fromStdString(inst.name);
            m["mcVersion"] = QString::fromStdString(inst.mc_version);
            m["loader"] = QString::fromStdString(inst.loader);
            m["ramMb"] = inst.ram_mb;
            m["playTime"] = FormatPlayTimeLabel(inst.play_time_seconds);
            m["lastPlayed"] = QString::fromStdString(inst.last_played);
            m["badge"] = QString::fromStdString(inst.badge);
            m["group"] = QString::fromStdString(ig);
            m["hasCustomIcon"] = has_icon;
            m["iconUrl"] = has_icon
                               ? QUrl::fromLocalFile(QString::fromStdString(inst.icon_path)).toString()
                               : DefaultMcIconQmlUrl();
            m["selected"] = (sel && sel->id == inst.id);
            m["running"] = IsInstanceRunning(inst.id);
            auto upd_it = modpack_updates_.find(inst.id);
            const bool has_mp_upd = (upd_it != modpack_updates_.end() && upd_it->second.has_update);
            m["hasModpackUpdate"] = has_mp_upd;
            m["modpackLatestVersion"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_name) : QString();
            m["modpackLatestVersionId"] = has_mp_upd ? QString::fromStdString(upd_it->second.latest_version_id) : QString();
            auto sit = sync_updates_.find(inst.id);
            const bool has_sync_upd = (sit != sync_updates_.end() && sit->second.has_update);
            m["syncOriginUrl"] = QString::fromStdString(inst.sync_origin_url);
            m["syncAutoEnabled"] = inst.sync_auto_enabled;
            m["hasSyncUpdate"] = has_sync_upd;
            m["syncUpdateMessage"] = has_sync_upd ? QString::fromStdString(sit->second.message) : QString();
            members.append(m);
        }

        QVariantMap gm;
        gm["name"] = QString::fromStdString(gname);
        gm["builtIn"] = instances::InstanceManager::IsBuiltInGroup(gname);
        gm["count"] = static_cast<int>(members.size());
        gm["instances"] = members;
        out.append(gm);
    }
    return out;
}

QVariantList BlazeBackend::worldGroups() const {
    QVariantList out;
    for (const auto& g : world_groups_) {
        QVariantMap gm;
        gm["instanceId"] = QString::fromStdString(g.instance_id);
        gm["instanceName"] = QString::fromStdString(g.instance_name);
        gm["mcVersion"] = QString::fromStdString(g.mc_version);
        gm["loader"] = QString::fromStdString(g.loader);
        gm["badge"] = QString::fromStdString(g.badge);
        gm["running"] = IsInstanceRunning(g.instance_id);

        QVariantList wlist;
        for (const auto& w : g.worlds) {
            QVariantMap wm;
            wm["instanceId"] = QString::fromStdString(w.instance_id);
            wm["folderName"] = QString::fromStdString(w.folder_name);
            wm["displayName"] = QString::fromStdString(w.display_name);
            wm["gameMode"] = QString::fromStdString(w.game_mode);
            wm["mcVersion"] = QString::fromStdString(w.mc_version);
            wm["playTime"] = QString::fromStdString(w.play_time_label);
            wm["lastPlayed"] = QString::fromStdString(w.last_played_label);
            wm["hasIcon"] = w.has_icon;
            wm["iconUrl"] = QString::fromStdString(w.icon_file_url);
            wlist.append(wm);
        }
        gm["worlds"] = wlist;
        gm["worldCount"] = static_cast<int>(g.worlds.size());

        QVariantList slist;
        for (const auto& s : g.servers) {
            QVariantMap sm;
            sm["instanceId"] = QString::fromStdString(s.instance_id);
            sm["name"] = QString::fromStdString(s.name);
            sm["address"] = QString::fromStdString(s.address);
            sm["hasIcon"] = s.has_icon;
            sm["iconUrl"] = QString::fromStdString(s.icon_data_url);
            sm["motd"] = QString::fromStdString(s.motd);
            sm["motdHtml"] = QString::fromStdString(s.motd_html);
            sm["online"] = s.online;
            sm["playersOnline"] = s.players_online;
            sm["playersMax"] = s.players_max;
            sm["pingMs"] = s.ping_ms;
            sm["playTime"] = QString::fromStdString(s.play_time_label);
            sm["lastPlayed"] = QString::fromStdString(s.last_played_label);
            slist.append(sm);
        }
        gm["servers"] = slist;
        gm["serverCount"] = static_cast<int>(g.servers.size());
        out.append(gm);
    }
    return out;
}

int BlazeBackend::totalWorldCount() const {
    int total = 0;
    for (const auto& g : world_groups_) {
        total += static_cast<int>(g.worlds.size());
    }
    return total;
}

QVariantList BlazeBackend::accounts() const {
    QVariantList list;
    const auto* active = accounts_.ActiveAccount();
    const bool allow_offline = devOfflineEnabled();
    for (const auto& acc : accounts_.Accounts()) {
        if (!allow_offline && !acc.is_microsoft) continue;
        QVariantMap m;
        m["id"] = QString::fromStdString(acc.id);
        m["username"] = QString::fromStdString(acc.username);
        m["kind"] = acc.is_microsoft ? QStringLiteral("Microsoft Account") : QStringLiteral("Dev Offline");
        m["uuidShort"] = QString::fromStdString(acc.uuid.size() >= 13 ? (acc.uuid.substr(0, 13) + "...") : acc.uuid);
        m["active"] = (active && active->id == acc.id);
        list.append(m);
    }
    return list;
}

QStringList BlazeBackend::versionOptions() const {
    QStringList out;
    const bool snapshots = instances_.Config().show_snapshots;
    for (const auto& v : manifest_.versions) {
        if (v.type == "release" || (snapshots && v.type == "snapshot")) {
            out.append(QString::fromStdString(v.id));
            if (out.size() >= 120) break;
        }
    }
    if (out.isEmpty()) out.append(QStringLiteral("1.21.4"));
    return out;
}

QVariantList BlazeBackend::javaRuntimes() const {
    QVariantList list;
    for (const auto& rt : java_runtimes_) {
        QVariantMap m;
        m["label"] = QString::fromStdString("Java " + std::to_string(rt.major_version) +
                                            " (" + rt.vendor + " " + rt.version_string + ")");
        m["path"] = QString::fromStdString(rt.executable.string());
        m["major"] = rt.major_version;
        list.append(m);
    }
    return list;
}

QVariantList BlazeBackend::servers() const {
    QVariantList out;
    const auto* sel = servers_.SelectedServer();
    std::error_code ec;
    for (const auto& s : servers_.Servers()) {
        QVariantMap m;
        auto sdir = servers_.ServerDir(s);
        auto icon_path = sdir / "server-icon.png";
        const bool has_icon = std::filesystem::exists(icon_path, ec);
        m["id"] = QString::fromStdString(s.id);
        m["name"] = QString::fromStdString(s.name);
        m["platform"] = QString::fromStdString(s.platform);
        m["mcVersion"] = QString::fromStdString(s.mc_version);
        m["loaderVersion"] = QString::fromStdString(s.loader_version);
        m["sourceInstanceId"] = QString::fromStdString(s.source_instance_id);
        m["ramMb"] = s.ram_mb;
        m["port"] = s.port;
        m["motd"] = QString::fromStdString(s.motd);
        m["maxPlayers"] = s.max_players;
        m["hasCustomIcon"] = has_icon;
        m["iconUrl"] = has_icon
                           ? (QUrl::fromLocalFile(QString::fromStdString(icon_path.string())).toString() +
                              QString("?rev=%1").arg(server_icon_rev_))
                           : DefaultMcIconQmlUrl();
        m["selected"] = (sel && sel->id == s.id);
        m["running"] = (server_running_ && running_server_id_ == QString::fromStdString(s.id));
        out.append(m);
    }
    return out;
}

QVariantMap BlazeBackend::selectedServerConfig() const {
    QVariantMap m;
    std::error_code ec;
    if (const auto* s = servers_.SelectedServer()) {
        auto sdir = servers_.ServerDir(*s);
        auto icon_path = sdir / "server-icon.png";
        const bool has_icon = std::filesystem::exists(icon_path, ec);
        m["id"] = QString::fromStdString(s->id);
        m["name"] = QString::fromStdString(s->name);
        m["platform"] = QString::fromStdString(s->platform);
        m["mcVersion"] = QString::fromStdString(s->mc_version);
        m["loaderVersion"] = QString::fromStdString(s->loader_version);
        m["sourceInstanceId"] = QString::fromStdString(s->source_instance_id);
        QString src_name;
        if (!s->source_instance_id.empty()) {
            if (const auto* inst = instances_.FindById(s->source_instance_id)) {
                src_name = QString::fromStdString(inst->name);
            }
        }
        m["sourceInstanceName"] = src_name;
        m["autoSyncFromInstance"] = s->auto_sync_from_instance;
        m["isModded"] = servers::ServerManager::IsModdedPlatform(s->platform);
        m["isPlugin"] = servers::ServerManager::IsPluginPlatform(s->platform);
        m["hasCustomIcon"] = has_icon;
        m["iconUrl"] = has_icon
                           ? (QUrl::fromLocalFile(QString::fromStdString(icon_path.string())).toString() +
                              QString("?rev=%1").arg(server_icon_rev_))
                           : DefaultMcIconQmlUrl();
        m["ramMb"] = s->ram_mb;
        m["port"] = s->port;
        m["ramAllocationMode"] = QString::fromStdString(s->ram_allocation_mode.empty() ? "progressive" : s->ram_allocation_mode);
        m["jvmPreset"] = QString::fromStdString(s->jvm_preset);
        m["customJvmArgs"] = QString::fromStdString(s->custom_jvm_args);
        m["motd"] = QString::fromStdString(s->motd);
        m["maxPlayers"] = s->max_players;
        m["gamemode"] = QString::fromStdString(s->gamemode);
        m["difficulty"] = QString::fromStdString(s->difficulty);
        m["onlineMode"] = s->online_mode;
        m["eulaAccepted"] = s->eula_accepted;
        m["pvp"] = s->pvp;
        m["whiteList"] = s->white_list;
        m["allowFlight"] = s->allow_flight;
        m["hardcore"] = s->hardcore;
        m["enableCommandBlock"] = s->enable_command_block;
        m["viewDistance"] = s->view_distance;
        m["simulationDistance"] = s->simulation_distance;
        m["spawnProtection"] = s->spawn_protection;
        m["levelSeed"] = QString::fromStdString(s->level_seed);
        m["levelType"] = QString::fromStdString(s->level_type);
        m["enforceSecureProfile"] = s->enforce_secure_profile;
        m["resourcePack"] = QString::fromStdString(s->resource_pack);
        m["snapshotAutoMode"] = QString::fromStdString(s->snapshot_auto_mode.empty() ? "inherit" : s->snapshot_auto_mode);
        m["snapshotMaxAuto"] = s->snapshot_max_auto;
        m["snapshotBackupJarsMode"] = QString::fromStdString(s->snapshot_backup_jars_mode.empty() ? "inherit" : s->snapshot_backup_jars_mode);
        m["snapshotIgnoreMode"] = QString::fromStdString(s->snapshot_ignore_mode.empty() ? "inherit" : s->snapshot_ignore_mode);
        m["snapshotIgnorePatterns"] = QString::fromStdString(s->snapshot_ignore_patterns);
        m["networkMode"] = QString::fromStdString(s->network_mode.empty() ? "localhost" : s->network_mode);
        m["playitAutoStart"] = s->playit_auto_start;
        m["playitTunnelId"] = QString::fromStdString(s->playit_tunnel_id);
        m["playitPublicAddress"] = QString::fromStdString(s->playit_public_address);
        m["playitVoiceAddress"] = QString::fromStdString(s->playit_voice_address);
        m["running"] = (server_running_ && running_server_id_ == QString::fromStdString(s->id));
    }
    return m;
}

QStringList BlazeBackend::logs() const {
    if (!privacyMode()) return logs_;
    QStringList masked;
    masked.reserve(logs_.size());
    for (const QString& line : logs_) {
        masked.append(sanitizePrivacyText(line));
    }
    return masked;
}

QStringList BlazeBackend::serverLogs() const {
    if (const auto* s = servers_.SelectedServer()) {
        auto it = server_logs_by_id_.find(s->id);
        if (it != server_logs_by_id_.end()) {
            if (!privacyMode()) return it->second;
            QStringList masked;
            masked.reserve(it->second.size());
            for (const QString& line : it->second) {
                masked.append(sanitizePrivacyText(line));
            }
            return masked;
        }
    }
    return {};
}

QVariantMap BlazeBackend::serverNetworkInfo() const {
    QVariantMap m;
    const bool priv = privacyMode();
    auto mask_ip = [priv](const QString& ip) -> QString {
        return (priv && !ip.isEmpty()) ? QStringLiteral("[Hidden IP]") : ip;
    };
    m["lanIp"] = mask_ip(server_lan_ip_);
    m["gatewayIp"] = mask_ip(server_gateway_ip_);
    m["tailscaleIp"] = mask_ip(server_tailscale_ip_);
    m["publicIp"] = mask_ip(server_public_ip_);
    m["routerWanIp"] = mask_ip(server_router_wan_ip_);
    m["portForwardState"] = port_forward_state_;
    m["portForwardMethod"] = port_forward_method_;
    m["portForwardStatus"] = port_forward_status_;
    m["portForwardError"] = port_forward_error_;
    m["portForwardServerId"] = port_forward_server_id_;
    m["cgnatDetected"] = server_cgnat_detected_;
    m["voiceDetected"] = server_voice_detected_;
    m["voicePluginName"] = server_voice_plugin_name_;
    m["voiceUdpPort"] = server_voice_udp_port_;
    m["voiceUdpMapped"] = server_voice_udp_mapped_;
    m["voiceTunnelBusy"] = server_voice_tunnel_busy_;
    m["voiceTunnelError"] = server_voice_tunnel_error_;
    if (const auto* s = servers_.SelectedServer()) {
        m["voiceTunnelAddress"] = QString::fromStdString(s->playit_voice_address);
    } else {
        m["voiceTunnelAddress"] = QString();
    }
    return m;
}

QVariantMap BlazeBackend::selectedServerProperties() const {
    QVariantMap out;
    if (const auto* s = servers_.SelectedServer()) {
        auto props = servers::ServerManager::ReadAllProperties(servers_.ServerDir(*s), s);
        for (const auto& [k, v] : props) {
            out[QString::fromStdString(k)] = QString::fromStdString(v);
        }
    }
    return out;
}

bool BlazeBackend::IsInstanceRunning(const std::string& id) const {
    if (id.empty()) return false;
    auto it = running_processes_.find(id);
    return it != running_processes_.end() && it->second != nullptr;
}

bool BlazeBackend::selectedRunning() const {
    return IsInstanceRunning(selectedId().toStdString());
}

QVariantList BlazeBackend::runningInstances() const {
    QVariantList out;
    std::error_code ec;
    for (const auto& inst : instances_.Instances()) {
        if (!IsInstanceRunning(inst.id)) continue;
        const bool has_icon = !inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec);
        QVariantMap m;
        m["id"] = QString::fromStdString(inst.id);
        m["name"] = QString::fromStdString(inst.name);
        m["mcVersion"] = QString::fromStdString(inst.mc_version);
        m["loader"] = QString::fromStdString(inst.loader);
        m["iconUrl"] = has_icon
                           ? QUrl::fromLocalFile(QString::fromStdString(inst.icon_path)).toString()
                           : DefaultMcIconQmlUrl();
        out.append(m);
    }
    return out;
}

void BlazeBackend::UpdateRunningStatusText() {
    if (!is_busy_) {
        if (running_processes_.empty()) {
            status_text_ = QStringLiteral("Ready to play");
            progress_pct_ = 0;
        } else if (running_processes_.size() == 1) {
            const std::string& only_id = running_processes_.begin()->first;
            const auto* inst = instances_.FindById(only_id);
            status_text_ = QString::fromStdString("Playing " + (inst ? inst->name : only_id));
            progress_pct_ = 100;
        } else {
            status_text_ = QString("%1 instances running").arg(running_processes_.size());
            progress_pct_ = 100;
        }
    }
    UpdateDiscordPresence();
}

void BlazeBackend::UpdateDiscordPresence() {
    const auto& cfg = instances_.Config();
    discord_rpc_.SetEnabled(cfg.discord_rpc_enabled);
    if (!cfg.discord_rpc_enabled) {
        return;
    }

    auto now_sec = []() -> int64_t {
        return std::chrono::duration_cast<std::chrono::seconds>(
                   std::chrono::system_clock::now().time_since_epoch())
            .count();
    };

    if (!running_processes_.empty()) {
        if (discord_play_start_ts_ == 0) {
            discord_play_start_ts_ = now_sec();
        }

        // Prefer the currently selected instance if running, else first running instance
        const instances::Instance* active = nullptr;
        if (const auto* sel = instances_.SelectedInstance(); sel && IsInstanceRunning(sel->id)) {
            active = sel;
        } else {
            active = instances_.FindById(running_processes_.begin()->first);
        }

        core::DiscordActivity act;
        const size_t extra = running_processes_.size() > 1 ? (running_processes_.size() - 1) : 0;
        if (active) {
            if (cfg.discord_rpc_show_instance_name) {
                act.details = "Playing " + active->name;
            } else {
                act.details = "Playing Minecraft";
            }
            if (extra > 0) {
                act.details += " (+" + std::to_string(extra) + " more)";
            }
            act.state = active->loader + " " + active->mc_version;
        } else {
            act.details = "Playing Minecraft";
            act.state = "Blaze Launcher";
        }
        act.start_timestamp = discord_play_start_ts_;
        act.large_text = "Blaze Launcher";
        discord_rpc_.SetActivity(act);
        return;
    }

    discord_play_start_ts_ = 0;

    if (is_busy_ && !launching_instance_id_.isEmpty()) {
        const auto* launching = instances_.FindById(launching_instance_id_.toStdString());
        core::DiscordActivity act;
        if (launching) {
            act.details = cfg.discord_rpc_show_instance_name
                              ? ("Launching " + launching->name)
                              : "Launching Minecraft";
            act.state = launching->loader + " " + launching->mc_version;
        } else {
            act.details = "Launching Minecraft";
            act.state = "Blaze Launcher";
        }
        act.large_text = "Blaze Launcher";
        discord_rpc_.SetActivity(act);
        return;
    }

    if (cfg.discord_rpc_show_idle) {
        core::DiscordActivity act;
        act.start_timestamp = discord_launcher_start_ts_;
        act.large_text = "Blaze Launcher";

        const std::string& sec = discord_ui_section_;
        const std::string& det = discord_ui_detail_;
        const std::string& ext = discord_ui_extra_;

        if (sec == "discover" || sec == "instance_browse") {
            if (det == "modpack") {
                act.details = "Browsing Modpacks";
            } else if (det == "datapack") {
                act.details = "Browsing Data Packs";
            } else if (det == "shader") {
                act.details = "Looking for Shaders";
            } else if (det == "resourcepack") {
                act.details = "Looking for Resource Packs";
            } else {
                act.details = "Browsing Mods";
            }

            if (sec == "instance_browse") {
                const auto* sel = instances_.SelectedInstance();
                if (sel && cfg.discord_rpc_show_instance_name) {
                    act.state = "Upgrading " + sel->name;
                } else {
                    act.state = "Upgrading an instance";
                }
            } else {
                act.state = "Discovering on Modrinth & CurseForge";
            }
        } else if (sec == "project") {
            if (det == "modpack") {
                act.details = "Checking Out a Modpack";
            } else if (det == "datapack") {
                act.details = "Checking Out a Data Pack";
            } else if (det == "shader") {
                act.details = "Previewing Shaders";
            } else if (det == "resourcepack") {
                act.details = "Previewing a Resource Pack";
            } else {
                act.details = "Checking Out a Mod";
            }
            act.state = !ext.empty() ? ext : "Reading project details";
        } else if (sec == "skins") {
            act.details = "Dressing Up for the Show";
            act.state = "Trying on skins & capes in 3D";
        } else if (sec == "worlds") {
            const int wc = totalWorldCount();
            act.details = "Revisiting Old Worlds";
            act.state = wc > 0
                            ? (std::to_string(wc) + (wc == 1 ? " singleplayer world" : " singleplayer worlds"))
                            : "Exploring singleplayer saves";
        } else if (sec == "servers") {
            if (server_running_) {
                act.details = "Hosting a Minecraft Server";
                act.state = "Server online & ready for players";
            } else {
                act.details = "Managing Local Servers";
                act.state = "Spinning up multiplayer worlds";
            }
        } else if (sec == "console") {
            act.details = "Watching the Matrix";
            act.state = "Reading live launcher logs";
        } else if (sec == "settings") {
            act.details = "Tweaking Launcher Settings";
            act.state = "Fine-tuning Blaze Launcher";
        } else if (sec == "instance") {
            if (det == "resourcepacks" || det == "rpacks") {
                act.details = "Sorting Resource Packs";
            } else if (det == "shaderpacks" || det == "shaders") {
                act.details = "Picking Shader Presets";
            } else if (det == "datapacks") {
                act.details = "Configuring Data Packs";
            } else if (det == "screenshots") {
                act.details = "Admiring Screenshots";
            } else if (det == "files") {
                act.details = "Exploring Instance Files";
            } else if (det == "logs") {
                act.details = "Inspecting Game Logs";
            } else {
                act.details = "Tuning Mod Loadout";
            }
            if (const auto* sel = instances_.SelectedInstance()) {
                if (cfg.discord_rpc_show_instance_name) {
                    act.state = sel->name + " (" + sel->loader + " " + sel->mc_version + ")";
                } else {
                    act.state = sel->loader + " " + sel->mc_version;
                }
            } else {
                act.state = "Preparing an instance";
            }
        } else {
            const size_t cnt = instances_.Instances().size();
            act.details = "Picking an Adventure";
            act.state = cnt > 0
                            ? (std::to_string(cnt) + (cnt == 1 ? " instance ready to launch" : " instances ready to launch"))
                            : "Ready to craft a new instance";
        }

        discord_rpc_.SetActivity(act);
    } else {
        discord_rpc_.ClearActivity();
    }
}

void BlazeBackend::setDiscordUiContext(const QString& section,
                                       const QString& detail,
                                       const QString& extra) {
    const std::string sec = section.trimmed().toLower().toStdString();
    const std::string det = detail.trimmed().toLower().toStdString();
    const std::string ext = extra.trimmed().toStdString();
    if (sec == discord_ui_section_ && det == discord_ui_detail_ && ext == discord_ui_extra_) {
        return;
    }
    discord_ui_section_ = sec.empty() ? "home" : sec;
    discord_ui_detail_ = det;
    discord_ui_extra_ = ext;
    UpdateDiscordPresence();
}

void BlazeBackend::setDiscordRpcSettings(bool enabled, bool showIdle, bool showInstanceName) {
    auto& cfg = instances_.Config();
    cfg.discord_rpc_enabled = enabled;
    cfg.discord_rpc_show_idle = showIdle;
    cfg.discord_rpc_show_instance_name = showInstanceName;
    instances_.SaveConfig();
    UpdateDiscordPresence();
    settings_notice_ = enabled
                           ? QStringLiteral("Discord Rich Presence updated.")
                           : QStringLiteral("Discord Rich Presence disabled.");
    emit settingsChanged();
}

void BlazeBackend::AppendLog(const std::string& line, const std::string& instance_id) {
    {
        std::lock_guard<std::mutex> lock(pending_logs_mutex_);
        if (pending_logs_.size() >= 1200) {
            pending_logs_.erase(pending_logs_.begin(), pending_logs_.begin() + 400);
        }
        pending_logs_.push_back(PendingLogEntry{line, instance_id});
    }
    if (!log_flush_scheduled_.exchange(true)) {
        QMetaObject::invokeMethod(this, [this]() {
            if (!log_flush_timer_.isActive()) {
                log_flush_timer_.start();
            }
        }, Qt::QueuedConnection);
    }
}

void BlazeBackend::AppendServerLog(const std::string& line, const std::string& server_id) {
    std::string target_sid = server_id;
    if (target_sid.empty()) {
        if (const auto* sel = servers_.SelectedServer()) {
            target_sid = sel->id;
        } else if (!running_server_id_.isEmpty()) {
            target_sid = running_server_id_.toStdString();
        }
    }
    {
        std::lock_guard<std::mutex> slock(server_session_logs_mutex_);
        if (server_session_logs_.size() >= 450) {
            server_session_logs_.erase(server_session_logs_.begin(), server_session_logs_.begin() + 100);
        }
        server_session_logs_.push_back(line);
    }
    {
        std::lock_guard<std::mutex> lock(pending_logs_mutex_);
        if (pending_server_logs_.size() >= 800) {
            pending_server_logs_.erase(pending_server_logs_.begin(), pending_server_logs_.begin() + 250);
        }
        pending_server_logs_.push_back(PendingLogEntry{line, target_sid});
    }
    if (!log_flush_scheduled_.exchange(true)) {
        QMetaObject::invokeMethod(this, [this]() {
            if (!log_flush_timer_.isActive()) {
                log_flush_timer_.start();
            }
        }, Qt::QueuedConnection);
    }
}

void BlazeBackend::FlushPendingLogs() {
    std::vector<PendingLogEntry> batch;
    std::vector<PendingLogEntry> server_batch;
    {
        std::lock_guard<std::mutex> lock(pending_logs_mutex_);
        batch.swap(pending_logs_);
        server_batch.swap(pending_server_logs_);
        log_flush_scheduled_.store(false);
    }

    if (!batch.empty()) {
        const std::string sel_id = selectedId().toStdString();
        const bool viewing_live = (selected_instance_log_file_ == QStringLiteral("Live Session Output"));
        const bool sel_running = selectedRunning();
        bool inst_live_dirty = false;

        for (const auto& entry : batch) {
            QString qline = QString::fromStdString(entry.line);
            logs_.append(qline);
            if (!entry.instance_id.empty()) {
                auto& per_inst = live_instance_logs_[entry.instance_id];
                per_inst.append(qline);
                if (viewing_live && entry.instance_id == sel_id) {
                    instance_log_lines_.append(qline);
                    inst_live_dirty = true;
                }
            } else if (viewing_live && sel_running) {
                instance_log_lines_.append(qline);
                inst_live_dirty = true;
            }
        }

        if (logs_.size() > 500) {
            logs_.remove(0, logs_.size() - 400);
        }
        for (auto& [iid, lines] : live_instance_logs_) {
            if (lines.size() > 600) {
                lines.remove(0, lines.size() - 450);
            }
        }
        if (inst_live_dirty && instance_log_lines_.size() > 600) {
            instance_log_lines_.remove(0, instance_log_lines_.size() - 450);
        }

        emit logsChanged();
        if (inst_live_dirty) {
            emit instanceLogsChanged();
        }
    }

    if (!server_batch.empty()) {
        const std::string sel_srv_id = servers_.SelectedServer() ? servers_.SelectedServer()->id : std::string{};
        const std::string run_srv_id = running_server_id_.toStdString();
        bool selected_dirty = false;
        bool players_dirty = false;
        static const QRegularExpression kJoinRx(QStringLiteral(R"((?:^|[:\s])([A-Za-z0-9_]{2,16})\s+joined the game\b)"));
        static const QRegularExpression kLeaveRx(QStringLiteral(R"((?:^|[:\s])([A-Za-z0-9_]{2,16})\s+left the game\b)"));
        for (const auto& entry : server_batch) {
            const std::string sid = entry.instance_id.empty() ? sel_srv_id : entry.instance_id;
            if (sid.empty()) continue;
            QString ql = QString::fromStdString(entry.line);
            auto& buf = server_logs_by_id_[sid];
            buf.append(ql);
            if (sid == sel_srv_id) selected_dirty = true;
            if (server_running_ && sid == run_srv_id) {
                if (!server_ready_for_players_ && ql.contains(QStringLiteral("Done ("))) {
                    server_ready_for_players_ = true;
                    server_telemetry_["ready"] = true;
                    emit serverTelemetryChanged();
                }
                auto jm = kJoinRx.match(ql);
                if (jm.hasMatch()) {
                    QString player = jm.captured(1);
                    if (!server_online_players_.contains(player, Qt::CaseInsensitive)) {
                        server_online_players_.append(player);
                        players_dirty = true;
                    }
                } else {
                    auto lm = kLeaveRx.match(ql);
                    if (lm.hasMatch()) {
                        QString player = lm.captured(1);
                        for (int i = server_online_players_.size() - 1; i >= 0; --i) {
                            if (server_online_players_[i].compare(player, Qt::CaseInsensitive) == 0) {
                                server_online_players_.removeAt(i);
                                players_dirty = true;
                            }
                        }
                    }
                }
            }
        }
        for (auto& [sid, buf] : server_logs_by_id_) {
            if (buf.size() > 600) {
                buf.remove(0, buf.size() - 450);
            }
        }
        if (selected_dirty) {
            emit serverLogsChanged();
        }
        if (players_dirty) {
            server_telemetry_["onlineCount"] = server_online_players_.size();
            emit serverPlayersChanged();
            emit serverTelemetryChanged();
        }
    }
}

void BlazeBackend::RefreshSkinPreview(bool clear_portrait_cache) {
    const auto* acc = accounts_.ActiveAccount();
    QString path = (acc && !acc->cached_skin_path.empty())
                       ? QString::fromStdString(acc->cached_skin_path)
                       : QString();
    QString cpath = (acc && !acc->cached_cape_path.empty())
                        ? QString::fromStdString(acc->cached_cape_path)
                        : QString();
    if (!path.isEmpty()) {
        QImage probe(path);
        const int pw = probe.width();
        const int ph = probe.height();
        const bool valid_dims = (pw == 64 && (ph == 64 || ph == 32)) || (pw == 128 && (ph == 128 || ph == 64));
        if (!valid_dims) {
            path.clear();
        }
    }
    active_skin_path_ = path;
    active_cape_path_ = cpath;

    active_preset_id_.clear();
    if (active_skin_path_.isEmpty()) {
        active_preset_id_ = QStringLiteral("steve");
    } else {
        QImage active_img = LoadNormalizedSkinImage(active_skin_path_);
        static const char* kIds[] = {
            "steve", "alex", "ari", "efe", "kai", "makena", "noor", "sunny", "zuri"
        };
        for (const char* pid : kIds) {
            QString qid = QString::fromLatin1(pid);
            if (active_img == BuildPresetSkinImage(qid)) {
                active_preset_id_ = qid;
                break;
            }
        }
    }

    ++skin_revision_;
    if (head_provider_) {
        head_provider_->SetSkinPath(path);
        if (clear_portrait_cache) {
            head_provider_->ClearPortraitCache();
        }
    }
    emit skinsChanged();
}

void BlazeBackend::RefreshManifestAsync(bool force_online) {
    if (manifest_thread_.joinable()) manifest_thread_.join();
    manifest_status_ = QStringLiteral("Fetching Mojang versions...");
    emit stateChanged();

    manifest_thread_ = std::thread([this, force_online]() {
        mojang::VersionManifest fetched;
        std::string err;
        bool ok = mojang::ManifestService::FetchManifest(fetched, err, force_online);
        QMetaObject::invokeMethod(this, [this, ok, fetched = std::move(fetched), err]() mutable {
            if (ok) {
                manifest_ = std::move(fetched);
                manifest_status_ = QString::fromStdString(
                    "Latest: " + manifest_.latest_release + " (" + std::to_string(manifest_.versions.size()) + " versions)");
                instances_.EnsureDefaultInstance(manifest_.latest_release);
                AppendLog("[BLAZE] Loaded Mojang manifest. Latest release: " + manifest_.latest_release);
            } else {
                manifest_status_ = QStringLiteral("Offline (cached versions)");
                instances_.EnsureDefaultInstance("1.21.4");
                AppendLog("[WARN] " + err);
            }
            refreshWorlds();
            emit stateChanged();
            if (!pending_cli_launch_id_.isEmpty()) {
                QString cli_id = pending_cli_launch_id_;
                pending_cli_launch_id_.clear();
                playInstance(cli_id);
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::rescanJava() {
    if (java_thread_.joinable()) java_thread_.join();
    java_thread_ = std::thread([this]() {
        auto found = mojang::JavaFinder::DiscoverRuntimes();
        QMetaObject::invokeMethod(this, [this, found = std::move(found)]() mutable {
            java_runtimes_ = std::move(found);
            AppendLog("[BLAZE] Discovered " + std::to_string(java_runtimes_.size()) + " Java runtime(s):");
            for (const auto& rt : java_runtimes_) {
                AppendLog("  - Java " + std::to_string(rt.major_version) + " [" + rt.vendor + "] " + rt.executable.string());
            }
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::refreshVersions() {
    RefreshManifestAsync(true);
}

void BlazeBackend::RebuildContentCache() {
    const auto* sel = instances_.SelectedInstance();
    if (!sel) {
        cached_mods_list_.clear();
        cached_rpacks_list_.clear();
        cached_shaders_list_.clear();
        return;
    }
    const auto game_dir = instances_.InstanceGameDir(*sel);
    cached_mods_list_ = BuildContentVariantList(game_dir, "mods", tracked_content_, modpack_managed_files_);
    cached_rpacks_list_ = BuildContentVariantList(game_dir, "resourcepacks", tracked_content_, modpack_managed_files_);
    cached_shaders_list_ = BuildContentVariantList(game_dir, "shaderpacks", tracked_content_, modpack_managed_files_);
}

void BlazeBackend::LoadTrackedContentFast() {
    const auto* sel = instances_.SelectedInstance();
    if (!sel) {
        tracked_content_.clear();
        modpack_managed_files_.clear();
        tracked_content_instance_id_.clear();
        RebuildContentCache();
        return;
    }
    const auto game_dir = instances_.InstanceGameDir(*sel);
    auto disk_entries = mods::ModPlatform::LoadContentManifest(game_dir);
    modpack_managed_files_ = !sel->modpack_project_id.empty()
                                 ? mods::ModPlatform::EnsureModpackFilesManifest(game_dir)
                                 : mods::ModPlatform::ModpackFileMap{};

    // Preserve in-memory update check flags when re-reading the same instance
    if (tracked_content_instance_id_ == sel->id) {
        std::unordered_map<std::string, const mods::InstalledContentMeta*> prev_map;
        prev_map.reserve(tracked_content_.size());
        for (const auto& prev : tracked_content_) {
            prev_map[prev.category + "|" + ToLowerAscii(prev.file_name)] = &prev;
        }
        for (auto& d : disk_entries) {
            if (auto it = prev_map.find(d.category + "|" + ToLowerAscii(d.file_name)); it != prev_map.end()) {
                d.has_update = it->second->has_update;
                d.latest_version_id = it->second->latest_version_id;
                d.latest_version_number = it->second->latest_version_number;
            }
        }
    }
    tracked_content_ = std::move(disk_entries);
    tracked_content_instance_id_ = sel->id;
    RebuildContentCache();
}

void BlazeBackend::SyncInstalledContentAsync() {
    const auto* sel = instances_.SelectedInstance();
    if (!sel) return;

    ++content_sync_gen_;
    if (content_sync_in_flight_) {
        pending_content_resync_ = true;
        return;
    }
    if (content_sync_thread_.joinable()) content_sync_thread_.join();

    content_sync_in_flight_ = true;
    emit contentSyncingChanged();

    const uint64_t gen = content_sync_gen_;
    const std::string inst_id = sel->id;
    const std::filesystem::path game_dir = instances_.InstanceGameDir(*sel);
    const std::string mc_ver = sel->mc_version;
    const std::string ldr = sel->loader;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    auto seed_entries = (tracked_content_instance_id_ == inst_id) ? tracked_content_ : std::vector<mods::InstalledContentMeta>{};
    auto mp_managed_copy = modpack_managed_files_;

    content_sync_thread_ = std::thread([this, gen, inst_id, game_dir, mc_ver, ldr, cf_key, seed_entries, mp_managed_copy]() mutable {
        mods::ModPlatform::SyncAndCheckInstalledContent(game_dir, mc_ver, ldr, cf_key, seed_entries);
        // Build QVariantLists off the GUI thread so applying sync results on the main thread is instantaneous!
        QVariantList new_mods = BuildContentVariantList(game_dir, "mods", seed_entries, mp_managed_copy);
        QVariantList new_rpacks = BuildContentVariantList(game_dir, "resourcepacks", seed_entries, mp_managed_copy);
        QVariantList new_shaders = BuildContentVariantList(game_dir, "shaderpacks", seed_entries, mp_managed_copy);

        QMetaObject::invokeMethod(
            this,
            [this, gen, inst_id, synced = std::move(seed_entries),
             new_mods = std::move(new_mods), new_rpacks = std::move(new_rpacks),
             new_shaders = std::move(new_shaders)]() mutable {
                content_sync_in_flight_ = false;
                emit contentSyncingChanged();
                const auto* cur = instances_.SelectedInstance();
                if (cur && cur->id == inst_id && gen == content_sync_gen_) {
                    tracked_content_ = std::move(synced);
                    tracked_content_instance_id_ = inst_id;
                    cached_mods_list_ = std::move(new_mods);
                    cached_rpacks_list_ = std::move(new_rpacks);
                    cached_shaders_list_ = std::move(new_shaders);
                    emit contentChanged();
                    emit modsChanged();
                    emit projectDetailsChanged();
                }
                if (pending_content_resync_) {
                    pending_content_resync_ = false;
                    SyncInstalledContentAsync();
                }
            },
            Qt::QueuedConnection);
    });
}

void BlazeBackend::selectInstance(const QString& id) {
    if (selectedId() == id) {
        if (snapshot_target_is_server_) {
            setSnapshotTargetMode(false);
        }
        return;
    }
    snapshot_target_is_server_ = false;
    instances_.SetSelectedInstanceId(id.toStdString());
    current_files_subpath_.clear();
    instance_log_files_.clear();
    selected_instance_log_file_.clear();
    instance_log_lines_.clear();
    crash_diagnosis_.clear();
    ++crash_analysis_gen_;
    crash_analysis_busy_ = false;
    emit crashAnalysisChanged();
    instance_snapshots_.clear();
    head_snapshot_id_.clear();
    instance_snapshots_storage_label_.clear();
    emit snapshotsChanged();
    cached_screenshots_list_.clear();
    cached_schematics_list_.clear();
    modpack_versions_.clear();
    emit modpackVersionsChanged();
    emit screenshotsChanged();
    refreshInstanceSchematics();
    LoadTrackedContentFast();
    UpdateDiscordPresence();
    emit stateChanged();
    emit contentChanged();
    emit modsChanged();
    emit projectDetailsChanged();
    SyncInstalledContentAsync();
    if (selectedIsModpack()) {
        fetchSelectedModpackVersions();
    }
}

void BlazeBackend::playSelected() {
    const auto* sel = instances_.SelectedInstance();
    if (!sel) return;
    if (IsInstanceRunning(sel->id)) {
        stopInstance(QString::fromStdString(sel->id));
        return;
    }
    if (is_busy_) {
        if (launching_instance_id_ == QString::fromStdString(sel->id)) {
            cancel_download_.store(true);
        }
        return;
    }
    StartLaunchWorkflow(sel->id);
}

void BlazeBackend::playInstance(const QString& id) {
    const std::string sid = id.toStdString();
    if (IsInstanceRunning(sid)) {
        stopInstance(id);
        return;
    }
    if (is_busy_) return;
    if (snapshots_busy_) {
        error_banner_ = QStringLiteral("Wait for the active snapshot operation to finish before launching.");
        emit stateChanged();
        return;
    }
    instances_.SetSelectedInstanceId(sid);
    emit stateChanged();
    StartLaunchWorkflow(sid);
}

void BlazeBackend::stopInstance(const QString& id) {
    const std::string sid = id.toStdString();
    auto it = running_processes_.find(sid);
    if (it != running_processes_.end() && it->second) {
        const auto* inst = instances_.FindById(sid);
        AppendLog("[BLAZE] Stopping '" + (inst ? inst->name : sid) + "'...", sid);
        it->second->Stop();
    }
}

void BlazeBackend::stopAllInstances() {
    if (running_processes_.empty()) return;
    AppendLog("[BLAZE] Stopping all running Minecraft instances...");
    std::vector<std::shared_ptr<proc::ProcessRunner>> to_stop;
    for (const auto& [id, runner] : running_processes_) {
        if (runner) to_stop.push_back(runner);
    }
    for (auto& r : to_stop) {
        r->Stop();
    }
}

namespace {

struct QuickPlayServerStat {
    int64_t play_time_seconds = 0;
    int64_t last_played_ms = 0;
};

std::string QuickPlayStatKey(const std::string& instance_id, const std::string& address) {
    std::string low = address;
    for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return instance_id + "|" + low;
}

std::unordered_map<std::string, QuickPlayServerStat> LoadQuickPlayServerStats() {
    std::unordered_map<std::string, QuickPlayServerStat> out;
    auto path = paths::DataDir() / "quickplay_stats.json";
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return out;
    try {
        auto j = nlohmann::json::parse(ifs);
        if (j.is_object()) {
            for (auto& [k, v] : j.items()) {
                if (!v.is_object()) continue;
                QuickPlayServerStat st;
                st.play_time_seconds = v.value("play_time_seconds", int64_t{0});
                st.last_played_ms = v.value("last_played_ms", int64_t{0});
                out[k] = st;
            }
        }
    } catch (...) {
    }
    return out;
}

void RecordQuickPlayServerStats(const std::string& instance_id, const std::string& address, int64_t delta_seconds) {
    if (instance_id.empty() || address.empty()) return;
    auto stats = LoadQuickPlayServerStats();
    const std::string key = QuickPlayStatKey(instance_id, address);
    auto& st = stats[key];
    if (delta_seconds > 0) st.play_time_seconds += delta_seconds;
    st.last_played_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                            std::chrono::system_clock::now().time_since_epoch())
                            .count();
    nlohmann::json root = nlohmann::json::object();
    for (const auto& [k, v] : stats) {
        root[k] = {{"play_time_seconds", v.play_time_seconds}, {"last_played_ms", v.last_played_ms}};
    }
    auto path = paths::DataDir() / "quickplay_stats.json";
    std::ofstream ofs(path, std::ios::binary | std::ios::trunc);
    if (ofs) ofs << root.dump(2);
}

} // namespace

void BlazeBackend::playWorld(const QString& instanceId, const QString& worldFolder) {
    const std::string sid = instanceId.toStdString();
    if (is_busy_ || IsInstanceRunning(sid)) return;
    instances_.SetSelectedInstanceId(sid);
    emit stateChanged();
    StartLaunchWorkflow(sid, worldFolder.toStdString());
}

void BlazeBackend::playMultiplayerServer(const QString& instanceId,
                                         const QString& serverAddress,
                                         const QString& serverName) {
    const std::string sid = instanceId.toStdString();
    const std::string addr = serverAddress.trimmed().toStdString();
    if (is_busy_ || IsInstanceRunning(sid) || addr.empty()) return;
    instances_.SetSelectedInstanceId(sid);
    RecordQuickPlayServerStats(sid, addr, 0);
    emit stateChanged();
    StartLaunchWorkflow(sid, "", true, addr);
}

void BlazeBackend::refreshWorlds() {
    if (worlds_scan_in_flight_) {
        pending_worlds_rescan_ = true;
        return;
    }
    if (worlds_scan_thread_.joinable()) {
        worlds_scan_thread_.join();
    }

    struct InstanceScanSnap {
        instances::Instance inst;
        std::filesystem::path game_dir;
    };
    std::vector<InstanceScanSnap> snap;
    const auto& all = instances_.Instances();
    snap.reserve(all.size());
    for (const auto& inst : all) {
        snap.push_back(InstanceScanSnap{inst, instances_.InstanceGameDir(inst)});
    }

    worlds_scan_in_flight_ = true;
    pending_worlds_rescan_ = false;
    worlds_scan_thread_ = std::thread([this, snap = std::move(snap)]() {
        const auto qp_stats = LoadQuickPlayServerStats();
        std::vector<mojang::InstanceWorldsGroup> groups;
        groups.reserve(snap.size());
        for (const auto& s : snap) {
            mojang::InstanceWorldsGroup g;
            g.instance_id = s.inst.id;
            g.instance_name = s.inst.name;
            g.mc_version = s.inst.mc_version;
            g.loader = s.inst.loader;
            g.badge = s.inst.badge;
            g.worlds = mojang::WorldScanner::ScanInstanceWorlds(s.inst, s.game_dir);
            g.servers = mojang::WorldScanner::ScanInstanceServers(s.inst, s.game_dir);
            for (auto& srv : g.servers) {
                auto it = qp_stats.find(QuickPlayStatKey(srv.instance_id, srv.address));
                if (it != qp_stats.end()) {
                    srv.play_time_seconds = it->second.play_time_seconds;
                    srv.play_time_label = mojang::WorldScanner::FormatPlayTime(srv.play_time_seconds);
                    srv.last_played_ms = it->second.last_played_ms;
                    srv.last_played_label = mojang::WorldScanner::FormatLastPlayedMs(srv.last_played_ms);
                }
            }
            groups.push_back(std::move(g));
        }

        QMetaObject::invokeMethod(this, [this, groups = std::move(groups)]() mutable {
            // Preserve previously pinged MOTDs for unchanged server addresses while refreshing
            std::unordered_map<std::string, mojang::InstanceServerEntry> prev_ping;
            for (const auto& old_g : world_groups_) {
                for (const auto& old_s : old_g.servers) {
                    if (old_s.online || !old_s.motd.empty()) {
                        prev_ping[ToLowerAscii(old_s.address)] = old_s;
                    }
                }
            }
            for (auto& g : groups) {
                for (auto& s : g.servers) {
                    auto pit = prev_ping.find(ToLowerAscii(s.address));
                    if (pit != prev_ping.end()) {
                        s.motd = pit->second.motd;
                        s.motd_html = pit->second.motd_html;
                        s.online = pit->second.online;
                        s.players_online = pit->second.players_online;
                        s.players_max = pit->second.players_max;
                        s.ping_ms = pit->second.ping_ms;
                        if (!s.has_icon && pit->second.has_icon) {
                            s.has_icon = true;
                            s.icon_data_url = pit->second.icon_data_url;
                        }
                    }
                }
            }
            world_groups_ = std::move(groups);
            worlds_scan_in_flight_ = false;
            emit worldsChanged();
            PingScannedServersAsync();
            if (pending_worlds_rescan_) {
                pending_worlds_rescan_ = false;
                refreshWorlds();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::PingScannedServersAsync() {
    std::vector<std::string> unique_addrs;
    std::unordered_set<std::string> seen;
    for (const auto& g : world_groups_) {
        for (const auto& s : g.servers) {
            std::string low = ToLowerAscii(s.address);
            if (!low.empty() && seen.insert(low).second) {
                unique_addrs.push_back(s.address);
            }
        }
    }
    if (unique_addrs.empty()) return;

    if (worlds_ping_in_flight_) {
        pending_worlds_ping_ = true;
        return;
    }
    const uint64_t gen = ++worlds_ping_gen_;
    if (worlds_ping_thread_.joinable()) {
        worlds_ping_thread_.join();
    }
    worlds_ping_in_flight_ = true;
    pending_worlds_ping_ = false;

    worlds_ping_thread_ = std::thread([this, gen, addrs = std::move(unique_addrs)]() {
        struct PingRes {
            std::string addr_low;
            bool online = false;
            std::string motd;
            std::string motd_html;
            std::string favicon;
            int players_online = -1;
            int players_max = -1;
            int ping_ms = -1;
        };

        std::vector<PingRes> results(addrs.size());
        std::vector<std::thread> workers;
        const size_t max_workers = std::min<size_t>(addrs.size(), 6);
        std::atomic<size_t> next_idx{0};
        workers.reserve(max_workers);
        for (size_t w = 0; w < max_workers; ++w) {
            workers.emplace_back([&]() {
                for (;;) {
                    size_t i = next_idx.fetch_add(1);
                    if (i >= addrs.size()) break;
                    PingRes r;
                    r.addr_low = ToLowerAscii(addrs[i]);
                    r.online = mojang::WorldScanner::PingMinecraftServer(
                        addrs[i], r.motd, r.motd_html, r.favicon, r.players_online, r.players_max, r.ping_ms);
                    results[i] = std::move(r);
                }
            });
        }
        for (auto& t : workers) {
            if (t.joinable()) t.join();
        }

        QMetaObject::invokeMethod(this, [this, gen, results = std::move(results)]() mutable {
            worlds_ping_in_flight_ = false;
            if (gen == worlds_ping_gen_) {
                std::unordered_map<std::string, PingRes> by_addr;
                for (auto& r : results) {
                    by_addr[r.addr_low] = std::move(r);
                }
                bool any_changed = false;
                for (auto& g : world_groups_) {
                    for (auto& s : g.servers) {
                        auto it = by_addr.find(ToLowerAscii(s.address));
                        if (it == by_addr.end()) continue;
                        const auto& pr = it->second;
                        if (pr.online) {
                            s.online = true;
                            if (!pr.motd.empty()) s.motd = pr.motd;
                            if (!pr.motd_html.empty()) s.motd_html = pr.motd_html;
                            s.players_online = pr.players_online;
                            s.players_max = pr.players_max;
                            s.ping_ms = pr.ping_ms;
                            if (!s.has_icon && !pr.favicon.empty()) {
                                s.has_icon = true;
                                s.icon_data_url = pr.favicon;
                            }
                            any_changed = true;
                        } else if (s.online || s.ping_ms >= 0) {
                            s.online = false;
                            s.players_online = -1;
                            s.players_max = -1;
                            s.ping_ms = -1;
                            any_changed = true;
                        }
                    }
                }
                if (any_changed) {
                    emit worldsChanged();
                }
            }
            if (pending_worlds_ping_) {
                pending_worlds_ping_ = false;
                PingScannedServersAsync();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::openWorldFolder(const QString& instanceId, const QString& worldFolder) {
    if (auto* inst = instances_.FindById(instanceId.toStdString())) {
        auto dir = instances_.InstanceGameDir(*inst) / "saves";
        if (!worldFolder.isEmpty()) dir /= worldFolder.toStdString();
        proc::OpenFolderInExplorer(dir);
    }
}

void BlazeBackend::deleteWorld(const QString& instanceId, const QString& worldFolder) {
    if (IsInstanceRunning(instanceId.toStdString())) {
        error_banner_ = QStringLiteral("Stop the running instance before deleting one of its worlds.");
        emit stateChanged();
        return;
    }
    if (auto* inst = instances_.FindById(instanceId.toStdString())) {
        auto dir = instances_.InstanceGameDir(*inst) / "saves" / worldFolder.toStdString();
        std::string err;
        if (mojang::WorldScanner::DeleteWorld(dir, err)) {
            AppendLog("[BLAZE] Deleted world '" + worldFolder.toStdString() + "' from " + inst->name);
            refreshWorlds();
        } else {
            error_banner_ = QString::fromStdString(err);
            emit stateChanged();
        }
    }
}

void BlazeBackend::stopOrCancel() {
    if (is_busy_) {
        cancel_download_.store(true);
    } else if (selectedRunning()) {
        stopInstance(selectedId());
    } else if (!running_processes_.empty()) {
        stopAllInstances();
    }
}

void BlazeBackend::createInstance(const QString& name, const QString& mcVersion, int ramMb) {
    createCustomInstance(name, mcVersion, QStringLiteral("Vanilla"), ramMb);
}

void BlazeBackend::createCustomInstance(const QString& name,
                                        const QString& mcVersion,
                                        const QString& loader,
                                        int ramMb,
                                        const QString& group,
                                        const QString& loaderVersion) {
    std::string ver = mcVersion.trimmed().toStdString();
    if (ver.empty()) ver = manifest_.latest_release.empty() ? "1.21.4" : manifest_.latest_release;
    std::string ldr = loader.trimmed().isEmpty() ? "Vanilla" : loader.trimmed().toStdString();
    std::string ldr_ver = loaderVersion.trimmed().toStdString();
    if (ToLowerAscii(ldr) == "vanilla" || ToLowerAscii(ldr_ver) == "latest" || ToLowerAscii(ldr_ver) == "latest (auto)") {
        ldr_ver.clear();
    }
    std::string grp = group.trimmed().toStdString();
    auto& inst = instances_.CreateInstance(name.trimmed().toStdString(), ver, ramMb, ldr, ldr_ver, grp);
    std::string ldr_desc = ldr + (ldr_ver.empty() ? "" : (" " + ldr_ver));
    AppendLog("[BLAZE] Created instance '" + inst.name + "' (" + ldr_desc + " / MC " + ver + ", group: " + inst.group + ")");

    QString default_profile_note;
    const std::string& def_prof_id = instances_.Config().default_settings_profile_id;
    if (!def_prof_id.empty()) {
        if (const auto* def_prof = settings_profiles_.FindById(def_prof_id)) {
            bool cfg_changed = false;
            std::string prof_err;
            if (settings_profiles_.ApplyProfileToInstance(def_prof_id, inst, instances_.InstanceGameDir(inst), cfg_changed, prof_err)) {
                if (cfg_changed) instances_.Save();
                AppendLog("[PROFILES] Auto-applied default settings profile '" + def_prof->name + "' to '" + inst.name + "'.");
                default_profile_note = QString(" Applied default profile '%1'.").arg(QString::fromStdString(def_prof->name));
            }
        }
    }

    notice_banner_ = QString("Created instance '%1' (%2 %3) in %4.%5")
                         .arg(QString::fromStdString(inst.name),
                              QString::fromStdString(ldr_desc),
                              QString::fromStdString(ver),
                              QString::fromStdString(inst.group),
                              default_profile_note);
    refreshWorlds();
    UpdateDiscordPresence();
    emit stateChanged();
}

void BlazeBackend::fetchLoaderVersions(const QString& loader, const QString& mcVersion) {
    QString ldr = loader.trimmed();
    QString ver = mcVersion.trimmed();
    ++loader_versions_gen_;

    if (ldr.isEmpty() || ldr.compare(QStringLiteral("Vanilla"), Qt::CaseInsensitive) == 0 || ver.isEmpty()) {
        available_loader_versions_.clear();
        loader_versions_error_.clear();
        loader_versions_busy_ = false;
        has_pending_loader_versions_ = false;
        emit loaderVersionsChanged();
        return;
    }

    PendingLoaderVerReq req{ldr, ver};
    if (loader_versions_busy_) {
        pending_loader_versions_ = std::move(req);
        has_pending_loader_versions_ = true;
        available_loader_versions_.clear();
        loader_versions_error_.clear();
        emit loaderVersionsChanged();
        return;
    }

    StartFetchLoaderVersions(req);
}

void BlazeBackend::StartFetchLoaderVersions(const PendingLoaderVerReq& req) {
    if (loader_versions_thread_.joinable()) loader_versions_thread_.join();

    loader_versions_busy_ = true;
    available_loader_versions_.clear();
    loader_versions_error_.clear();
    emit loaderVersionsChanged();

    const uint64_t gen = loader_versions_gen_;
    const std::string ldr = req.loader.toStdString();
    const std::string ver = req.mc_version.toStdString();

    loader_versions_thread_ = std::thread([this, gen, ldr, ver]() {
        std::vector<std::string> versions;
        std::string err;
        bool ok = mojang::LoaderInstaller::FetchLoaderVersions(ldr, ver, versions, err);

        QStringList qvers;
        qvers.reserve(static_cast<qsizetype>(std::min<size_t>(versions.size(), 80)));
        for (size_t i = 0; i < versions.size() && i < 80; ++i) {
            qvers.append(QString::fromStdString(versions[i]));
        }

        QMetaObject::invokeMethod(this, [this, gen, ok, qvers = std::move(qvers), err]() mutable {
            loader_versions_busy_ = false;
            if (gen == loader_versions_gen_) {
                if (ok) {
                    available_loader_versions_ = std::move(qvers);
                    loader_versions_error_.clear();
                } else {
                    available_loader_versions_.clear();
                    loader_versions_error_ = QString::fromStdString(err);
                }
            }
            emit loaderVersionsChanged();
            if (has_pending_loader_versions_) {
                has_pending_loader_versions_ = false;
                PendingLoaderVerReq next = std::move(pending_loader_versions_);
                StartFetchLoaderVersions(next);
            }
        }, Qt::QueuedConnection);
    });
}

bool BlazeBackend::createInstanceGroup(const QString& name) {
    std::string canonical;
    std::string raw = name.trimmed().toStdString();
    if (raw.empty()) {
        error_banner_ = QStringLiteral("Enter a group name.");
        emit stateChanged();
        return false;
    }
    if (!instances_.CreateGroup(raw, canonical)) {
        error_banner_ = QString("Group '%1' already exists.").arg(QString::fromStdString(canonical.empty() ? raw : canonical));
        emit stateChanged();
        return false;
    }
    error_banner_.clear();
    notice_banner_ = QString("Created group '%1'.").arg(QString::fromStdString(canonical));
    AppendLog("[BLAZE] Created instance group: " + canonical);
    emit stateChanged();
    return true;
}

bool BlazeBackend::renameInstanceGroup(const QString& oldName, const QString& newName) {
    std::string old_s = oldName.trimmed().toStdString();
    std::string new_s = newName.trimmed().toStdString();
    if (!instances_.RenameGroup(old_s, new_s)) {
        error_banner_ = QStringLiteral("Could not rename group (built-in or duplicate name).");
        emit stateChanged();
        return false;
    }
    error_banner_.clear();
    notice_banner_ = QString("Renamed group '%1' to '%2'.").arg(oldName.trimmed(), newName.trimmed());
    emit stateChanged();
    return true;
}

bool BlazeBackend::deleteInstanceGroup(const QString& name) {
    std::string nm = name.trimmed().toStdString();
    if (!instances_.DeleteGroup(nm)) {
        error_banner_ = QStringLiteral("Built-in groups cannot be deleted.");
        emit stateChanged();
        return false;
    }
    error_banner_.clear();
    notice_banner_ = QString("Removed group '%1'. Its instances were reassigned to their default groups.").arg(name.trimmed());
    emit stateChanged();
    return true;
}

void BlazeBackend::setInstanceGroup(const QString& id, const QString& groupName) {
    std::string target = id.isEmpty() ? instances_.SelectedInstanceId() : id.toStdString();
    if (instances_.SetInstanceGroup(target, groupName.trimmed().toStdString())) {
        emit stateChanged();
    }
}

void BlazeBackend::setInstanceLoader(const QString& id, const QString& loader, const QString& loaderVersion) {
    if (is_busy_ || IsInstanceRunning(id.toStdString())) return;
    std::string target = id.isEmpty() ? instances_.SelectedInstanceId() : id.toStdString();
    if (auto* inst = instances_.FindById(target)) {
        if (!inst->modpack_project_id.empty() && !inst->modpack_unlocked) {
            error_banner_ = QStringLiteral("Loader is managed by this modpack. Enable 'Edit modpack as instance' in Settings -> Installation to unlock.");
            emit stateChanged();
            return;
        }
        inst->loader = loader.trimmed().isEmpty() ? "Vanilla" : loader.trimmed().toStdString();
        inst->loader_version = loaderVersion.trimmed().toStdString();
        if (inst->group == instances::InstanceManager::kGroupVanilla && inst->loader != "Vanilla") {
            inst->group = instances::InstanceManager::kGroupUngrouped;
        }
        instances_.Save();
        AppendLog("[BLAZE] Updated instance '" + inst->name + "' loader to " + inst->loader);
        notice_banner_ = QString::fromStdString("Switched '" + inst->name + "' loader to " + inst->loader + ".");
        emit stateChanged();
    }
}

void BlazeBackend::setModpackUnlocked(bool unlocked) {
    auto* inst = instances_.SelectedInstance();
    if (!inst || inst->modpack_project_id.empty()) return;
    if (inst->modpack_unlocked == unlocked) return;
    inst->modpack_unlocked = unlocked;
    instances_.Save();
    AppendLog(std::string("[BLAZE] ") + (unlocked ? "Unlocked" : "Re-locked") + " modpack instance '" + inst->name + "'");
    notice_banner_ = unlocked
                         ? QStringLiteral("Modpack unlocked as custom instance — loader, version, and mod removal are now enabled.")
                         : QStringLiteral("Modpack management restored — switch versions from the banner or Installation settings.");
    error_banner_.clear();
    emit stateChanged();
    emit contentChanged();
    emit modsChanged();
    if (!unlocked) {
        fetchSelectedModpackVersions();
    }
}

void BlazeBackend::duplicateInstance(const QString& id) {
    std::string target = id.isEmpty() ? instances_.SelectedInstanceId() : id.toStdString();
    if (auto* dup = instances_.DuplicateInstance(target)) {
        AppendLog("[BLAZE] Duplicated instance as '" + dup->name + "'");
        notice_banner_ = QString::fromStdString("Copied instance as '" + dup->name + "'.");
        refreshWorlds();
        emit stateChanged();
    }
}

void BlazeBackend::changeSelectedVersion(const QString& mcVersion) {
    if (is_busy_ || selectedRunning()) return;
    if (selectedModpackLocked()) {
        error_banner_ = QStringLiteral("Minecraft version is managed by this modpack. Switch modpack versions or enable 'Edit modpack as instance' in Settings.");
        emit stateChanged();
        return;
    }
    std::string target = instances_.SelectedInstanceId();
    if (instances_.SetInstanceVersion(target, mcVersion.trimmed().toStdString())) {
        AppendLog("[BLAZE] Switched instance version to Minecraft " + mcVersion.trimmed().toStdString());
        status_text_ = QStringLiteral("Ready to play");
        emit stateChanged();
        emit launchProgressChanged();
    }
}

void BlazeBackend::prepareSelectedAgain() {
    if (is_busy_ || selectedRunning()) return;
    if (const auto* sel = instances_.SelectedInstance()) {
        StartLaunchWorkflow(sel->id, "", false);
    }
}

void BlazeBackend::createDesktopShortcut(const QString& id) {
    std::string target = id.isEmpty() ? instances_.SelectedInstanceId() : id.toStdString();
    const auto* inst = instances_.FindById(target);
    if (!inst) return;

    std::filesystem::path icon_ico = EnsureInstanceShortcutIco(*inst);
    std::filesystem::path shortcut_path;
    std::string err;
    if (shortcut::CreateInstanceDesktopShortcut(inst->id, inst->name, icon_ico, shortcut_path, err)) {
        AppendLog("[BLAZE] Created Desktop shortcut: " + shortcut_path.string());
        error_banner_.clear();
        notice_banner_ = QString::fromStdString("Desktop shortcut created: " + shortcut_path.filename().string());
    } else {
        AppendLog("[ERROR] Desktop shortcut failed: " + err);
        error_banner_ = QString::fromStdString(err);
    }
    emit stateChanged();
}

void BlazeBackend::launchFromCli(const QString& id) {
    if (id.trimmed().isEmpty()) return;
    std::string sid = id.trimmed().toStdString();
    if (instances_.FindById(sid)) {
        instances_.SetSelectedInstanceId(sid);
    }
    AppendLog("[BLAZE] CLI --launch requested for instance: " + sid);
    if (!manifest_.versions.empty()) {
        playInstance(id.trimmed());
    } else {
        pending_cli_launch_id_ = id.trimmed();
    }
    emit stateChanged();
}

void BlazeBackend::deleteInstance(const QString& id) {
    if (IsInstanceRunning(id.toStdString())) {
        error_banner_ = QStringLiteral("Stop the running instance before deleting it.");
        emit stateChanged();
        return;
    }
    instances_.DeleteInstance(id.toStdString());
    refreshWorlds();
    emit stateChanged();
}

void BlazeBackend::openInstanceFolder(const QString& id) {
    std::string target = id.isEmpty() ? instances_.SelectedInstanceId() : id.toStdString();
    if (auto* inst = instances_.FindById(target)) {
        proc::OpenFolderInExplorer(instances_.InstanceGameDir(*inst));
    }
}

void BlazeBackend::openInstanceSubfolder(const QString& subfolder) {
    if (const auto* inst = instances_.SelectedInstance()) {
        auto dir = instances_.InstanceGameDir(*inst);
        if (!subfolder.trimmed().isEmpty()) {
            dir /= subfolder.trimmed().toStdString();
        }
        proc::OpenFolderInExplorer(dir);
    }
}

void BlazeBackend::refreshInstanceContent() {
    LoadTrackedContentFast();
    emit contentChanged();
    emit modsChanged();
}

void BlazeBackend::checkInstalledContentUpdates() {
    LoadTrackedContentFast();
    SyncInstalledContentAsync();
}

void BlazeBackend::toggleContentItem(const QString& category, const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    const std::string inst_id = inst->id;
    const std::string cat_s = category.toStdString();
    const std::string file_s = fileName.toStdString();
    const std::string file_low = ToLowerAscii(file_s);
    const bool was_disabled = (file_low.size() > 9 && file_low.compare(file_low.size() - 9, 9, ".disabled") == 0);
    std::string err;
    if (instances::InstanceContent::ToggleItem(
            instances_.InstanceGameDir(*inst), cat_s, file_s, err)) {
        RebuildContentCache();
        emit contentChanged();
        if (ToLowerAscii(cat_s) == "mods") {
            AutoSyncLinkedServersForInstance(inst_id, was_disabled ? std::vector<std::string>{} : std::vector<std::string>{file_s});
        }
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::deleteContentItem(const QString& category, const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    const std::string inst_id = inst->id;
    const std::string cat_s = category.toStdString();
    const std::string file_s = fileName.toStdString();
    if (!inst->modpack_project_id.empty() && !inst->modpack_unlocked &&
        mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat_s, file_s)) {
        error_banner_ = QStringLiteral("This item is part of the modpack. Disable it with the toggle switch, or enable 'Edit modpack as instance' in Settings -> Installation to remove it.");
        emit stateChanged();
        return;
    }
    std::string err;
    if (instances::InstanceContent::DeleteItem(
            instances_.InstanceGameDir(*inst), cat_s, file_s, err)) {
        AppendLog("[BLAZE] Deleted " + cat_s + "/" + file_s);
        LoadTrackedContentFast();
        mods::ModPlatform::SaveContentManifest(instances_.InstanceGameDir(*inst), tracked_content_);
        emit contentChanged();
        emit modsChanged();
        emit projectDetailsChanged();
        if (ToLowerAscii(cat_s) == "mods") {
            AutoSyncLinkedServersForInstance(inst_id, {file_s});
        }
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::bulkSetContentEnabled(const QString& category, const QStringList& fileNames, bool enable) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileNames.isEmpty()) return;

    const std::string inst_id = inst->id;
    const std::string cat_s = category.toStdString();
    const auto game_dir = instances_.InstanceGameDir(*inst);
    const auto disk_items = instances::InstanceContent::ListItems(game_dir, cat_s);

    std::set<std::string> targets;
    for (const QString& fn : fileNames) {
        std::string low = ToLowerAscii(fn.trimmed().toStdString());
        if (!low.empty()) targets.insert(std::move(low));
    }

    int changed = 0;
    std::string last_err;
    std::vector<std::string> disabled_files;
    for (const auto& item : disk_items) {
        if (targets.count(ToLowerAscii(item.file_name)) == 0 &&
            targets.count(ToLowerAscii(item.display_name)) == 0) {
            continue;
        }
        if (item.enabled == enable) continue;
        std::string err;
        if (instances::InstanceContent::ToggleItem(game_dir, cat_s, item.file_name, err)) {
            ++changed;
            if (!enable) disabled_files.push_back(item.display_name.empty() ? item.file_name : item.display_name);
        } else if (last_err.empty()) {
            last_err = err;
        }
    }

    if (changed > 0) {
        RebuildContentCache();
        notice_banner_ = QString("%1 %2 item(s) in %3.")
                             .arg(enable ? QStringLiteral("Enabled") : QStringLiteral("Disabled"))
                             .arg(changed)
                             .arg(category);
        error_banner_.clear();
        emit contentChanged();
        emit stateChanged();
        if (ToLowerAscii(cat_s) == "mods") {
            AutoSyncLinkedServersForInstance(inst_id, disabled_files);
        }
    } else if (!last_err.empty()) {
        error_banner_ = QString::fromStdString(last_err);
        emit stateChanged();
    }
}

void BlazeBackend::bulkDeleteContent(const QString& category, const QStringList& fileNames) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileNames.isEmpty()) return;

    const std::string inst_id = inst->id;
    const std::string cat_s = category.toStdString();
    const auto game_dir = instances_.InstanceGameDir(*inst);
    const auto disk_items = instances::InstanceContent::ListItems(game_dir, cat_s);
    const bool mp_locked = !inst->modpack_project_id.empty() && !inst->modpack_unlocked;

    std::set<std::string> targets;
    for (const QString& fn : fileNames) {
        std::string low = ToLowerAscii(fn.trimmed().toStdString());
        if (!low.empty()) targets.insert(std::move(low));
    }

    int deleted = 0;
    int skipped_locked = 0;
    std::string last_err;
    std::vector<std::string> deleted_files;

    if (ToLowerAscii(cat_s) == "mods") {
        TryAutoSnapshot(*inst, "Before bulk remove (" + std::to_string(targets.size()) + " mod(s))", "auto_bulk");
    }

    for (const auto& item : disk_items) {
        if (targets.count(ToLowerAscii(item.file_name)) == 0 &&
            targets.count(ToLowerAscii(item.display_name)) == 0) {
            continue;
        }
        if (mp_locked && mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat_s, item.display_name)) {
            ++skipped_locked;
            continue;
        }
        std::string err;
        if (instances::InstanceContent::DeleteItem(game_dir, cat_s, item.file_name, err)) {
            ++deleted;
            deleted_files.push_back(item.display_name.empty() ? item.file_name : item.display_name);
        } else if (last_err.empty()) {
            last_err = err;
        }
    }

    if (deleted > 0) {
        AppendLog("[BLAZE] Bulk deleted " + std::to_string(deleted) + " item(s) from " + cat_s);
        LoadTrackedContentFast();
        mods::ModPlatform::SaveContentManifest(game_dir, tracked_content_);
        notice_banner_ = skipped_locked > 0
                             ? QString("Removed %1 item(s) (%2 modpack-managed item(s) skipped).").arg(deleted).arg(skipped_locked)
                             : QString("Removed %1 item(s) from %2.").arg(deleted).arg(category);
        error_banner_.clear();
        emit contentChanged();
        emit modsChanged();
        emit projectDetailsChanged();
        emit stateChanged();
        if (ToLowerAscii(cat_s) == "mods") {
            AutoSyncLinkedServersForInstance(inst_id, deleted_files);
        }
    } else if (skipped_locked > 0) {
        error_banner_ = QStringLiteral("Selected items are managed by this modpack. Enable 'Edit modpack as instance' in Settings -> Installation to remove them.");
        emit stateChanged();
    } else if (!last_err.empty()) {
        error_banner_ = QString::fromStdString(last_err);
        emit stateChanged();
    }
}

void BlazeBackend::updateAllContent(const QString& category) {
    StartBatchContentUpdate(ToLowerAscii(category.trimmed().toStdString()), {});
}

void BlazeBackend::bulkUpdateContent(const QString& category, const QStringList& fileNames) {
    std::set<std::string> only;
    for (const QString& fn : fileNames) {
        std::string s = ToLowerAscii(fn.trimmed().toStdString());
        if (s.size() > 9 && s.compare(s.size() - 9, 9, ".disabled") == 0) {
            s.resize(s.size() - 9);
        }
        if (!s.empty()) only.insert(std::move(s));
    }
    if (only.empty()) return;
    StartBatchContentUpdate(ToLowerAscii(category.trimmed().toStdString()), only);
}

void BlazeBackend::StartBatchContentUpdate(const std::string& category_filter,
                                           const std::set<std::string>& only_files_lower) {
    if (mods_busy_) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    const bool mp_locked = !inst->modpack_project_id.empty() && !inst->modpack_unlocked;
    std::vector<mods::InstalledContentMeta> queue;
    for (const auto& tm : tracked_content_) {
        if (!category_filter.empty() && ToLowerAscii(tm.category) != category_filter) continue;
        if (tm.pinned) continue;
        if (!tm.has_update || tm.project_id.empty()) continue;
        if (mp_locked && mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, tm.category, tm.file_name)) {
            continue;
        }
        if (!only_files_lower.empty() && only_files_lower.count(ToLowerAscii(tm.file_name)) == 0) {
            continue;
        }
        queue.push_back(tm);
    }

    if (queue.empty()) {
        notice_banner_ = QStringLiteral("All eligible items are already up to date.");
        emit stateChanged();
        return;
    }

    if (mods_thread_.joinable()) mods_thread_.join();

    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 4;
    busy_project_id_.clear();
    busy_version_id_.clear();
    mods_error_.clear();
    mods_activity_title_ = QString("Updating %1 Item(s)").arg(static_cast<int>(queue.size()));
    mods_status_ = QString("Updating 1/%1...").arg(static_cast<int>(queue.size()));
    cancel_download_.store(false);
    emit modsChanged();

    const std::string inst_id = inst->id;
    const std::string inst_name = inst->name;
    const instances::SnapshotRuntimeState snap_rt{
        inst->mc_version, inst->loader, inst->loader_version, inst->extra_jvm_args};
    const std::string snap_ignore = EffectiveSnapshotIgnorePatternsFor(*inst);
    const std::filesystem::path game_dir = instances_.InstanceGameDir(*inst);
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const std::string snap_storage = instances_.Config().snapshot_storage_mode;
    bool snap_auto = false;
    int snap_max_auto = 15;
    bool snap_jars = true;
    EffectiveSnapshotSettingsFor(*inst, snap_auto, snap_max_auto, snap_jars);

    mods_thread_ = std::thread([this, inst_id, inst_name, snap_rt, snap_ignore, snap_storage, game_dir, cf_key,
                                snap_auto, snap_max_auto, snap_jars,
                                queue = std::move(queue)]() {
        const std::string& mc_ver = snap_rt.mc_version;
        const std::string& ldr = snap_rt.loader;
        if (snap_auto) {
            instances::SnapshotMeta sm;
            std::string serr;
            std::string slabel = "Before Update (" + std::to_string(queue.size()) + " item" + (queue.size() == 1 ? "" : "s") + ")";
            if (instances::SnapshotManager::CreateSnapshot(
                    game_dir, snap_rt, slabel, "auto_update", true, snap_jars, snap_storage, snap_max_auto, snap_ignore, sm, serr)) {
                AppendLog("[SNAPSHOT] Auto-created '" + sm.label + "' (" + std::to_string(sm.mod_count) +
                          " mods, " + std::to_string(sm.config_file_count) + " configs)", inst_id);
            }
        }
        std::vector<std::pair<std::string, mods::InstalledContentMeta>> updated_entries;
        int succeeded = 0;
        int failed = 0;
        std::string first_err;
        const size_t total = queue.size();

        for (size_t i = 0; i < total; ++i) {
            if (cancel_download_.load()) break;
            const auto& tm = queue[i];
            const std::string label = !tm.title.empty() ? tm.title : tm.file_name;
            int pct = 5 + static_cast<int>((static_cast<double>(i) / static_cast<double>(total)) * 90.0);

            QMetaObject::invokeMethod(this, [this, i, total, pct, qlabel = QString::fromStdString(label), qpid = QString::fromStdString(tm.project_id)]() {
                busy_project_id_ = qpid;
                mods_progress_ = std::clamp(pct, 5, 95);
                mods_status_ = QString("Updating (%1/%2): %3").arg(static_cast<int>(i + 1)).arg(static_cast<int>(total)).arg(qlabel);
                emit modsChanged();
            }, Qt::QueuedConnection);

            std::string pt = mods::ModPlatform::ProjectTypeForCategory(tm.category);
            std::string installed_file;
            std::string err;
            mods::InstalledContentMeta new_meta;
            bool ok = mods::ModPlatform::InstallProjectToInstance(
                tm.platform.empty() ? "modrinth" : tm.platform,
                tm.project_id,
                pt,
                game_dir,
                mc_ver,
                ldr,
                cf_key,
                installed_file,
                err,
                &new_meta,
                tm.file_name,
                tm.latest_version_id);
            if (!ok && !tm.latest_version_id.empty()) {
                err.clear();
                ok = mods::ModPlatform::InstallProjectToInstance(
                    tm.platform.empty() ? "modrinth" : tm.platform,
                    tm.project_id,
                    pt,
                    game_dir,
                    mc_ver,
                    ldr,
                    cf_key,
                    installed_file,
                    err,
                    &new_meta,
                    tm.file_name);
            }
            if (ok) {
                if (new_meta.slug.empty()) new_meta.slug = tm.slug;
                if (new_meta.title.empty()) new_meta.title = tm.title;
                if (new_meta.author.empty()) new_meta.author = tm.author;
                if (new_meta.icon_url.empty()) new_meta.icon_url = tm.icon_url;
                new_meta.has_update = false;
                updated_entries.emplace_back(tm.file_name, std::move(new_meta));
                ++succeeded;
            } else {
                ++failed;
                if (first_err.empty()) first_err = label + ": " + err;
                AppendLog("[MODS WARN] Failed to update '" + label + "': " + err);
            }
        }

        const bool was_cancelled = cancel_download_.load();
        QMetaObject::invokeMethod(this, [this, inst_id, inst_name, game_dir, succeeded, failed, was_cancelled, first_err, updated_entries = std::move(updated_entries)]() mutable {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            busy_project_id_.clear();
            busy_version_id_.clear();

            bool any_mod_updated = false;
            std::vector<std::string> replaced_mod_files;
            if (!updated_entries.empty()) {
                auto entries = (tracked_content_instance_id_ == inst_id)
                                   ? tracked_content_
                                   : mods::ModPlatform::LoadContentManifest(game_dir);
                for (const auto& [old_fname, nm] : updated_entries) {
                    if (ToLowerAscii(nm.category) == "mods") {
                        any_mod_updated = true;
                        if (!old_fname.empty() && ToLowerAscii(old_fname) != ToLowerAscii(nm.file_name)) {
                            replaced_mod_files.push_back(old_fname);
                        }
                    }
                    entries.erase(
                        std::remove_if(entries.begin(), entries.end(), [&](const mods::InstalledContentMeta& e) {
                            if (e.category != nm.category) return false;
                            if (!e.project_id.empty() && e.platform == nm.platform && e.project_id == nm.project_id) return true;
                            if (ToLowerAscii(e.file_name) == ToLowerAscii(old_fname)) return true;
                            if (ToLowerAscii(e.file_name) == ToLowerAscii(nm.file_name)) return true;
                            return false;
                        }),
                        entries.end());
                    entries.push_back(nm);
                }
                mods::ModPlatform::SaveContentManifest(game_dir, entries);
                if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == inst_id) {
                    tracked_content_ = std::move(entries);
                    tracked_content_instance_id_ = inst_id;
                    RebuildContentCache();
                    SyncInstalledContentAsync();
                }
                if (any_mod_updated) {
                    AutoSyncLinkedServersForInstance(inst_id, replaced_mod_files);
                }
            }

            if (was_cancelled) {
                notice_banner_ = QString("Update cancelled (%1 item(s) updated before stopping).").arg(succeeded);
            } else if (failed == 0) {
                notice_banner_ = QString("Updated %1 item(s) in '%2'.").arg(succeeded).arg(QString::fromStdString(inst_name));
                error_banner_.clear();
            } else if (succeeded > 0) {
                notice_banner_ = QString("Updated %1 item(s) (%2 failed).").arg(succeeded).arg(failed);
                error_banner_ = QString::fromStdString(first_err);
            } else {
                error_banner_ = QString::fromStdString(first_err.empty() ? "Batch update failed." : first_err);
            }
            mods_status_.clear();
            AppendLog("[MODS] Batch update finished: " + std::to_string(succeeded) + " updated, " + std::to_string(failed) + " failed.");
            emit contentChanged();
            emit modsChanged();
            emit projectDetailsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::importLocalContentFile(const QString& category, const QString& fileUrlOrPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileUrlOrPath.trimmed().isEmpty()) return;

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));

    const std::string cat_s = category.toStdString();
    if (!inst->modpack_project_id.empty() && !inst->modpack_unlocked &&
        mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat_s, src.filename().string())) {
        error_banner_ = QStringLiteral("Cannot overwrite a file bundled by the modpack. Enable 'Edit modpack as instance' in Settings -> Installation to modify bundled files.");
        emit stateChanged();
        return;
    }

    std::string err;
    const std::string inst_id = inst->id;
    if (instances::InstanceContent::ImportLocalFile(
            instances_.InstanceGameDir(*inst), cat_s, src, err)) {
        AppendLog("[BLAZE] Imported " + src.filename().string() + " into " + cat_s);
        notice_banner_ = QString::fromStdString("Added " + src.filename().string() + " to " + cat_s + ".");
        LoadTrackedContentFast();
        emit contentChanged();
        emit stateChanged();
        SyncInstalledContentAsync();
        if (ToLowerAscii(cat_s) == "mods") {
            AutoSyncLinkedServersForInstance(inst_id);
        }
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::saveInstanceSettings(const QVariantMap& cfg) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    const bool modpack_locked = !inst->modpack_project_id.empty() && !inst->modpack_unlocked;

    QString new_name = cfg.value("name").toString().trimmed();
    if (!new_name.isEmpty()) inst->name = new_name.toStdString();

    if (!modpack_locked) {
        QString new_ver = cfg.value("mcVersion").toString().trimmed();
        if (!new_ver.isEmpty()) inst->mc_version = new_ver.toStdString();
    }

    bool mods_cleared = false;
    int removed_mod_count = 0;
    QString old_loader_q = QString::fromStdString(inst->loader.empty() ? "Vanilla" : inst->loader);

    QString new_ldr = cfg.value("loader").toString().trimmed();
    if (!modpack_locked && !new_ldr.isEmpty()) {
        const std::string cur_ldr = inst->loader.empty() ? "Vanilla" : inst->loader;
        const std::string dst_ldr = new_ldr.toStdString();
        if (cur_ldr != dst_ldr) {
            const bool old_modded = (cur_ldr != "Vanilla");
            const bool new_modded = (dst_ldr != "Vanilla");

            if (old_modded && new_modded) {
                error_banner_ = QStringLiteral(
                    "Cannot switch directly between mod loaders. Revert to Vanilla first (this clears installed mods).");
                emit stateChanged();
                return;
            }
            if (old_modded && !new_modded) {
                if (!cfg.value("confirmClearMods", false).toBool()) {
                    error_banner_ = QStringLiteral(
                        "Reverting a modded instance back to Vanilla requires confirming mod deletion.");
                    emit stateChanged();
                    return;
                }
                std::error_code ec;
                auto mods_dir = instances_.InstanceGameDir(*inst) / "mods";
                if (std::filesystem::exists(mods_dir, ec) && std::filesystem::is_directory(mods_dir, ec)) {
                    for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
                        std::error_code rm_ec;
                        std::filesystem::remove_all(entry.path(), rm_ec);
                        if (!rm_ec) ++removed_mod_count;
                    }
                }
                mods_cleared = true;
                inst->loader = "Vanilla";
                inst->loader_version.clear();
                AppendLog("[BLAZE] Reverted '" + inst->name + "' from " + cur_ldr +
                          " to Vanilla and removed " + std::to_string(removed_mod_count) + " item(s) from mods/.");
            } else {
                // Vanilla -> Fabric / Quilt
                inst->loader = dst_ldr;
                inst->loader_version.clear();
            }
        }
    }
    if (!modpack_locked && cfg.contains("loaderVersion") && !mods_cleared) {
        inst->loader_version = cfg.value("loaderVersion").toString().trimmed().toStdString();
    }

    inst->min_ram_mb = std::clamp(cfg.value("minRamMb", inst->min_ram_mb).toInt(), 256, 32768);
    inst->ram_mb = std::clamp(cfg.value("ramMb", inst->ram_mb).toInt(), 1024, 32768);
    if (inst->min_ram_mb > inst->ram_mb) inst->min_ram_mb = inst->ram_mb;

    inst->java_path_override = cfg.value("javaPathOverride").toString().trimmed().toStdString();
    inst->extra_jvm_args = cfg.value("extraJvmArgs").toString().trimmed().toStdString();
    if (cfg.contains("customWindowSize")) inst->custom_window_size = cfg.value("customWindowSize").toBool();
    if (cfg.contains("windowWidth")) inst->window_width = std::clamp(cfg.value("windowWidth", inst->window_width).toInt(), 320, 7680);
    if (cfg.contains("windowHeight")) inst->window_height = std::clamp(cfg.value("windowHeight", inst->window_height).toInt(), 240, 4320);
    if (cfg.contains("fullscreen")) inst->fullscreen = cfg.value("fullscreen").toBool();
    if (cfg.contains("snapshotAutoMode")) {
        std::string sm = ToLowerAscii(cfg.value("snapshotAutoMode").toString().trimmed().toStdString());
        inst->snapshot_auto_mode = (sm == "always" || sm == "never") ? sm : "inherit";
    }
    if (cfg.contains("snapshotMaxAutoOverride")) {
        inst->snapshot_max_auto_override = std::clamp(cfg.value("snapshotMaxAutoOverride", 0).toInt(), 0, 100);
    }
    if (cfg.contains("snapshotBackupJarsMode")) {
        std::string jm = ToLowerAscii(cfg.value("snapshotBackupJarsMode").toString().trimmed().toStdString());
        inst->snapshot_backup_jars_mode = (jm == "always" || jm == "never") ? jm : "inherit";
    }
    if (cfg.contains("snapshotIgnoreMode")) {
        std::string im = ToLowerAscii(cfg.value("snapshotIgnoreMode").toString().trimmed().toStdString());
        inst->snapshot_ignore_mode = (im == "extend" || im == "custom") ? im : "inherit";
    }
    if (cfg.contains("snapshotIgnorePatterns")) {
        inst->snapshot_ignore_patterns = cfg.value("snapshotIgnorePatterns").toString().toStdString();
    }
    inst->pre_launch_cmd = cfg.value("preLaunchCmd").toString().trimmed().toStdString();
    inst->wrapper_cmd = cfg.value("wrapperCmd").toString().trimmed().toStdString();
    inst->post_exit_cmd = cfg.value("postExitCmd").toString().trimmed().toStdString();
    inst->enable_jdwp_debug = cfg.value("enableJdwpDebug", false).toBool();
    inst->jdwp_port = std::clamp(cfg.value("jdwpPort", 5005).toInt(), 1024, 65535);
    inst->verbose_logging = cfg.value("verboseLogging", false).toBool();

    QString requested_group = cfg.value("group").toString().trimmed();
    if (!requested_group.isEmpty()) {
        instances_.SetInstanceGroup(inst->id, requested_group.toStdString());
    } else {
        instances_.Save();
    }
    AppendLog("[BLAZE] Saved instance settings for '" + inst->name + "' (" + inst->loader + " " + inst->mc_version + ")");
    if (mods_cleared) {
        notice_banner_ = QString("Reverted '%1' from %2 to Vanilla and deleted %3 mod(s).")
                             .arg(QString::fromStdString(inst->name), old_loader_q)
                             .arg(removed_mod_count);
        LoadTrackedContentFast();
        mods::ModPlatform::SaveContentManifest(instances_.InstanceGameDir(*inst), tracked_content_);
        emit contentChanged();
        emit modsChanged();
        refreshInstanceFiles();
    } else {
        notice_banner_ = QString::fromStdString("Saved settings for '" + inst->name + "'.");
        SyncInstalledContentAsync();
    }
    emit stateChanged();
}

namespace {

QImage CropImageNormalized(const QImage& src, double norm_x, double norm_y, double norm_w, double norm_h) {
    if (src.isNull() || src.width() <= 0 || src.height() <= 0) return {};
    const int iw = src.width();
    const int ih = src.height();
    const double nx = std::clamp(norm_x, 0.0, 0.99);
    const double ny = std::clamp(norm_y, 0.0, 0.99);
    const double nw = std::clamp(norm_w, 0.01, 1.0 - nx);
    const double nh = std::clamp(norm_h, 0.01, 1.0 - ny);
    const int cx = std::clamp(static_cast<int>(std::lround(nx * iw)), 0, std::max(0, iw - 1));
    const int cy = std::clamp(static_cast<int>(std::lround(ny * ih)), 0, std::max(0, ih - 1));
    const int cw = std::clamp(static_cast<int>(std::lround(nw * iw)), 1, iw - cx);
    const int ch = std::clamp(static_cast<int>(std::lround(nh * ih)), 1, ih - cy);
    return src.copy(cx, cy, cw, ch);
}

} // namespace

QString BlazeBackend::prepareCropPreviewUrl(const QString& fileUrlOrPath) {
    if (fileUrlOrPath.trimmed().isEmpty()) return {};
    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));

    // Fast path: Qt natively decodes PNG/JPG/BMP/GIF directly
    QImage direct(local_str);
    if (!direct.isNull()) {
        return QUrl::fromLocalFile(local_str).toString();
    }

    // Fallback: decode WebP / HEIF / other Windows WIC formats to a temporary preview PNG
    QImage decoded = LoadImageAnyFormat(src);
    if (decoded.isNull()) return {};

    auto cache_dir = paths::DataDir() / "cache";
    std::error_code ec;
    std::filesystem::create_directories(cache_dir, ec);
    for (const auto& e : std::filesystem::directory_iterator(cache_dir, ec)) {
        auto fn = e.path().filename().string();
        if (fn.rfind("crop_preview_", 0) == 0) {
            std::filesystem::remove(e.path(), ec);
        }
    }
    auto stamp = std::chrono::duration_cast<std::chrono::milliseconds>(
                     std::chrono::system_clock::now().time_since_epoch()).count();
    auto preview_png = cache_dir / ("crop_preview_" + std::to_string(stamp) + ".png");
    if (!decoded.save(QString::fromStdString(preview_png.string()), "PNG")) return {};
    return QUrl::fromLocalFile(QString::fromStdString(preview_png.string())).toString();
}

void BlazeBackend::setInstanceIcon(const QString& fileUrlOrPath) {
    if (fileUrlOrPath.trimmed().isEmpty()) {
        setInstanceIconCropped(QString(), 0.0, 0.0, 1.0, 1.0);
    } else {
        setInstanceIconCropped(fileUrlOrPath, 0.0, 0.0, 1.0, 1.0);
    }
}

void BlazeBackend::setInstanceIconCropped(const QString& fileUrlOrPath,
                                          double normX,
                                          double normY,
                                          double normW,
                                          double normH) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    auto icons_dir = paths::DataDir() / "icons";
    std::error_code ec;
    std::filesystem::create_directories(icons_dir, ec);

    if (fileUrlOrPath.trimmed().isEmpty()) {
        if (!inst->icon_path.empty()) std::filesystem::remove(inst->icon_path, ec);
        std::filesystem::remove(icons_dir / (inst->id + ".ico"), ec);
        inst->icon_path.clear();
        instances_.Save();
        notice_banner_ = QStringLiteral("Reset instance icon to default Minecraft logo.");
        emit stateChanged();
        return;
    }

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));
    QImage img = LoadImageAnyFormat(src);
    if (img.isNull()) {
        error_banner_ = QStringLiteral("Could not decode selected icon image.");
        emit stateChanged();
        return;
    }

    QImage cropped = CropImageNormalized(img, normX, normY, normW, normH);
    if (cropped.isNull()) cropped = img;
    QImage scaled = (cropped.width() > 256 || cropped.height() > 256)
                        ? cropped.scaled(256, 256, Qt::KeepAspectRatio, Qt::SmoothTransformation)
                        : cropped;
    auto stamp = std::chrono::duration_cast<std::chrono::milliseconds>(
                     std::chrono::system_clock::now().time_since_epoch()).count();
    auto dst_png = icons_dir / (inst->id + "_icon_" + std::to_string(stamp) + ".png");
    if (!scaled.save(QString::fromStdString(dst_png.string()), "PNG")) {
        error_banner_ = QStringLiteral("Failed to write instance icon PNG.");
        emit stateChanged();
        return;
    }
    if (!inst->icon_path.empty() && inst->icon_path != dst_png.string()) {
        std::filesystem::remove(inst->icon_path, ec);
    }
    inst->icon_path = dst_png.string();
    WriteMultiSizeIcoFromImage(scaled, icons_dir / (inst->id + ".ico"));
    instances_.Save();
    notice_banner_ = QStringLiteral("Updated instance icon.");
    emit stateChanged();
}

void BlazeBackend::setInstanceBanner(const QString& fileUrlOrPath) {
    if (fileUrlOrPath.trimmed().isEmpty()) {
        setInstanceBannerCropped(QString(), 0.0, 0.0, 1.0, 1.0);
    } else {
        setInstanceBannerCropped(fileUrlOrPath, 0.0, 0.0, 1.0, 1.0);
    }
}

void BlazeBackend::setInstanceBannerCropped(const QString& fileUrlOrPath,
                                            double normX,
                                            double normY,
                                            double normW,
                                            double normH) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    auto icons_dir = paths::DataDir() / "icons";
    std::error_code ec;
    std::filesystem::create_directories(icons_dir, ec);

    if (fileUrlOrPath.trimmed().isEmpty()) {
        if (!inst->banner_path.empty()) std::filesystem::remove(inst->banner_path, ec);
        inst->banner_path.clear();
        instances_.Save();
        notice_banner_ = QStringLiteral("Reset instance banner to default Blaze horizon.");
        emit stateChanged();
        return;
    }

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));
    QImage img = LoadImageAnyFormat(src);
    if (img.isNull()) {
        error_banner_ = QStringLiteral("Could not decode selected banner image.");
        emit stateChanged();
        return;
    }

    QImage cropped = CropImageNormalized(img, normX, normY, normW, normH);
    if (cropped.isNull()) cropped = img;
    if (cropped.width() > 1600) {
        cropped = cropped.scaledToWidth(1600, Qt::SmoothTransformation);
    }
    auto stamp = std::chrono::duration_cast<std::chrono::milliseconds>(
                     std::chrono::system_clock::now().time_since_epoch()).count();
    auto dst_png = icons_dir / (inst->id + "_banner_" + std::to_string(stamp) + ".png");
    if (!cropped.save(QString::fromStdString(dst_png.string()), "PNG")) {
        error_banner_ = QStringLiteral("Failed to save instance banner image.");
        emit stateChanged();
        return;
    }
    if (!inst->banner_path.empty() && inst->banner_path != dst_png.string()) {
        std::filesystem::remove(inst->banner_path, ec);
    }
    inst->banner_path = dst_png.string();
    instances_.Save();
    notice_banner_ = QStringLiteral("Updated custom instance banner.");
    emit stateChanged();
}

void BlazeBackend::exportInstanceToFile(const QString& destFileUrlOrPath, bool includeSaves) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || destFileUrlOrPath.trimmed().isEmpty()) return;

    QUrl qurl(destFileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : destFileUrlOrPath;
    if (!local_str.endsWith(".zip", Qt::CaseInsensitive)) {
        local_str += ".zip";
    }
    std::filesystem::path dst(paths::Utf8ToWide(local_str.toStdString()));

    std::string err;
    if (instances::InstanceContent::ExportInstanceZip(
            *inst, instances_.InstanceGameDir(*inst), dst, includeSaves, err)) {
        AppendLog("[BLAZE] Exported instance '" + inst->name + "' to " + dst.string());
        notice_banner_ = QString::fromStdString("Exported instance to " + dst.filename().string());
    } else {
        AppendLog("[ERROR] Export failed: " + err);
        error_banner_ = QString::fromStdString(err);
    }
    emit stateChanged();
}

void BlazeBackend::StartLaunchWorkflow(const std::string& instance_id,
                                       const std::string& quick_play_world,
                                       bool launch_after,
                                       const std::string& quick_play_multiplayer) {
    if (is_busy_) return;

    auto* inst_ptr = instances_.FindById(instance_id);
    if (!inst_ptr) {
        error_banner_ = QStringLiteral("Select or create an instance first.");
        emit stateChanged();
        return;
    }

    if (launch_after && IsInstanceRunning(instance_id)) {
        notice_banner_ = QString::fromStdString("'" + inst_ptr->name + "' is already running.");
        emit stateChanged();
        return;
    }

    auth::Account acc_copy;
    if (launch_after) {
        auto* acc_ptr = accounts_.ActiveAccount();
        if (!acc_ptr) {
            emit requestAuthModal();
            return;
        }
#if !defined(BLAZE_DEV_OFFLINE) || !BLAZE_DEV_OFFLINE
        if (!acc_ptr->is_microsoft) {
            error_banner_ = QStringLiteral("Sign in with a Microsoft account owning Minecraft: Java Edition to play.");
            emit stateChanged();
            emit requestAuthModal();
            return;
        }
#endif
        acc_copy = *acc_ptr;
    }

    if (launch_thread_.joinable()) launch_thread_.join();

    instances::Instance inst_copy = *inst_ptr;
    const auto launch_game_dir = instances_.InstanceGameDir(inst_copy);
    const std::string launch_gh_token = github_account_.access_token;
    const std::string launch_cf_key = instances_.Config().EffectiveCfApiKey();
    std::string client_id = instances_.Config().EffectiveMsClientId();
    std::string custom_java = instances_.Config().custom_java_path;
    auto runtimes_copy = java_runtimes_;
    mojang::VersionManifest manifest_copy = manifest_;

    is_busy_ = true;
    launching_instance_id_ = QString::fromStdString(inst_copy.id);
    error_banner_.clear();
    notice_banner_.clear();
    progress_pct_ = 2;
    status_text_ = QString::fromStdString("Preparing " + inst_copy.name + " (" + inst_copy.mc_version + ")...");
    cancel_download_.store(false);
    UpdateDiscordPresence();
    emit stateChanged();
    emit launchProgressChanged();

    AppendLog("[BLAZE] Preparing resources for '" + inst_copy.name + "' (Minecraft " + inst_copy.mc_version + ")" +
              (!quick_play_world.empty()
                   ? (" -> World: " + quick_play_world + "...")
                   : (!quick_play_multiplayer.empty() ? (" -> Server: " + quick_play_multiplayer + "...") : "...")),
              inst_copy.id);

    launch_thread_ = std::thread([this, inst_copy, launch_game_dir, launch_gh_token, launch_cf_key, acc_copy, client_id, custom_java, runtimes_copy, manifest_copy, quick_play_world, quick_play_multiplayer, launch_after]() mutable {
        auto last_status_emit = std::chrono::steady_clock::now() - std::chrono::seconds(1);
        int last_status_pct = -1;
        auto set_status = [this, &last_status_emit, &last_status_pct](const std::string& msg, int pct) {
            int clamped = std::clamp(pct, 0, 100);
            auto now = std::chrono::steady_clock::now();
            bool force_emit = (clamped <= 8 || clamped >= 96 || last_status_pct < 0 || clamped == 100);
            if (!force_emit &&
                std::chrono::duration_cast<std::chrono::milliseconds>(now - last_status_emit).count() < 75) {
                return;
            }
            last_status_emit = now;
            last_status_pct = clamped;
            QString qmsg = QString::fromStdString(msg);
            QMetaObject::invokeMethod(this, [this, qmsg, clamped]() {
                status_text_ = qmsg;
                progress_pct_ = clamped;
                emit launchProgressChanged();
            }, Qt::QueuedConnection);
        };

        auto fail = [this, iid = inst_copy.id](const std::string& err) {
            AppendLog("[ERROR] " + err, iid);
            QString qerr = QString::fromStdString(err);
            QMetaObject::invokeMethod(this, [this, qerr]() {
                is_busy_ = false;
                launching_instance_id_.clear();
                UpdateRunningStatusText();
                if (running_processes_.empty()) {
                    status_text_ = QStringLiteral("Launch failed");
                }
                error_banner_ = qerr;
                emit stateChanged();
                emit launchProgressChanged();
            }, Qt::QueuedConnection);
        };

        std::string err;

        // 1. Refresh Microsoft token if needed
        if (launch_after && acc_copy.is_microsoft) {
            if (!auth::MicrosoftAuth::EnsureFreshToken(
                    client_id, acc_copy, [&](const std::string& s) { set_status(s, 5); }, err)) {
                fail(err);
                return;
            }
            QMetaObject::invokeMethod(this, [this, acc_copy]() {
                accounts_.UpsertAccount(acc_copy, false);
            }, Qt::QueuedConnection);
        }

        // 2. Fetch or load Mojang version JSON
        set_status("Resolving Mojang metadata for " + inst_copy.mc_version + "...", 8);
        mojang::VersionDetails details;
        const auto* summary = manifest_copy.Find(inst_copy.mc_version);
        bool have_details = summary
                                ? mojang::ManifestService::FetchVersionDetails(*summary, details, err)
                                : mojang::ManifestService::LoadCachedVersionDetails(inst_copy.mc_version, details, err);
        if (!have_details) {
            fail("Could not load version metadata for " + inst_copy.mc_version + ": " + err);
            return;
        }

        // 2b. Merge Fabric, Quilt, Forge, or NeoForge loader profile if modded
        std::string resolved_ldr = inst_copy.loader_version;
        if (!inst_copy.loader.empty() && inst_copy.loader != "Vanilla") {
            set_status("Resolving " + inst_copy.loader + " loader for " + inst_copy.mc_version + "...", 10);
            if (!mojang::LoaderInstaller::ApplyLoaderProfile(
                    inst_copy.loader, inst_copy.mc_version, inst_copy.loader_version, details, resolved_ldr, err)) {
                fail(err);
                return;
            }
            AppendLog("[BLAZE] Applied " + inst_copy.loader + " loader (" + resolved_ldr + ") -> " + details.main_class);
            if (inst_copy.loader_version != resolved_ldr && !resolved_ldr.empty()) {
                inst_copy.loader_version = resolved_ldr;
                QMetaObject::invokeMethod(this, [this, id = inst_copy.id, resolved_ldr]() {
                    if (auto* ptr = instances_.FindById(id)) {
                        ptr->loader_version = resolved_ldr;
                        instances_.Save();
                    }
                }, Qt::QueuedConnection);
            }
        }

        // 3. Ensure compatible Java runtime exists (or auto-download Mojang's official managed JRE!)
        std::string effective_java = !inst_copy.java_path_override.empty() ? inst_copy.java_path_override : custom_java;
        auto matched_java = mojang::JavaFinder::SelectBest(runtimes_copy, details.java_major_version, effective_java);
        if (!matched_java) {
            AppendLog("[BLAZE] Minecraft " + details.id + " requires Java " +
                      std::to_string(details.java_major_version) + " (" + details.java_component +
                      "). Downloading official Mojang runtime...");
            std::filesystem::path downloaded_java;
            bool j_ok = mojang::GameDownloader::DownloadManagedJava(
                details.java_component,
                [&](const mojang::DownloadProgress& p) {
                    int scaled = 10 + static_cast<int>(p.percent * 0.30f);
                    std::string label = p.stage;
                    if (p.total_files > 1) {
                        label += " (" + std::to_string(p.completed_files) + "/" + std::to_string(p.total_files) + ")";
                    }
                    set_status(label, scaled);
                },
                cancel_download_,
                downloaded_java,
                err);
            if (!j_ok) {
                fail("Failed to install Java " + std::to_string(details.java_major_version) + ": " + err);
                return;
            }
            if (auto inspected = mojang::JavaFinder::InspectJava(downloaded_java)) {
                runtimes_copy.push_back(*inspected);
                matched_java = inspected;
                QMetaObject::invokeMethod(this, [this, rt = *inspected]() {
                    java_runtimes_.push_back(rt);
                    emit stateChanged();
                }, Qt::QueuedConnection);
            }
        }

        // 4. Verify & download client JAR, libraries, assets, and natives
        //    Normal launches use fast existence+size+stamp checks; Repair/Prepare (!launch_after) runs full SHA-1 verification.
        bool prepared = mojang::GameDownloader::PrepareVersion(
            details,
            [&](const mojang::DownloadProgress& p) {
                int scaled = 40 + static_cast<int>(p.percent * 0.42f);
                std::string label = p.stage;
                if (p.total_files > 1) {
                    label += " (" + std::to_string(p.completed_files) + "/" + std::to_string(p.total_files) + ")";
                }
                set_status(label, scaled);
            },
            cancel_download_,
            err,
            /*full_hash_verify=*/!launch_after);
        if (!prepared) {
            fail(err);
            return;
        }

        // 4b. Run Forge / NeoForge client installer processors (cached after first install)
        if (!inst_copy.loader.empty() &&
            (ToLowerAscii(inst_copy.loader) == "forge" || ToLowerAscii(inst_copy.loader) == "neoforge")) {
            std::filesystem::path proc_java = matched_java ? matched_java->executable : std::filesystem::path{};
            std::error_code jec;
            if (proc_java.filename() == "javaw.exe") {
                auto console_j = proc_java.parent_path() / "java.exe";
                if (std::filesystem::exists(console_j, jec)) proc_java = console_j;
            }
            if (proc_java.empty() || !std::filesystem::exists(proc_java, jec)) {
                fail("Compatible Java executable not found to run " + inst_copy.loader + " installer processors.");
                return;
            }
            bool proc_ok = mojang::LoaderInstaller::RunPostDownloadProcessors(
                inst_copy.loader,
                inst_copy.mc_version,
                resolved_ldr,
                details,
                proc_java,
                [&](const std::string& st, int pct) {
                    int scaled = 82 + static_cast<int>(pct * 0.13f);
                    set_status(st, scaled);
                },
                [this](const std::string& line) { AppendLog(line); },
                cancel_download_,
                err);
            if (!proc_ok) {
                fail(err);
                return;
            }
        }

        if (!launch_after) {
            AppendLog("[BLAZE] Verified and prepared all files for Minecraft " + details.id + ".", inst_copy.id);
            QMetaObject::invokeMethod(this, [this, ver = details.id]() {
                is_busy_ = false;
                launching_instance_id_.clear();
                UpdateRunningStatusText();
                notice_banner_ = QString::fromStdString("Prepared all game files and Java runtime for Minecraft " + ver + ".");
                emit stateChanged();
                emit launchProgressChanged();
            }, Qt::QueuedConnection);
            return;
        }

        // 5. Pre-launch command hook, optional wrapper command, and start Minecraft
        const auto& global_cfg = instances_.Config();
        const std::string effective_pre_cmd = !inst_copy.pre_launch_cmd.empty()
                                                  ? inst_copy.pre_launch_cmd
                                                  : global_cfg.default_pre_launch_cmd;
        const std::string effective_wrapper_cmd = !inst_copy.wrapper_cmd.empty()
                                                      ? inst_copy.wrapper_cmd
                                                      : global_cfg.default_wrapper_cmd;
        const std::string effective_post_cmd = !inst_copy.post_exit_cmd.empty()
                                                   ? inst_copy.post_exit_cmd
                                                   : global_cfg.default_post_exit_cmd;

        if (!effective_pre_cmd.empty()) {
            set_status("Running pre-launch command...", 96);
            AppendLog("[PRE-LAUNCH] " + effective_pre_cmd, inst_copy.id);
            int hook_code = 0;
            if (!proc::RunShellCommand(
                    effective_pre_cmd,
                    instances_.InstanceGameDir(inst_copy),
                    [this, iid = inst_copy.id](const std::string& l) { AppendLog("[PRE] " + l, iid); },
                    hook_code)) {
                fail("Pre-launch command failed with exit code " + std::to_string(hook_code));
                return;
            }
        }

        // Pre-launch Auto-Sync from GitHub Origin (when enabled on this instance)
        if (launch_after && !inst_copy.sync_origin_url.empty() && inst_copy.sync_auto_enabled && !cancel_download_.load()) {
            const bool full_mode = (inst_copy.sync_mode == "full");
            set_status("Checking remote sync origin for updates...", 94);
            auto chk = instances::GitHubSyncManager::CheckOriginUpdate(
                inst_copy.sync_origin_url, inst_copy.sync_origin_branch,
                inst_copy.sync_last_manifest_hash, launch_gh_token, full_mode);
            if (chk.ok && chk.has_manifest && chk.has_update) {
                AppendLog("[SYNC] Remote origin update found — auto-syncing before launch...", inst_copy.id);
                set_status("Auto-syncing from GitHub origin...", 95);
                TryAutoSnapshot(inst_copy, "Auto-Snapshot before Origin Sync", "auto_update");
                auto pull = instances::GitHubSyncManager::PullFromOrigin(
                    inst_copy, launch_game_dir, inst_copy.sync_origin_url, inst_copy.sync_origin_branch,
                    launch_gh_token, launch_cf_key, cancel_download_,
                    [&](const std::string& msg, int /*pct*/) { set_status(msg, 96); },
                    {}, false, full_mode);
                if (pull.ok) {
                    AppendLog("[SYNC] Auto-synced from origin (+" + std::to_string(pull.mods_added_or_updated) +
                              " mods, -" + std::to_string(pull.mods_removed) + " removed, +" +
                              std::to_string(pull.resourcepacks_added) + " resource packs, +" +
                              std::to_string(pull.shaderpacks_added) + " shaders; local configs kept).", inst_copy.id);
                    const std::string new_hash = pull.manifest_hash;
                    const std::string iid = inst_copy.id;
                    QMetaObject::invokeMethod(this, [this, iid, new_hash]() {
                        if (auto* inst = instances_.FindById(iid)) {
                            inst->sync_last_manifest_hash = new_hash;
                            instances_.Save();
                        }
                        sync_updates_.erase(iid);
                        local_sync_changes_by_id_[iid] = false;
                        if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == iid) {
                            LoadTrackedContentFast();
                            emit contentChanged();
                        }
                        emit stateChanged();
                        emit githubSyncChanged();
                    }, Qt::QueuedConnection);
                } else {
                    AppendLog("[SYNC WARN] Pre-launch auto-sync failed: " + pull.error, inst_copy.id);
                }
            }
        }

        set_status("Starting Minecraft " + details.id + "...", 98);
        instances::LaunchCommand cmd;
        if (!instances_.BuildLaunchCommand(inst_copy, details, acc_copy, runtimes_copy, cmd, err, quick_play_world, quick_play_multiplayer)) {
            fail(err);
            return;
        }

        std::filesystem::path launch_exe = cmd.java_exe;
        std::vector<std::string> launch_args = cmd.args;
        if (!effective_wrapper_cmd.empty()) {
            std::stringstream wss(effective_wrapper_cmd);
            std::vector<std::string> wtokens;
            std::string wt;
            while (wss >> wt) wtokens.push_back(wt);
            if (!wtokens.empty()) {
                launch_exe = std::filesystem::path(wtokens.front());
                std::vector<std::string> combined(wtokens.begin() + 1, wtokens.end());
                combined.push_back(cmd.java_exe.string());
                combined.insert(combined.end(), cmd.args.begin(), cmd.args.end());
                launch_args = std::move(combined);
                AppendLog("[WRAPPER] Using wrapper command: " + effective_wrapper_cmd, inst_copy.id);
            }
        }

        AppendLog("[BLAZE] Java: " + cmd.java_exe.string(), inst_copy.id);
        AppendLog("[BLAZE] Game Dir: " + cmd.game_dir.string(), inst_copy.id);
        AppendLog("[BLAZE] Main Class: " + details.main_class + " (RAM: " + std::to_string(inst_copy.ram_mb) + " MB)", inst_copy.id);
        if (inst_copy.enable_jdwp_debug) {
            AppendLog("[DEBUG] JDWP Remote Debugger listening on port " + std::to_string(inst_copy.jdwp_port), inst_copy.id);
        }

        auto last_err_line = std::make_shared<std::string>();
        auto last_err_mtx = std::make_shared<std::mutex>();
        auto launch_started_at = std::chrono::steady_clock::now();
        auto runner = std::make_shared<proc::ProcessRunner>();

        // Register runner on UI thread before spawning so live logs & status track this instance cleanly
        QMetaObject::invokeMethod(this, [this, inst_id = inst_copy.id, runner]() {
            live_instance_logs_[inst_id].clear();
            running_processes_[inst_id] = runner;
        }, Qt::BlockingQueuedConnection);

        bool started = runner->Start(
            launch_exe,
            launch_args,
            cmd.game_dir,
            [this, iid = inst_copy.id, iname = inst_copy.name, last_err_line, last_err_mtx](const std::string& line) {
                if (line.find("Error") != std::string::npos ||
                    line.find("Exception") != std::string::npos ||
                    line.find("FATAL") != std::string::npos) {
                    std::lock_guard<std::mutex> lk(*last_err_mtx);
                    *last_err_line = line;
                }
                AppendLog("[" + iname + "] " + line, iid);
            },
            [this, inst_id = inst_copy.id, inst_name = inst_copy.name, post_cmd = effective_post_cmd, gdir = cmd.game_dir, runner, last_err_line, last_err_mtx, launch_started_at, quick_play_world, quick_play_multiplayer](int exit_code) {
                int64_t session_secs = std::max<int64_t>(1, std::chrono::duration_cast<std::chrono::seconds>(
                    std::chrono::steady_clock::now() - launch_started_at).count());
                AppendLog("[BLAZE] '" + inst_name + "' exited with code " + std::to_string(exit_code), inst_id);
                if (!post_cmd.empty()) {
                    AppendLog("[POST-EXIT] " + post_cmd, inst_id);
                    int post_code = 0;
                    proc::RunShellCommand(
                        post_cmd, gdir, [this, inst_id](const std::string& l) { AppendLog("[POST] " + l, inst_id); }, post_code);
                }
                std::string captured;
                {
                    std::lock_guard<std::mutex> lk(*last_err_mtx);
                    captured = *last_err_line;
                }
                QMetaObject::invokeMethod(this, [this, inst_id, inst_name, runner, session_secs, exit_code, captured, quick_play_world, quick_play_multiplayer]() {
                    auto it = running_processes_.find(inst_id);
                    if (it != running_processes_.end() && it->second == runner) {
                        running_processes_.erase(it);
                    }
                    if (blaze_bar_visible_ && (running_processes_.empty() || active_bar_instance_id_ == inst_id)) {
                        HideBlazeBarInternal(false);
                    }
                    instances_.AddPlayTime(inst_id, session_secs);
                    if (!quick_play_multiplayer.empty()) {
                        RecordQuickPlayServerStats(inst_id, quick_play_multiplayer, session_secs);
                        refreshWorlds();
                    } else if (!quick_play_world.empty()) {
                        refreshWorlds();
                    }
                    UpdateRunningStatusText();
                    if (exit_code != 0) {
                        if (running_processes_.empty() && !is_busy_) {
                            status_text_ = QString("Game closed (exit code %1)").arg(exit_code);
                        }
                        error_banner_ = captured.empty()
                                            ? QString("'%1' exited with code %2. Open the Logs tab for details.")
                                                  .arg(QString::fromStdString(inst_name)).arg(exit_code)
                                            : QString("'%1' exited (%2): %3")
                                                  .arg(QString::fromStdString(inst_name)).arg(exit_code).arg(QString::fromStdString(captured));
                    }
                    refreshWorlds();
                    refreshInstanceFiles();
                    refreshInstanceLogs();
                    refreshInstanceScreenshots();
                    refreshInstanceSchematics();
                    emit stateChanged();
                    emit launchProgressChanged();
                    if (exit_code != 0 && selectedId().toStdString() == inst_id) {
                        analyzeLatestInstanceCrash(exit_code);
                    }
                    if (instances_.Config().refocus_on_exit) {
                        emit requestRefocusWindow();
                    }
                    if (exit_code != 0 && instances_.Config().auto_open_logs_on_crash) {
                        emit requestOpenConsoleTab();
                    }
                }, Qt::QueuedConnection);
            },
            err);

        if (!started) {
            QMetaObject::invokeMethod(this, [this, inst_id = inst_copy.id, runner]() {
                auto it = running_processes_.find(inst_id);
                if (it != running_processes_.end() && it->second == runner) {
                    running_processes_.erase(it);
                }
            }, Qt::BlockingQueuedConnection);
            fail(err);
            return;
        }

        QMetaObject::invokeMethod(this, [this, inst_id = inst_copy.id]() {
            is_busy_ = false;
            launching_instance_id_.clear();
            UpdateRunningStatusText();
            instances_.TouchLastPlayed(inst_id);
            refreshInstanceLogs();
            emit stateChanged();
            emit launchProgressChanged();
            if (instances_.Config().on_launch_behavior == "minimize") {
                emit requestMinimizeWindow();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::startMicrosoftBrowserLogin() {
    if (auth_in_progress_) return;
    if (auth_thread_.joinable()) auth_thread_.join();

    std::string client_id = instances_.Config().EffectiveMsClientId();
    cancel_auth_.store(false);
    auth_in_progress_ = true;
    auth_error_.clear();
    auth_user_code_.clear();
    auth_status_ = QStringLiteral("Starting local PKCE browser sign-in...");
    emit authChanged();

    auth_thread_ = std::thread([this, client_id]() {
        auth::Account account;
        std::string err;
        bool ok = auth::MicrosoftAuth::LoginWithBrowserPkce(
            client_id,
            cancel_auth_,
            [](const std::string& url) { proc::OpenUrlInBrowser(url); },
            [this](const std::string& st) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst]() {
                    auth_status_ = qst;
                    emit authChanged();
                }, Qt::QueuedConnection);
            },
            account,
            err);

        QMetaObject::invokeMethod(this, [this, ok, account, err]() {
            auth_in_progress_ = false;
            if (ok) {
                accounts_.UpsertAccount(account, true);
                auth_status_.clear();
                auth_error_.clear();
                AppendLog("[BLAZE] Signed in via OAuth2 PKCE as: " + account.username);
                RefreshSkinPreview();
                emit authChanged();
                emit stateChanged();
                emit authSucceeded();
            } else {
                auth_error_ = QString::fromStdString(err);
                auth_status_.clear();
                AppendLog("[AUTH] " + err);
                emit authChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::startMicrosoftLogin() {
    if (auth_in_progress_) return;
    if (auth_thread_.joinable()) auth_thread_.join();

    std::string client_id = instances_.Config().EffectiveMsClientId();
    cancel_auth_.store(false);
    auth_in_progress_ = true;
    auth_error_.clear();
    auth_user_code_.clear();
    auth_status_ = QStringLiteral("Contacting Microsoft OAuth...");
    emit authChanged();

    auth_thread_ = std::thread([this, client_id]() {
        auth::DeviceCodeSession session;
        std::string err;
        if (!auth::MicrosoftAuth::RequestDeviceCode(client_id, session, err)) {
            QMetaObject::invokeMethod(this, [this, err]() {
                auth_in_progress_ = false;
                auth_error_ = QString::fromStdString(err);
                auth_status_.clear();
                emit authChanged();
            }, Qt::QueuedConnection);
            return;
        }

        QMetaObject::invokeMethod(this, [this, session]() {
            auth_user_code_ = QString::fromStdString(session.user_code);
            auth_url_ = QString::fromStdString(session.verification_uri);
            auth_status_ = QStringLiteral("Browser opened. Enter the code below on Microsoft's page.");
            emit authChanged();
            proc::OpenUrlInBrowser(session.verification_uri);
        }, Qt::QueuedConnection);

        auth::Account account;
        bool ok = auth::MicrosoftAuth::PollAndCompleteLogin(
            client_id,
            session,
            cancel_auth_,
            [this](const std::string& st) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst]() {
                    auth_status_ = qst;
                    emit authChanged();
                }, Qt::QueuedConnection);
            },
            account,
            err);

        QMetaObject::invokeMethod(this, [this, ok, account, err]() {
            auth_in_progress_ = false;
            if (ok) {
                accounts_.UpsertAccount(account, true);
                auth_user_code_.clear();
                auth_status_.clear();
                auth_error_.clear();
                AppendLog("[BLAZE] Signed in as Microsoft account: " + account.username);
                RefreshSkinPreview();
                emit authChanged();
                emit stateChanged();
                emit authSucceeded();
            } else {
                auth_error_ = QString::fromStdString(err);
                auth_status_.clear();
                AppendLog("[AUTH] " + err);
                emit authChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::cancelMicrosoftLogin() {
    cancel_auth_.store(true);
}

bool BlazeBackend::devOfflineEnabled() const {
#if defined(BLAZE_DEV_OFFLINE) && BLAZE_DEV_OFFLINE
    return true;
#else
    return false;
#endif
}

void BlazeBackend::addOfflineAccount(const QString& username) {
#if defined(BLAZE_DEV_OFFLINE) && BLAZE_DEV_OFFLINE
    auto acc = auth::MicrosoftAuth::CreateDevOfflineAccount(username.trimmed().toStdString());
    accounts_.UpsertAccount(acc, true);
    auth_error_.clear();
    AppendLog("[BLAZE] Added Dev Offline Profile: " + acc.username + " (" + acc.uuid + ")");
    RefreshSkinPreview();
    emit authChanged();
    emit stateChanged();
    emit authSucceeded();
#else
    (void)username;
    auth_error_ = QStringLiteral("Offline profiles are disabled in release builds. Sign in with a Microsoft account.");
    emit authChanged();
#endif
}

void BlazeBackend::selectAccount(const QString& id) {
    if (!devOfflineEnabled()) {
        bool valid_ms = false;
        const std::string target = id.toStdString();
        for (const auto& acc : accounts_.Accounts()) {
            if (acc.id == target && acc.is_microsoft) {
                valid_ms = true;
                break;
            }
        }
        if (!valid_ms) return;
    }
    cape_debounce_timer_.stop();
    has_pending_cape_ = false;
    pending_cape_id_.clear();
    accounts_.SetActiveAccountId(id.toStdString());
    RefreshSkinPreview();
    emit stateChanged();
}

void BlazeBackend::removeAccount(const QString& id) {
    cape_debounce_timer_.stop();
    has_pending_cape_ = false;
    pending_cape_id_.clear();
    accounts_.RemoveAccount(id.toStdString());
    RefreshSkinPreview();
    emit stateChanged();
}

void BlazeBackend::copyToClipboard(const QString& text) {
    if (auto* cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
}

void BlazeBackend::uploadAndEquipSkin(const QString& fileUrlOrPath, bool slim) {
    if (skins_busy_ || fileUrlOrPath.trimmed().isEmpty()) return;
    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));

    auth::WardrobeSkin added;
    std::string add_err;
    if (!auth::SkinCapeService::AddLocalSkinToWardrobe(src, "", slim, added, add_err)) {
        error_banner_ = QString::fromStdString(add_err);
        emit stateChanged();
        return;
    }
    emit skinsChanged();
    equipWardrobeSkin(QString::fromStdString(added.png_path), slim);
}

void BlazeBackend::importSkinFromUsername(const QString& mcUsername) {
    if (skins_busy_ || mcUsername.trimmed().isEmpty()) return;
    if (skins_thread_.joinable()) skins_thread_.join();

    skins_busy_ = true;
    emit skinsChanged();
    std::string uname = mcUsername.trimmed().toStdString();

    skins_thread_ = std::thread([this, uname]() {
        auth::WardrobeSkin imported;
        std::string err;
        bool ok = auth::SkinCapeService::ImportSkinByUsername(uname, imported, err);

        QMetaObject::invokeMethod(this, [this, ok, imported, err]() {
            skins_busy_ = false;
            if (ok) {
                notice_banner_ = QString::fromStdString("Imported skin for '" + imported.name + "' into Wardrobe.");
                AppendLog("[SKINS] Imported skin from Mojang player: " + imported.name);
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit skinsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::equipWardrobeSkin(const QString& pngPath, bool slim) {
    if (skins_busy_ || pngPath.trimmed().isEmpty()) return;
    auto* active = accounts_.ActiveAccount();
    if (!active) {
        emit requestAuthModal();
        return;
    }

    if (skins_thread_.joinable()) skins_thread_.join();
    skins_busy_ = true;
    emit skinsChanged();

    auth::Account acc_copy = *active;
    std::string client_id = instances_.Config().EffectiveMsClientId();
    std::filesystem::path p(paths::Utf8ToWide(pngPath.toStdString()));

    skins_thread_ = std::thread([this, p, slim, client_id, acc_copy]() mutable {
        std::string err;
        bool ok = auth::SkinCapeService::EquipSkinFromFile(p, slim, client_id, acc_copy, err);

        QMetaObject::invokeMethod(this, [this, ok, acc_copy, err]() {
            skins_busy_ = false;
            if (ok) {
                accounts_.UpsertAccount(acc_copy, true);
                RefreshSkinPreview();
                notice_banner_ = acc_copy.is_microsoft
                                     ? QStringLiteral("Uploaded and equipped skin on your Microsoft Minecraft profile!")
                                     : QStringLiteral("Equipped skin on your active profile!");
                AppendLog("[SKINS] Equipped skin for " + acc_copy.username);
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[SKINS ERROR] " + err);
            }
            emit skinsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::equipPresetSkin(const QString& presetId) {
    if (skins_busy_ || presetId.trimmed().isEmpty()) return;
    QString pid = presetId.trimmed().toLower();
    bool slim = (pid == "alex" || pid == "efe" || pid == "makena" || pid == "noor");

    QImage img = BuildPresetSkinImage(pid);
    auto dst = paths::SkinsCacheDir() / ("preset_" + pid.toStdString() + ".png");
    std::error_code ec;
    std::filesystem::create_directories(dst.parent_path(), ec);
    std::filesystem::remove(dst, ec);
    QString qdst = QString::fromStdString(dst.string());
    if (!img.save(qdst, "PNG")) {
        error_banner_ = QStringLiteral("Could not write preset skin PNG.");
        emit stateChanged();
        return;
    }
    equipWardrobeSkin(qdst, slim);
}

void BlazeBackend::removeWardrobeSkin(const QString& skinId) {
    auto list = auth::SkinCapeService::LoadWardrobe();
    QString removed_path;
    for (const auto& s : list) {
        if (QString::fromStdString(s.id) == skinId) {
            removed_path = QString::fromStdString(s.png_path);
            break;
        }
    }
    QImage removed_img = removed_path.isEmpty() ? QImage() : LoadNormalizedSkinImage(removed_path);

    if (auth::SkinCapeService::RemoveFromWardrobe(skinId.toStdString())) {
        if (auto* acc = accounts_.ActiveAccount(); acc && !acc->is_microsoft && !acc->cached_skin_path.empty() && !removed_img.isNull()) {
            QImage cur_img = LoadNormalizedSkinImage(QString::fromStdString(acc->cached_skin_path));
            if (cur_img == removed_img) {
                std::error_code ec;
                std::filesystem::remove(acc->cached_skin_path, ec);
                auth::Account updated = *acc;
                updated.cached_skin_path.clear();
                updated.skin_slim = false;
                accounts_.UpsertAccount(updated, true);
            }
        }
        RefreshSkinPreview();
        emit stateChanged();
    }
}

void BlazeBackend::equipCape(const QString& capeId) {
    auto* active = accounts_.ActiveAccount();
    if (!active) {
        emit requestAuthModal();
        return;
    }
    if (!active->is_microsoft) {
        error_banner_ = QStringLiteral(
            "Official capes are tied to a Microsoft Minecraft: Java Edition account. Sign in with Microsoft to equip owned capes.");
        emit stateChanged();
        return;
    }

    const QString cid = capeId.trimmed();
    const std::string cid_std = cid.toStdString();

    // If user clicked back to the cape already active on Mojang, cancel any pending request (0 API calls!)
    if (cid_std == active->active_cape_id) {
        cape_debounce_timer_.stop();
        has_pending_cape_ = false;
        pending_cape_id_.clear();
        active_cape_path_ = QString::fromStdString(active->cached_cape_path);
        error_banner_.clear();
        emit skinsChanged();
        emit stateChanged();
        return;
    }

    // Instant local 3D preview + debounce the Mojang API PUT/DELETE so browsing capes never trips HTTP 429!
    pending_cape_id_ = cid;
    has_pending_cape_ = true;
    error_banner_.clear();
    if (cid_std.empty()) {
        active_cape_path_.clear();
    } else {
        QString next_path;
        for (const auto& c : active->capes) {
            if (c.id == cid_std) {
                next_path = QString::fromStdString(c.cached_path);
                break;
            }
        }
        active_cape_path_ = next_path;
    }

    cape_debounce_timer_.start(1100);
    emit skinsChanged();
    emit stateChanged();
}

void BlazeBackend::FlushPendingCapeEquip() {
    if (!has_pending_cape_) return;
    if (skins_busy_) {
        // An earlier skin/cape request is still in flight; retry shortly so the latest selection is never dropped.
        cape_debounce_timer_.start(350);
        return;
    }

    auto* active = accounts_.ActiveAccount();
    if (!active || !active->is_microsoft) {
        has_pending_cape_ = false;
        pending_cape_id_.clear();
        emit skinsChanged();
        emit stateChanged();
        return;
    }

    const std::string cid = pending_cape_id_.toStdString();
    if (cid == active->active_cape_id) {
        has_pending_cape_ = false;
        pending_cape_id_.clear();
        active_cape_path_ = QString::fromStdString(active->cached_cape_path);
        emit skinsChanged();
        emit stateChanged();
        return;
    }

    std::string cape_alias;
    for (const auto& c : active->capes) {
        if (c.id == cid) {
            cape_alias = c.alias;
            break;
        }
    }

    if (skins_thread_.joinable()) skins_thread_.join();
    skins_busy_ = true;
    emit skinsChanged();

    auth::Account acc_copy = *active;
    std::string client_id = instances_.Config().EffectiveMsClientId();

    skins_thread_ = std::thread([this, cid, cape_alias, client_id, acc_copy]() mutable {
        std::string err;
        bool ok = cid.empty()
                      ? auth::SkinCapeService::UnequipCape(client_id, acc_copy, err)
                      : auth::SkinCapeService::EquipOwnedCape(cid, client_id, acc_copy, err);

        QMetaObject::invokeMethod(this, [this, ok, cid, cape_alias, acc_copy, err]() {
            skins_busy_ = false;
            if (ok) {
                accounts_.UpsertAccount(acc_copy, true);
                if (has_pending_cape_ && pending_cape_id_.toStdString() == cid) {
                    has_pending_cape_ = false;
                    pending_cape_id_.clear();
                    RefreshSkinPreview(false);
                } else if (has_pending_cape_ && !cape_debounce_timer_.isActive()) {
                    cape_debounce_timer_.start(350);
                }
                notice_banner_ = cid.empty()
                                     ? QStringLiteral("Unequipped active cape.")
                                     : (cape_alias.empty()
                                            ? QStringLiteral("Equipped cape on your Minecraft profile!")
                                            : QString("Equipped %1 cape on your Minecraft profile!")
                                                  .arg(QString::fromStdString(cape_alias)));
                AppendLog(cid.empty() ? "[CAPES] Unequipped cape." : ("[CAPES] Equipped cape: " + (cape_alias.empty() ? cid : cape_alias)));
            } else {
                if (!cape_debounce_timer_.isActive()) {
                    has_pending_cape_ = false;
                    pending_cape_id_.clear();
                    RefreshSkinPreview(false);
                }
                error_banner_ = QString::fromStdString(err);
                AppendLog("[CAPES ERROR] " + err);
            }
            emit skinsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::refreshOwnedCapes() {
    if (skins_busy_) return;
    cape_debounce_timer_.stop();
    has_pending_cape_ = false;
    pending_cape_id_.clear();

    auto* active = accounts_.ActiveAccount();
    if (!active || !active->is_microsoft) {
        error_banner_ = QStringLiteral("Sign in with a Microsoft account to sync owned capes from Mojang.");
        emit stateChanged();
        return;
    }

    if (skins_thread_.joinable()) skins_thread_.join();
    skins_busy_ = true;
    emit skinsChanged();

    auth::Account acc_copy = *active;
    std::string client_id = instances_.Config().EffectiveMsClientId();

    skins_thread_ = std::thread([this, client_id, acc_copy]() mutable {
        std::string err;
        bool ok = auth::MicrosoftAuth::EnsureFreshToken(client_id, acc_copy, nullptr, err) &&
                  auth::MicrosoftAuth::RefreshMinecraftProfile(acc_copy, err);

        QMetaObject::invokeMethod(this, [this, ok, acc_copy, err]() {
            skins_busy_ = false;
            if (ok) {
                accounts_.UpsertAccount(acc_copy, true);
                RefreshSkinPreview(true);
                notice_banner_ = QString("Synced %1 owned cape(s) from Mojang.").arg(acc_copy.capes.size());
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit skinsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::searchMods(const QString& platform,
                              const QString& query,
                              const QString& projectType,
                              const QString& mcVersion,
                              const QString& loader,
                              const QString& sortBy,
                              int page,
                              const QStringList& categories,
                              const QString& environment) {
    PendingSearchReq req;
    req.platform = platform;
    req.query = query;
    req.project_type = projectType;
    req.mc_version = mcVersion;
    req.loader = loader;
    req.sort_by = sortBy;
    req.page = std::max(1, page);
    req.categories = categories;
    req.environment = environment;

    ++search_gen_;
    mods_page_ = req.page;
    mod_search_results_.clear();
    mods_error_.clear();

    if (search_in_flight_) {
        pending_search_ = std::move(req);
        has_pending_search_ = true;
        emit modsChanged();
        return;
    }

    StartSearchRequest(req);
}

void BlazeBackend::StartSearchRequest(const PendingSearchReq& req) {
    if (search_thread_.joinable()) search_thread_.join();

    search_in_flight_ = true;
    mod_search_results_.clear();
    mods_error_.clear();
    emit modsChanged();

    const uint64_t gen = search_gen_;
    std::string plat = req.platform.toStdString();
    std::string q = req.query.trimmed().toStdString();
    std::string pt = req.project_type.toStdString();
    std::string ver = req.mc_version.trimmed().toStdString();
    std::string ldr = req.loader.trimmed().toStdString();
    std::string sort_s = req.sort_by.trimmed().toStdString();
    std::vector<std::string> cats;
    cats.reserve(static_cast<size_t>(req.categories.size()));
    for (const QString& c : req.categories) {
        std::string cs = c.trimmed().toStdString();
        if (!cs.empty()) cats.push_back(std::move(cs));
    }
    std::string env_s = req.environment.trimmed().toStdString();
    int req_page = std::max(1, req.page);
    int page_size = modsPageSize();
    std::string cf_key = instances_.Config().EffectiveCfApiKey();

    search_thread_ = std::thread([this, gen, plat, q, pt, ver, ldr, sort_s, cats = std::move(cats), env_s, req_page, page_size, cf_key]() {
        std::vector<mods::ModSearchHit> hits;
        std::string err;
        int total_hits = 0;
        bool ok = mods::ModPlatform::SearchProjects(
            plat, q, pt, ver, ldr, cf_key, hits, err, sort_s, req_page, page_size, &total_hits, cats, env_s);

        QVariantList qhits;
        for (const auto& h : hits) {
            QVariantMap m;
            m["platform"] = QString::fromStdString(h.platform);
            m["projectId"] = QString::fromStdString(h.project_id);
            m["slug"] = QString::fromStdString(h.slug);
            m["title"] = QString::fromStdString(h.title);
            m["author"] = QString::fromStdString(h.author);
            m["summary"] = QString::fromStdString(h.summary);
            QString icon_q = QString::fromStdString(h.icon_url);
            m["iconUrl"] = icon_q;
            m["iconKey"] = icon_q.isEmpty()
                               ? QString()
                               : QString::fromUtf8(QByteArray::fromStdString(h.icon_url).toBase64(
                                     QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
            m["projectType"] = QString::fromStdString(h.project_type);
            QString dl;
            if (h.downloads >= 1000000) {
                dl = QString::number(h.downloads / 1000000.0, 'f', 1) + "M dl";
            } else if (h.downloads >= 1000) {
                dl = QString::number(h.downloads / 1000.0, 'f', 1) + "K dl";
            } else {
                dl = QString::number(h.downloads) + " dl";
            }
            m["downloadsLabel"] = dl;
            qhits.append(m);
        }

        QMetaObject::invokeMethod(this, [this, gen, ok, qhits = std::move(qhits), total_hits, req_page, page_size, err]() mutable {
            search_in_flight_ = false;
            if (gen == search_gen_) {
                if (ok) {
                    mod_search_results_ = std::move(qhits);
                    mods_total_hits_ = std::max(0, total_hits);
                    mods_total_pages_ = std::max(1, (mods_total_hits_ + page_size - 1) / page_size);
                    mods_page_ = std::clamp(req_page, 1, mods_total_pages_);
                    mods_error_.clear();
                } else {
                    mod_search_results_.clear();
                    mods_total_hits_ = 0;
                    mods_total_pages_ = 1;
                    mods_page_ = 1;
                    mods_error_ = QString::fromStdString(err);
                }
            }
            emit modsChanged();
            if (has_pending_search_) {
                has_pending_search_ = false;
                PendingSearchReq next = std::move(pending_search_);
                StartSearchRequest(next);
            }
        }, Qt::QueuedConnection);
    });
}

QVariantList BlazeBackend::getInstancesForInstall(const QString& platform,
                                                  const QString& projectId,
                                                  const QString& projectType) const {
    QVariantList out;
    const std::string pt = ToLowerAscii(projectType.trimmed().toStdString());
    const bool modded_only = (pt == "mod" || pt == "shader");
    const std::string plat = ToLowerAscii(platform.isEmpty() ? "modrinth" : platform.toStdString());
    const std::string pid = projectId.trimmed().toStdString();
    const std::string cat = mods::ModPlatform::CategoryForProjectType(pt);
    const auto* sel = instances_.SelectedInstance();
    std::error_code ec;

    for (const auto& inst : instances_.Instances()) {
        const std::string ldr_low = ToLowerAscii(inst.loader);
        const bool is_vanilla = ldr_low.empty() || ldr_low == "vanilla";
        if (modded_only && is_vanilla) continue;

        const bool has_icon = !inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec);
        QString state = QStringLiteral("none");
        QString inst_ver;
        QString inst_file;

        const bool is_locked_pack = !inst.modpack_project_id.empty() && !inst.modpack_unlocked;
        const auto mp_files = is_locked_pack
                                  ? ((tracked_content_instance_id_ == inst.id)
                                         ? modpack_managed_files_
                                         : mods::ModPlatform::EnsureModpackFilesManifest(instances_.InstanceGameDir(inst)))
                                  : mods::ModPlatform::ModpackFileMap{};
        const auto entries = (tracked_content_instance_id_ == inst.id)
                                 ? tracked_content_
                                 : mods::ModPlatform::LoadContentManifest(instances_.InstanceGameDir(inst));
        for (const auto& tm : entries) {
            if (tm.category != cat) continue;
            if (!tm.project_id.empty() && ToLowerAscii(tm.platform) == plat && tm.project_id == pid) {
                const bool managed_item = is_locked_pack &&
                                          mods::ModPlatform::IsModpackManagedFile(mp_files, cat, tm.file_name);
                state = managed_item
                            ? QStringLiteral("modpack")
                            : (tm.has_update ? QStringLiteral("update") : QStringLiteral("installed"));
                inst_ver = QString::fromStdString(tm.version_number);
                inst_file = QString::fromStdString(tm.file_name);
                break;
            }
        }

        QVariantMap m;
        m["id"] = QString::fromStdString(inst.id);
        m["name"] = QString::fromStdString(inst.name);
        m["mcVersion"] = QString::fromStdString(inst.mc_version);
        m["loader"] = QString::fromStdString(inst.loader.empty() ? "Vanilla" : inst.loader);
        m["group"] = QString::fromStdString(
            inst.group.empty() ? instances::InstanceManager::DefaultGroupForInstance(inst) : inst.group);
        m["hasCustomIcon"] = has_icon;
        m["iconUrl"] = has_icon
                           ? QUrl::fromLocalFile(QString::fromStdString(inst.icon_path)).toString()
                           : DefaultMcIconQmlUrl();
        m["selected"] = (sel && sel->id == inst.id);
        m["modpackLocked"] = !inst.modpack_project_id.empty() && !inst.modpack_unlocked;
        m["installState"] = state;
        m["installedVersion"] = inst_ver;
        m["installedFileName"] = inst_file;
        if (pt == "datapack") {
            m["worlds"] = getWorldsForInstance(QString::fromStdString(inst.id));
        }
        out.append(m);
    }
    return out;
}

void BlazeBackend::setDependencyInstallPolicy(const QString& policy) {
    std::string p = ToLowerAscii(policy.trimmed().toStdString());
    if (p != "ask" && p != "always" && p != "never") p = "ask";
    instances_.Config().dependency_install_policy = p;
    instances_.SaveConfig();
    emit settingsChanged();
}

namespace {

QColor ParseAccentBase(const std::string& raw) {
    QColor c(QString::fromStdString(raw));
    if (!c.isValid()) c = QColor(QStringLiteral("#DC4E02"));
    return c;
}

QColor LerpColor(const QColor& a, const QColor& b, double t) {
    t = std::clamp(t, 0.0, 1.0);
    return QColor(
        std::clamp(static_cast<int>(std::lround(a.red() + (b.red() - a.red()) * t)), 0, 255),
        std::clamp(static_cast<int>(std::lround(a.green() + (b.green() - a.green()) * t)), 0, 255),
        std::clamp(static_cast<int>(std::lround(a.blue() + (b.blue() - a.blue()) * t)), 0, 255));
}

} // namespace

QString BlazeBackend::accentColor() const {
    return ParseAccentBase(instances_.Config().accent_color).name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentHover() const {
    QColor c = ParseAccentBase(instances_.Config().accent_color);
    int h = 0, s = 0, v = 0;
    c.getHsv(&h, &s, &v);
    if (h < 0) return LerpColor(c, QColor(255, 255, 255), 0.14).name(QColor::HexRgb).toUpper();
    QColor boosted = QColor::fromHsv(h, s, std::min(255, v + 28));
    if (v >= 235) boosted = LerpColor(c, QColor(255, 255, 255), 0.14);
    return boosted.name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentBright() const {
    QColor c = ParseAccentBase(instances_.Config().accent_color);
    int h = 0, s = 0, v = 0;
    c.getHsv(&h, &s, &v);
    if (h < 0) return LerpColor(c, QColor(255, 255, 255), 0.24).name(QColor::HexRgb).toUpper();
    QColor br = QColor::fromHsv(h, std::max(0, s - 14), std::min(255, v + 44));
    if (v >= 225) br = LerpColor(br, QColor(255, 255, 255), 0.14);
    return br.name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentSoft() const {
    if (isLightTheme()) {
        QColor c = ParseAccentBase(instances_.Config().accent_color);
        return LerpColor(c, QColor(0, 0, 0), 0.24).name(QColor::HexRgb).toUpper();
    }
    QColor br(accentBright());
    return LerpColor(br, QColor(255, 255, 255), 0.40).name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentLip() const {
    QColor c = ParseAccentBase(instances_.Config().accent_color);
    int h = 0, s = 0, v = 0;
    c.getHsv(&h, &s, &v);
    if (h < 0) return LerpColor(c, QColor(0, 0, 0), 0.48).name(QColor::HexRgb).toUpper();
    return QColor::fromHsv(h, s, std::max(18, static_cast<int>(std::lround(v * 0.52)))).name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentTint() const {
    QColor c = ParseAccentBase(instances_.Config().accent_color);
    if (isLightTheme()) {
        return LerpColor(QColor(0xFF, 0xFF, 0xFF), c, 0.14).name(QColor::HexRgb).toUpper();
    }
    return LerpColor(QColor(0x11, 0x14, 0x1C), c, 0.18).name(QColor::HexRgb).toUpper();
}

QString BlazeBackend::accentBorderMuted() const {
    if (isLightTheme()) {
        QColor c = ParseAccentBase(instances_.Config().accent_color);
        return LerpColor(QColor(0xFF, 0xFF, 0xFF), c, 0.50).name(QColor::HexRgb).toUpper();
    }
    QColor br(accentBright());
    return LerpColor(QColor(0x16, 0x19, 0x22), br, 0.52).name(QColor::HexRgb).toUpper();
}

namespace {

struct ThemePalette {
    const char* bg_window;
    const char* bg_page;
    const char* bg_rail;
    const char* bg_topbar;
    const char* bg_card;
    const char* bg_card_alt;
    const char* bg_card_hover;
    const char* bg_input;
    const char* bg_popup;
    const char* bg_frame;
    const char* border;
    const char* border_subtle;
    const char* border_strong;
    const char* text_primary;
    const char* text_secondary;
    const char* text_muted;
    const char* text_dim;
    const char* divider;
    const char* overlay_scrim;
    const char* btn_ghost_bg;
    const char* btn_ghost_hover;
    const char* btn_ghost_fg;
    const char* badge_bg;
    const char* badge_fg;
    const char* success_bg;
    const char* success_border;
    const char* success_fg;
    const char* danger_bg;
    const char* danger_border;
    const char* danger_fg;
};

constexpr ThemePalette kVolcanicDark = {
    "#0B0D12", "#111318", "#0A0C11", "#0C0E14",
    "#161922", "#12151E", "#1E2332", "#0E1016", "#141720", "#050608",
    "#282E3E", "#232836", "#343B50",
    "#F4F5F8", "#B8BFCE", "#8E96AA", "#6D7486",
    "#222736", "#C8050608",
    "#1A1E28", "#242937", "#E4E7F0",
    "#191D28", "#C4CCDE",
    "#11281A", "#27B862", "#8FF5B6",
    "#281115", "#9E2630", "#FF9BA3"
};

constexpr ThemePalette kClassicDark = {
    "#1C1E22", "#23262B", "#181A1E", "#1A1C20",
    "#2A2D33", "#26292F", "#33373F", "#1B1D21", "#282B31", "#00000000",
    "#3B4048", "#333740", "#4C525D",
    "#EBEEF2", "#B2B8C2", "#88909C", "#6D7480",
    "#343840", "#A80D0F12",
    "#32363E", "#3D424C", "#E8ECF2",
    "#2F333B", "#CDD3DD",
    "#193123", "#2E9B5B", "#86E6AD",
    "#361B20", "#B33C46", "#F59CA3"
};

constexpr ThemePalette kClassicHighContrast = {
    "#000000", "#050608", "#000000", "#000000",
    "#0B0D12", "#07090D", "#171B24", "#000000", "#0C0E14", "#00000000",
    "#7E8AA0", "#556074", "#C8D3E6",
    "#FFFFFF", "#E4EAF5", "#B8C4DA", "#8F9CB5",
    "#606B80", "#E0000000",
    "#10131B", "#1E2432", "#FFFFFF",
    "#141822", "#FFFFFF",
    "#092B15", "#42F584", "#B8FFD2",
    "#380910", "#FF5463", "#FFD6DA"
};

constexpr ThemePalette kClassicLight = {
    "#EFF1F5", "#F7F8FA", "#E6E9EF", "#E9ECF2",
    "#FFFFFF", "#F3F5F8", "#EAEFF6", "#FFFFFF", "#FFFFFF", "#00000000",
    "#D0D6E0", "#E1E5ED", "#B8C0CE",
    "#1C2026", "#4A5260", "#697385", "#8791A3",
    "#DCE1E9", "#66101520",
    "#E9EDF3", "#DCE2EC", "#1E232B",
    "#E6EBF2", "#3C4452",
    "#E3F5EA", "#6EC792", "#156B39",
    "#FDEBED", "#E3929A", "#9E1F2A"
};

constexpr ThemePalette kModernDark = {
    "#08090C", "#00000000", "#B807080B", "#CC0A0C10",
    "#CC15181F", "#B811141A", "#E61E222C", "#CC111318", "#F0161920", "#00000000",
    "#1CFFFFFF", "#12FFFFFF", "#2CFFFFFF",
    "#F5F7FA", "#B6BDCB", "#858E9F", "#5F6777",
    "#14FFFFFF", "#C4040507",
    "#B81B1F28", "#E6242935", "#EEF1F7",
    "#B8191D26", "#C8CFDC",
    "#CC102A1C", "#28B865", "#6CEB9F",
    "#CC2D1218", "#C93B47", "#FF939C"
};

constexpr ThemePalette kModernLight = {
    "#EAF0F6", "#00000000", "#CCF0F4F9", "#D9FFFFFF",
    "#E0FFFFFF", "#CCFFFFFF", "#F2FFFFFF", "#D9FFFFFF", "#F5FFFFFF", "#00000000",
    "#1B0F172A", "#100F172A", "#2C0F172A",
    "#141821", "#444E61", "#647086", "#818DA3",
    "#140F172A", "#660E131D",
    "#CCF2F5F9", "#FFE4EAF2", "#1B2130",
    "#CCE7EDF5", "#364052",
    "#D9E2F6EB", "#58BE82", "#136837",
    "#D9FDE9EC", "#E08993", "#A11B27"
};

const ThemePalette& ResolvePalette(const std::string& theme_id, const std::string& theme_mode, bool is_light) {
    if (theme_id == "classic") {
        if (theme_mode == "high_contrast") return kClassicHighContrast;
        return is_light ? kClassicLight : kClassicDark;
    }
    if (theme_id == "modern")  return is_light ? kModernLight : kModernDark;
    return kVolcanicDark;
}

} // namespace

bool BlazeBackend::systemPrefersLight() const {
    if (auto* hints = QGuiApplication::styleHints()) {
        const auto scheme = hints->colorScheme();
        if (scheme == Qt::ColorScheme::Light) return true;
        if (scheme == Qt::ColorScheme::Dark) return false;
    }
#ifdef _WIN32
    DWORD val = 0;
    DWORD sz = sizeof(val);
    if (RegGetValueW(HKEY_CURRENT_USER,
                     L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                     L"AppsUseLightTheme",
                     RRF_RT_REG_DWORD,
                     nullptr,
                     &val,
                     &sz) == ERROR_SUCCESS) {
        return val != 0;
    }
#endif
    return false;
}

bool BlazeBackend::isLightTheme() const {
    const auto& cfg = instances_.Config();
    if (cfg.theme_id == "volcanic") return false;
    if (cfg.theme_mode == "light") return true;
    if (cfg.theme_mode == "system") return systemPrefersLight();
    return false;
}

QString BlazeBackend::pixelFontFamily() const {
    const auto& tid = instances_.Config().theme_id;
    if (tid == "classic") return classic_font_family_;
    if (tid == "modern")  return modern_font_family_;
    return pixel_font_family_;
}

QString BlazeBackend::uiFontFamily() const {
    const auto& tid = instances_.Config().theme_id;
    if (tid == "classic") return classic_font_family_;
    if (tid == "modern")  return modern_font_family_;
    return QStringLiteral("Segoe UI");
}

void BlazeBackend::NotifySystemColorSchemeChanged() {
    if (instances_.Config().theme_mode == "system" && instances_.Config().theme_id != "volcanic") {
        emit settingsChanged();
    }
}

void BlazeBackend::setTheme(const QString& themeId, const QString& themeMode) {
    std::string tid = themeId.trimmed().toLower().toStdString();
    if (tid != "volcanic" && tid != "classic" && tid != "modern") tid = "volcanic";

    std::string tmode = themeMode.trimmed().toLower().toStdString();
    if (tmode != "dark" && tmode != "light" && tmode != "system" && tmode != "high_contrast") {
        tmode = instances_.Config().theme_mode;
    }
    if (tid != "classic" && tmode == "high_contrast") {
        tmode = "dark";
    }

    auto& cfg = instances_.Config();
    if (cfg.theme_id == tid && cfg.theme_mode == tmode) return;
    cfg.theme_id = tid;
    cfg.theme_mode = tmode;
    instances_.SaveConfig();
    emit settingsChanged();
}

#define BLAZE_THEME_GETTER(name, field) \
    QString BlazeBackend::name() const { \
        return QString::fromLatin1(ResolvePalette(instances_.Config().theme_id, instances_.Config().theme_mode, isLightTheme()).field); \
    }

BLAZE_THEME_GETTER(themeBgWindow, bg_window)
BLAZE_THEME_GETTER(themeBgPage, bg_page)
BLAZE_THEME_GETTER(themeBgRail, bg_rail)
BLAZE_THEME_GETTER(themeBgTopbar, bg_topbar)
BLAZE_THEME_GETTER(themeBgCard, bg_card)
BLAZE_THEME_GETTER(themeBgCardAlt, bg_card_alt)
BLAZE_THEME_GETTER(themeBgCardHover, bg_card_hover)
BLAZE_THEME_GETTER(themeBgInput, bg_input)
BLAZE_THEME_GETTER(themeBgPopup, bg_popup)
BLAZE_THEME_GETTER(themeBgFrame, bg_frame)
BLAZE_THEME_GETTER(themeBorder, border)
BLAZE_THEME_GETTER(themeBorderSubtle, border_subtle)
BLAZE_THEME_GETTER(themeBorderStrong, border_strong)
BLAZE_THEME_GETTER(themeTextPrimary, text_primary)
BLAZE_THEME_GETTER(themeTextSecondary, text_secondary)
BLAZE_THEME_GETTER(themeTextMuted, text_muted)
BLAZE_THEME_GETTER(themeTextDim, text_dim)
BLAZE_THEME_GETTER(themeDivider, divider)
BLAZE_THEME_GETTER(themeOverlayScrim, overlay_scrim)
BLAZE_THEME_GETTER(themeButtonGhostBg, btn_ghost_bg)
BLAZE_THEME_GETTER(themeButtonGhostHover, btn_ghost_hover)
BLAZE_THEME_GETTER(themeButtonGhostFg, btn_ghost_fg)
BLAZE_THEME_GETTER(themeBadgeBg, badge_bg)
BLAZE_THEME_GETTER(themeBadgeFg, badge_fg)
BLAZE_THEME_GETTER(themeSuccessBg, success_bg)
BLAZE_THEME_GETTER(themeSuccessBorder, success_border)
BLAZE_THEME_GETTER(themeSuccessFg, success_fg)
BLAZE_THEME_GETTER(themeDangerBg, danger_bg)
BLAZE_THEME_GETTER(themeDangerBorder, danger_border)
BLAZE_THEME_GETTER(themeDangerFg, danger_fg)

#undef BLAZE_THEME_GETTER

void BlazeBackend::setAccentColor(const QString& hexColor) {
    QString trimmed = hexColor.trimmed();
    if (!trimmed.startsWith('#') && trimmed.size() == 6) {
        trimmed.prepend('#');
    }
    QColor c(trimmed);
    if (!c.isValid()) return;
    QString normalized = c.name(QColor::HexRgb).toUpper();
    if (instances_.Config().accent_color == normalized.toStdString()) return;
    instances_.Config().accent_color = normalized.toStdString();
    instances_.SaveConfig();
    emit settingsChanged();
}

void BlazeBackend::ExecuteInstallJob(const PendingInstallJob& job, bool include_deps) {
    if (!job.valid || mods_busy_) return;
    if (mods_thread_.joinable()) mods_thread_.join();

    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 8;
    busy_project_id_ = QString::fromStdString(job.project_id);
    busy_version_id_ = QString::fromStdString(job.version_id);
    mods_error_.clear();
    const bool is_update = !job.old_file_name.empty();
    mods_activity_title_ = is_update ? QStringLiteral("Updating Content") : QStringLiteral("Downloading Content");
    mods_status_ = QString("%1 '%2' in %3...")
                       .arg(is_update ? QStringLiteral("Updating") : QStringLiteral("Installing"),
                            QString::fromStdString(job.title),
                            QString::fromStdString(job.instance_name));
    emit modsChanged();

    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    mods_thread_ = std::thread([this, job, include_deps, cf_key, is_update]() {
        std::vector<mods::InstalledContentMeta> newly_installed;
        std::vector<std::string> dep_titles_installed;
        std::string installed_file;
        std::string err;

        const size_t total_steps = 1 + (include_deps ? job.missing_deps.size() : 0);

        // 1. Install the primary project
        mods::InstalledContentMeta main_meta;
        bool ok = mods::ModPlatform::InstallProjectToInstance(
            job.platform,
            job.project_id,
            job.project_type,
            job.game_dir,
            job.mc_version,
            job.loader,
            cf_key,
            installed_file,
            err,
            &main_meta,
            job.old_file_name,
            job.version_id);
        if (ok) {
            main_meta.slug = job.slug;
            main_meta.title = job.title;
            main_meta.icon_url = job.icon_url;
            newly_installed.push_back(main_meta);

            int after_main_pct = static_cast<int>((100.0 / static_cast<double>(total_steps)));
            QMetaObject::invokeMethod(this, [this, after_main_pct]() {
                mods_progress_ = std::clamp(after_main_pct, 15, 95);
                emit modsChanged();
            }, Qt::QueuedConnection);

            // 2. Optionally install all missing required dependencies
            if (include_deps && !job.missing_deps.empty()) {
                size_t step_idx = 1;
                for (const auto& dep : job.missing_deps) {
                    QString dep_q = QString::fromStdString(dep.title);
                    int step_pct = static_cast<int>((static_cast<double>(step_idx) / static_cast<double>(total_steps)) * 95.0);
                    QMetaObject::invokeMethod(this, [this, dep_q, step_pct, iname = QString::fromStdString(job.instance_name)]() {
                        mods_activity_title_ = QStringLiteral("Installing Dependencies");
                        mods_progress_ = std::clamp(step_pct, 10, 95);
                        mods_status_ = QString("Installing dependency '%1' into %2...").arg(dep_q, iname);
                        emit modsChanged();
                    }, Qt::QueuedConnection);

                    std::string dep_file, dep_err;
                    mods::InstalledContentMeta dep_meta;
                    bool dok = mods::ModPlatform::InstallProjectToInstance(
                        dep.platform,
                        dep.project_id,
                        dep.project_type.empty() ? "mod" : dep.project_type,
                        job.game_dir,
                        job.mc_version,
                        job.loader,
                        cf_key,
                        dep_file,
                        dep_err,
                        &dep_meta,
                        "",
                        dep.version_id);
                    if (!dok && !dep.version_id.empty()) {
                        // Retry with latest compatible release if pinned dependency version_id didn't match
                        dok = mods::ModPlatform::InstallProjectToInstance(
                            dep.platform,
                            dep.project_id,
                            dep.project_type.empty() ? "mod" : dep.project_type,
                            job.game_dir,
                            job.mc_version,
                            job.loader,
                            cf_key,
                            dep_file,
                            dep_err,
                            &dep_meta);
                    }
                    if (dok) {
                        dep_meta.slug = dep.slug;
                        dep_meta.title = dep.title;
                        dep_meta.icon_url = dep.icon_url;
                        newly_installed.push_back(std::move(dep_meta));
                        dep_titles_installed.push_back(dep.title);
                    } else {
                        AppendLog("[MODS WARN] Could not auto-install required dependency '" + dep.title + "': " + dep_err);
                    }
                    ++step_idx;
                }
            }
        }

        QMetaObject::invokeMethod(this, [this, ok, job, is_update, installed_file, newly_installed, dep_titles_installed, err]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            busy_project_id_.clear();
            busy_version_id_.clear();
            if (ok) {
                auto entries = (tracked_content_instance_id_ == job.instance_id)
                                   ? tracked_content_
                                   : mods::ModPlatform::LoadContentManifest(job.game_dir);
                for (const auto& nm_in : newly_installed) {
                    mods::InstalledContentMeta nm = nm_in;
                    const bool is_main = (nm.project_id == job.project_id && nm.category == mods::ModPlatform::CategoryForProjectType(job.project_type));
                    bool prev_pinned = false;
                    entries.erase(
                        std::remove_if(entries.begin(), entries.end(), [&](const mods::InstalledContentMeta& e) {
                            if (e.category != nm.category) return false;
                            bool match = false;
                            if (!e.project_id.empty() && e.platform == nm.platform && e.project_id == nm.project_id) match = true;
                            else if (is_main && !job.old_file_name.empty() && ToLowerAscii(e.file_name) == ToLowerAscii(job.old_file_name)) match = true;
                            else if (ToLowerAscii(e.file_name) == ToLowerAscii(nm.file_name)) match = true;
                            if (match && e.pinned) prev_pinned = true;
                            return match;
                        }),
                        entries.end());
                    if (is_main && job.override_pin) {
                        nm.pinned = job.pin_after_install;
                    } else {
                        nm.pinned = prev_pinned;
                    }
                    entries.push_back(std::move(nm));
                }
                mods::ModPlatform::SaveContentManifest(job.game_dir, entries);
                if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == job.instance_id) {
                    tracked_content_ = std::move(entries);
                    tracked_content_instance_id_ = job.instance_id;
                    RebuildContentCache();
                }

                std::string summary_msg = std::string(is_update ? "Updated " : "Installed ") + job.title;
                if (!dep_titles_installed.empty()) {
                    summary_msg += " + " + std::to_string(dep_titles_installed.size()) +
                                   (dep_titles_installed.size() == 1 ? " dependency (" : " dependencies (");
                    for (size_t i = 0; i < dep_titles_installed.size() && i < 3; ++i) {
                        if (i > 0) summary_msg += ", ";
                        summary_msg += dep_titles_installed[i];
                    }
                    if (dep_titles_installed.size() > 3) summary_msg += ", ...";
                    summary_msg += ")";
                }
                summary_msg += " in '" + job.instance_name + "'.";

                mods_status_ = QString::fromStdString(summary_msg);
                notice_banner_ = mods_status_;
                AppendLog("[MODS] " + summary_msg);
                emit contentChanged();
                emit stateChanged();
                // Backfill author / update metadata smoothly for newly installed items
                if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == job.instance_id) {
                    SyncInstalledContentAsync();
                }
                bool installed_mod = (mods::ModPlatform::CategoryForProjectType(job.project_type) == "mods");
                if (!installed_mod) {
                    for (const auto& nm_chk : newly_installed) {
                        if (ToLowerAscii(nm_chk.category) == "mods") { installed_mod = true; break; }
                    }
                }
                if (installed_mod) {
                    std::vector<std::string> replaced;
                    if (!job.old_file_name.empty()) {
                        bool same_as_new = false;
                        for (const auto& nm_chk : newly_installed) {
                            if (ToLowerAscii(nm_chk.file_name) == ToLowerAscii(job.old_file_name)) { same_as_new = true; break; }
                        }
                        if (!same_as_new) replaced.push_back(job.old_file_name);
                    }
                    AutoSyncLinkedServersForInstance(job.instance_id, replaced);
                }
            } else {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[MODS ERROR] " + err);
                emit stateChanged();
            }
            emit modsChanged();
            emit projectDetailsChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::installProjectToInstance(const QString& instanceId,
                                            const QString& platform,
                                            const QString& projectId,
                                            const QString& projectType,
                                            const QString& versionId,
                                            const QString& title,
                                            const QString& slug,
                                            const QString& oldFileName,
                                            const QString& iconUrl) {
    if (mods_busy_ || projectId.trimmed().isEmpty()) return;

    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst) {
        error_banner_ = QStringLiteral("Create or select a target instance first.");
        emit stateChanged();
        return;
    }

    const std::string pt = ToLowerAscii(projectType.trimmed().isEmpty() ? "mod" : projectType.trimmed().toStdString());
    const std::string ldr_low = ToLowerAscii(inst->loader);
    if ((pt == "mod" || pt == "shader") && (ldr_low.empty() || ldr_low == "vanilla")) {
        error_banner_ = QString("'%1' is a Vanilla instance. Choose a modded instance (Fabric/Quilt/Forge/NeoForge) to install %2s.")
                            .arg(QString::fromStdString(inst->name), QString::fromStdString(pt));
        emit stateChanged();
        return;
    }

    PendingInstallJob job;
    job.valid = true;
    job.instance_id = inst->id;
    job.instance_name = inst->name;
    job.mc_version = inst->mc_version;
    job.loader = inst->loader;
    job.game_dir = instances_.InstanceGameDir(*inst);
    job.platform = ToLowerAscii(platform.trimmed().isEmpty() ? "modrinth" : platform.trimmed().toStdString());
    job.project_id = projectId.trimmed().toStdString();
    job.project_type = pt;
    job.version_id = versionId.trimmed().toStdString();
    job.title = title.trimmed().isEmpty() ? job.project_id : title.trimmed().toStdString();
    job.slug = slug.trimmed().toStdString();
    job.old_file_name = oldFileName.trimmed().toStdString();
    job.icon_url = iconUrl.trimmed().toStdString();

    const std::string cat = mods::ModPlatform::CategoryForProjectType(pt);
    const auto existing = (tracked_content_instance_id_ == inst->id)
                              ? tracked_content_
                              : mods::ModPlatform::LoadContentManifest(job.game_dir);
    for (const auto& tm : existing) {
        if (tm.category == cat && ToLowerAscii(tm.platform) == job.platform && tm.project_id == job.project_id) {
            if (job.old_file_name.empty()) job.old_file_name = tm.file_name;
            if (job.icon_url.empty() && !tm.icon_url.empty()) job.icon_url = tm.icon_url;
            break;
        }
    }

    // Users CAN add new mods/shaders/resourcepacks on top of a managed modpack and update their own additions,
    // but cannot edit/overwrite content bundled by the modpack developer until 'Edit modpack as instance' is enabled.
    if (!inst->modpack_project_id.empty() && !inst->modpack_unlocked && !job.old_file_name.empty()) {
        const auto mp_files = (tracked_content_instance_id_ == inst->id)
                                  ? modpack_managed_files_
                                  : mods::ModPlatform::EnsureModpackFilesManifest(job.game_dir);
        if (mods::ModPlatform::IsModpackManagedFile(mp_files, cat, job.old_file_name)) {
            error_banner_ = QString("'%1' is bundled by this modpack. Enable 'Edit modpack as instance' in Settings -> Installation to modify it.")
                                .arg(QString::fromStdString(job.title));
            emit stateChanged();
            return;
        }
    }

    if (mods_thread_.joinable()) mods_thread_.join();

    const std::string dep_policy = instances_.Config().dependency_install_policy;
    if (dep_policy == "never") {
        ExecuteInstallJob(job, false);
        return;
    }

    // Check missing required dependencies asynchronously first
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = -1;
    mods_activity_title_ = QStringLiteral("Checking Dependencies");
    busy_project_id_ = projectId;
    busy_version_id_ = versionId;
    mods_error_.clear();
    mods_status_ = QString("Checking dependencies for '%1'...").arg(QString::fromStdString(job.title));
    emit modsChanged();

    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    mods_thread_ = std::thread([this, job, dep_policy, cf_key]() mutable {
        std::vector<mods::MissingDependencyInfo> missing;
        std::string err;
        bool ok = mods::ModPlatform::ResolveMissingRequiredDependencies(
            job.platform,
            job.project_id,
            job.project_type,
            job.version_id,
            job.game_dir,
            job.mc_version,
            job.loader,
            cf_key,
            missing,
            err);

        QMetaObject::invokeMethod(this, [this, ok, job = std::move(job), missing = std::move(missing), dep_policy, err]() mutable {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            busy_project_id_.clear();
            busy_version_id_.clear();

            if (!ok) {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[MODS ERROR] " + err);
                emit modsChanged();
                emit stateChanged();
                return;
            }

            if (missing.empty()) {
                ExecuteInstallJob(job, false);
                return;
            }

            job.missing_deps = std::move(missing);
            if (dep_policy == "always") {
                ExecuteInstallJob(job, true);
                return;
            }

            // Policy is "ask" -> prompt the user with the rich dependency list & Remember checkbox
            pending_install_job_ = std::move(job);
            mods_status_.clear();
            emit modsChanged();

            QVariantMap prompt;
            prompt["projectTitle"] = QString::fromStdString(pending_install_job_.title);
            prompt["projectType"] = QString::fromStdString(pending_install_job_.project_type);
            prompt["instanceName"] = QString::fromStdString(pending_install_job_.instance_name);
            prompt["mcVersion"] = QString::fromStdString(pending_install_job_.mc_version);
            prompt["loader"] = QString::fromStdString(pending_install_job_.loader);
            QVariantList dlist;
            for (const auto& d : pending_install_job_.missing_deps) {
                QVariantMap dm;
                dm["projectId"] = QString::fromStdString(d.project_id);
                dm["title"] = QString::fromStdString(d.title);
                dm["summary"] = QString::fromStdString(d.summary);
                dm["projectType"] = QString::fromStdString(d.project_type);
                dm["iconKey"] = EncodeModIconKey(d.icon_url, false);
                dlist.append(dm);
            }
            prompt["dependencies"] = dlist;
            emit dependencyPromptReady(prompt);
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::confirmPendingInstall(bool installDependencies, bool rememberChoice) {
    if (rememberChoice) {
        setDependencyInstallPolicy(installDependencies ? QStringLiteral("always") : QStringLiteral("never"));
    }
    if (!pending_install_job_.valid) return;
    PendingInstallJob job = std::move(pending_install_job_);
    pending_install_job_ = PendingInstallJob{};
    ExecuteInstallJob(job, installDependencies);
}

void BlazeBackend::cancelPendingInstall() {
    pending_install_job_ = PendingInstallJob{};
}

void BlazeBackend::installProjectToSelected(const QString& platform,
                                            const QString& projectId,
                                            const QString& projectType,
                                            const QString& title) {
    installOrUpdateProject(platform, projectId, projectType, title, QString(), QString());
}

void BlazeBackend::installOrUpdateProject(const QString& platform,
                                          const QString& projectId,
                                          const QString& projectType,
                                          const QString& title,
                                          const QString& slug,
                                          const QString& oldFileName,
                                          const QString& iconUrl) {
    installProjectToInstance(selectedId(), platform, projectId, projectType, QString(), title, slug, oldFileName, iconUrl);
}

void BlazeBackend::cancelActiveDownload() {
    cancel_download_.store(true);
    if (download_active_) {
        mods_status_ = QStringLiteral("Cancelling download...");
        emit modsChanged();
    }
    if (is_busy_) {
        status_text_ = QStringLiteral("Cancelling...");
        emit launchProgressChanged();
    }
}

void BlazeBackend::BackfillModpackIconsAsync() {
    struct BackfillTarget {
        std::string inst_id;
        std::string platform;
        std::string project_id;
    };
    std::vector<BackfillTarget> targets;
    std::error_code ec;
    for (const auto& inst : instances_.Instances()) {
        if (inst.modpack_project_id.empty()) continue;
        if (!inst.icon_path.empty() && std::filesystem::exists(inst.icon_path, ec)) continue;
        targets.push_back({inst.id, inst.modpack_platform.empty() ? "modrinth" : inst.modpack_platform, inst.modpack_project_id});
    }
    if (targets.empty()) return;

    if (icon_backfill_thread_.joinable()) icon_backfill_thread_.join();
    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    icon_backfill_thread_ = std::thread([this, targets = std::move(targets), cf_key]() {
        std::vector<std::pair<std::string, std::string>> resolved;
        for (const auto& t : targets) {
            if (cancel_download_.load()) break;
            std::string icon_url = mods::ModPlatform::FetchProjectIconUrl(t.platform, t.project_id, cf_key);
            if (icon_url.empty()) continue;
            std::string saved_png = DownloadAndSaveInstanceIcon(icon_url, t.inst_id);
            if (!saved_png.empty()) {
                resolved.emplace_back(t.inst_id, std::move(saved_png));
            }
        }
        if (resolved.empty()) return;
        QMetaObject::invokeMethod(this, [this, resolved = std::move(resolved)]() {
            bool any_changed = false;
            for (const auto& [iid, png_path] : resolved) {
                if (auto* inst = instances_.FindById(iid); inst && inst->icon_path.empty()) {
                    inst->icon_path = png_path;
                    any_changed = true;
                }
            }
            if (any_changed) {
                instances_.Save();
                emit stateChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::installModpackFromHub(const QString& platform,
                                         const QString& projectId,
                                         const QString& mcVersionFilter,
                                         const QString& iconUrl,
                                         const QString& title) {
    if (mods_busy_) return;
    if (mods_thread_.joinable()) mods_thread_.join();

    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 2;
    busy_project_id_ = projectId;
    mods_activity_title_ = QStringLiteral("Installing Modpack");
    mods_error_.clear();
    mods_status_ = title.trimmed().isEmpty()
                       ? QStringLiteral("Preparing modpack instance...")
                       : QString("Preparing '%1'...").arg(title.trimmed());
    cancel_download_.store(false);
    emit modsChanged();

    std::string plat = platform.toStdString();
    std::string pid = projectId.toStdString();
    std::string vfilter = mcVersionFilter.trimmed().toStdString();
    std::string init_icon_url = iconUrl.trimmed().toStdString();
    std::string preferred_title = title.trimmed().toStdString();
    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    int def_ram = instances_.Config().default_ram_mb;

    mods_thread_ = std::thread([this, plat, pid, vfilter, init_icon_url, preferred_title, cf_key, def_ram]() {
        mods::InstalledModpackSpec spec;
        std::string err;
        std::string created_inst_id;

        auto create_dir_cb = [this, def_ram, plat, pid, preferred_title, &created_inst_id](const mods::InstalledModpackSpec& s) -> std::filesystem::path {
            std::filesystem::path created_dir;
            const std::string inst_name = !preferred_title.empty() ? preferred_title : s.name;
            QMetaObject::invokeMethod(
                this,
                [this, s, inst_name, def_ram, plat, pid, &created_dir, &created_inst_id]() {
                    auto& inst = instances_.CreateInstance(
                        inst_name, s.mc_version, std::max(def_ram, 4096), s.loader, s.loader_version,
                        instances::InstanceManager::kGroupModpacks);
                    inst.modpack_platform = plat;
                    inst.modpack_project_id = pid;
                    instances_.Save();
                    created_inst_id = inst.id;
                    created_dir = instances_.InstanceGameDir(inst);
                    emit stateChanged();
                },
                Qt::BlockingQueuedConnection);
            return created_dir;
        };

        bool ok = mods::ModPlatform::DownloadAndExtractModpack(
            plat,
            pid,
            vfilter,
            cf_key,
            create_dir_cb,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    mods_status_ = qst;
                    mods_progress_ = std::clamp(pct, 0, 96);
                    emit modsChanged();
                }, Qt::QueuedConnection);
            },
            cancel_download_,
            spec,
            err);

        std::string saved_icon_png;
        if (ok && !created_inst_id.empty()) {
            QMetaObject::invokeMethod(this, [this]() {
                mods_status_ = QStringLiteral("Applying modpack icon...");
                mods_progress_ = 98;
                emit modsChanged();
            }, Qt::QueuedConnection);
            std::string resolved_icon = init_icon_url.empty()
                                            ? mods::ModPlatform::FetchProjectIconUrl(plat, pid, cf_key)
                                            : init_icon_url;
            if (!resolved_icon.empty()) {
                saved_icon_png = DownloadAndSaveInstanceIcon(resolved_icon, created_inst_id);
            }
        }

        QMetaObject::invokeMethod(this, [this, ok, spec, err, created_inst_id, saved_icon_png, preferred_title]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            busy_project_id_.clear();
            if (ok) {
                auto* target = !created_inst_id.empty() ? instances_.FindById(created_inst_id) : instances_.SelectedInstance();
                if (target) {
                    target->modpack_version_id = spec.version_id;
                    target->modpack_version_name = spec.version_number;
                    if (!saved_icon_png.empty()) {
                        target->icon_path = saved_icon_png;
                    }
                    instances_.Save();
                }
                const std::string display_name = !preferred_title.empty() ? preferred_title : spec.name;
                mods_status_ = QString::fromStdString(
                    "Created modpack instance '" + display_name + "' (" + spec.loader + " " + spec.mc_version + ").");
                notice_banner_ = mods_status_;
                AppendLog("[MODPACK] Installed modpack '" + display_name + "' (" + spec.loader + " " + spec.mc_version + ")");
                LoadTrackedContentFast();
                refreshWorlds();
                refreshInstanceFiles();
                SyncInstalledContentAsync();
                fetchSelectedModpackVersions();
            } else {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[MODPACK ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
            emit projectDetailsChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::fetchProjectDetails(const QString& platform,
                                       const QString& projectId,
                                       const QString& fallbackTitle,
                                       const QString& fallbackIconKey,
                                       const QString& fallbackType) {
    if (projectId.trimmed().isEmpty()) return;

    ++details_gen_;
    const uint64_t gen = details_gen_;

    // Immediate optimistic stub so the header renders with zero lag
    QVariantMap stub;
    stub["loaded"] = false;
    stub["platform"] = platform.isEmpty() ? QStringLiteral("modrinth") : platform.toLower();
    stub["projectId"] = projectId.trimmed();
    stub["projectType"] = fallbackType.isEmpty() ? QStringLiteral("mod") : fallbackType.toLower();
    stub["title"] = fallbackTitle.isEmpty() ? projectId.trimmed() : fallbackTitle;
    stub["iconKey"] = fallbackIconKey;
    stub["summary"] = QString();
    stub["body"] = QString();
    stub["bodyIsHtml"] = false;
    stub["downloadsLabel"] = QStringLiteral("-");
    stub["followersLabel"] = QStringLiteral("-");
    stub["categories"] = QStringList();
    stub["gameVersions"] = QStringList();
    stub["loaders"] = QStringList();
    stub["loadersRaw"] = QStringList();
    stub["links"] = QVariantList();
    stub["donationLinks"] = QVariantList();
    stub["members"] = QVariantList();
    stub["gallery"] = QVariantList();
    stub["dependencies"] = QVariantList();
    stub["versions"] = QVariantList();
    stub["changelogs"] = QVariantList();

    project_details_raw_ = std::move(stub);
    project_details_busy_ = true;
    project_details_error_.clear();
    emit projectDetailsChanged();

    if (details_in_flight_) {
        has_pending_details_ = true;
        pending_details_ = {platform, projectId, fallbackTitle, fallbackIconKey, fallbackType};
        return;
    }

    if (details_thread_.joinable()) details_thread_.join();
    details_in_flight_ = true;

    const std::string plat = platform.isEmpty() ? "modrinth" : platform.toLower().toStdString();
    const std::string pid = projectId.trimmed().toStdString();
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    details_thread_ = std::thread([this, gen, plat, pid, cf_key, fallback_type = fallbackType.trimmed().toLower()]() {
        mods::ProjectFullDetails details;
        std::string err;
        bool ok = mods::ModPlatform::FetchProjectDetails(plat, pid, cf_key, details, err);
        QVariantMap parsed = ok ? ConvertProjectDetailsToVariant(details) : QVariantMap();
        if (ok && fallback_type == QStringLiteral("datapack")) {
            parsed["projectType"] = QStringLiteral("datapack");
        }

        QMetaObject::invokeMethod(this, [this, gen, ok, parsed = std::move(parsed), err]() mutable {
            details_in_flight_ = false;
            if (has_pending_details_) {
                auto next = pending_details_;
                has_pending_details_ = false;
                fetchProjectDetails(next.platform, next.project_id, next.fallback_title,
                                    next.fallback_icon_key, next.fallback_type);
                return;
            }
            if (gen != details_gen_) return;

            project_details_busy_ = false;
            if (ok) {
                project_details_raw_ = std::move(parsed);
                project_details_error_.clear();
            } else {
                project_details_error_ = QString::fromStdString(err);
            }
            emit projectDetailsChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::fetchVersionChangelog(const QString& platform,
                                         const QString& projectId,
                                         const QString& versionId,
                                         const QString& projectTitle,
                                         const QString& versionNumber,
                                         const QString& iconKey,
                                         const QString& author,
                                         const QString& projectType) {
    if (versionId.trimmed().isEmpty()) return;

    ++version_changelog_gen_;
    const uint64_t gen = version_changelog_gen_;

    QVariantMap stub;
    stub["loaded"] = false;
    stub["platform"] = platform.isEmpty() ? QStringLiteral("modrinth") : platform.toLower();
    stub["projectId"] = projectId.trimmed();
    stub["projectType"] = projectType.isEmpty() ? QStringLiteral("mod") : projectType.toLower();
    stub["versionId"] = versionId.trimmed();
    stub["projectTitle"] = projectTitle.isEmpty() ? projectId.trimmed() : projectTitle;
    stub["author"] = author;
    stub["iconKey"] = iconKey;
    stub["name"] = versionNumber;
    stub["versionNumber"] = versionNumber;
    stub["versionType"] = QStringLiteral("release");
    stub["changelog"] = QString();
    stub["isHtml"] = false;
    stub["datePublished"] = QString();
    stub["downloadsLabel"] = QStringLiteral("-");
    stub["fileSizeLabel"] = QStringLiteral("-");
    stub["fileName"] = QString();
    stub["loadersLabel"] = QString();
    stub["gameVersionsLabel"] = QString();

    version_changelog_ = std::move(stub);
    version_changelog_busy_ = true;
    version_changelog_error_.clear();
    emit versionChangelogChanged();

    if (version_changelog_in_flight_) {
        has_pending_version_changelog_ = true;
        pending_version_changelog_ = {platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType};
        return;
    }

    if (version_changelog_thread_.joinable()) version_changelog_thread_.join();
    version_changelog_in_flight_ = true;

    const std::string plat = platform.isEmpty() ? "modrinth" : platform.toLower().toStdString();
    const std::string pid = projectId.trimmed().toStdString();
    const std::string vid = versionId.trimmed().toStdString();
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const QVariantMap base_stub = version_changelog_;

    version_changelog_thread_ = std::thread([this, gen, plat, pid, vid, cf_key, base_stub]() {
        mods::ProjectVersionInfo vi;
        bool is_html = false;
        std::string err;
        bool ok = mods::ModPlatform::FetchVersionDetails(plat, pid, vid, cf_key, vi, is_html, err);

        QVariantMap parsed = base_stub;
        if (ok) {
            parsed["loaded"] = true;
            parsed["name"] = QString::fromStdString(vi.name.empty() ? vi.version_number : vi.name);
            if (!vi.version_number.empty()) parsed["versionNumber"] = QString::fromStdString(vi.version_number);
            parsed["versionType"] = QString::fromStdString(ToLowerAscii(vi.version_type));
            parsed["changelog"] = CleanDescriptionForQt(vi.changelog, is_html);
            parsed["isHtml"] = is_html;
            parsed["datePublished"] = QString::fromStdString(vi.date_published);
            parsed["downloadsLabel"] = FormatCompactNumber(vi.downloads);
            parsed["fileSizeLabel"] = FormatBytesCompact(vi.file_size);
            parsed["fileName"] = QString::fromStdString(vi.file_name);

            QStringList vldrs;
            for (const auto& l : vi.loaders) vldrs.append(PrettyLoaderLabel(l));
            parsed["loadersLabel"] = vldrs.join(QStringLiteral(", "));

            QStringList vgvs;
            for (const auto& g : vi.game_versions) vgvs.append(QString::fromStdString(g));
            if (vgvs.size() <= 4) {
                parsed["gameVersionsLabel"] = vgvs.join(QStringLiteral(", "));
            } else {
                parsed["gameVersionsLabel"] = vgvs.first() + QStringLiteral(" .. ") + vgvs.last() +
                                              QString(" (+%1)").arg(vgvs.size() - 2);
            }
        }

        QMetaObject::invokeMethod(this, [this, gen, ok, parsed = std::move(parsed), err]() mutable {
            version_changelog_in_flight_ = false;
            if (has_pending_version_changelog_) {
                auto next = pending_version_changelog_;
                has_pending_version_changelog_ = false;
                fetchVersionChangelog(next.platform, next.project_id, next.version_id,
                                      next.project_title, next.version_number,
                                      next.icon_key, next.author, next.project_type);
                return;
            }
            if (gen != version_changelog_gen_) return;

            version_changelog_busy_ = false;
            if (ok) {
                version_changelog_ = std::move(parsed);
                version_changelog_error_.clear();
            } else {
                version_changelog_error_ = QString::fromStdString(err);
            }
            emit versionChangelogChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::installSpecificProjectVersion(const QString& platform,
                                                 const QString& projectId,
                                                 const QString& projectType,
                                                 const QString& versionId,
                                                 const QString& title,
                                                 const QString& slug,
                                                 const QString& iconUrl) {
    if (mods_busy_ || projectId.trimmed().isEmpty() || versionId.trimmed().isEmpty()) return;

    const std::string plat = ToLowerAscii(platform.toStdString());
    const std::string pid = projectId.trimmed().toStdString();
    const std::string pt = ToLowerAscii(projectType.trimmed().toStdString());
    const std::string vid = versionId.trimmed().toStdString();

    if (pt == "modpack") {
        if (mods_thread_.joinable()) mods_thread_.join();
        mods_busy_ = true;
        download_active_ = true;
        mods_progress_ = 2;
        mods_activity_title_ = QStringLiteral("Installing Modpack");
        busy_project_id_ = projectId;
        busy_version_id_ = versionId;
        mods_error_.clear();
        mods_status_ = QString("Installing modpack '%1'...").arg(title);
        cancel_download_.store(false);
        emit modsChanged();

        std::string cf_key = instances_.Config().EffectiveCfApiKey();
        std::string init_icon_url = iconUrl.trimmed().toStdString();
        std::string preferred_title = title.trimmed().toStdString();
        int def_ram = instances_.Config().default_ram_mb;

        mods_thread_ = std::thread([this, plat, pid, vid, init_icon_url, preferred_title, cf_key, def_ram]() {
            mods::InstalledModpackSpec spec;
            std::string err;
            std::string created_inst_id;

            auto create_dir_cb = [this, def_ram, plat, pid, preferred_title, &created_inst_id](const mods::InstalledModpackSpec& s) -> std::filesystem::path {
                std::filesystem::path created_dir;
                const std::string inst_name = !preferred_title.empty() ? preferred_title : s.name;
                QMetaObject::invokeMethod(
                    this,
                    [this, s, inst_name, def_ram, plat, pid, &created_dir, &created_inst_id]() {
                        auto& inst = instances_.CreateInstance(
                            inst_name, s.mc_version, std::max(def_ram, 4096), s.loader, s.loader_version,
                            instances::InstanceManager::kGroupModpacks);
                        inst.modpack_platform = plat;
                        inst.modpack_project_id = pid;
                        instances_.Save();
                        created_inst_id = inst.id;
                        created_dir = instances_.InstanceGameDir(inst);
                        emit stateChanged();
                    },
                    Qt::BlockingQueuedConnection);
                return created_dir;
            };

            bool ok = mods::ModPlatform::DownloadAndExtractModpack(
                plat,
                pid,
                "",
                cf_key,
                create_dir_cb,
                [this](const std::string& st, int pct) {
                    QString qst = QString::fromStdString(st);
                    QMetaObject::invokeMethod(this, [this, qst, pct]() {
                        mods_status_ = qst;
                        mods_progress_ = std::clamp(pct, 0, 96);
                        emit modsChanged();
                    }, Qt::QueuedConnection);
                },
                cancel_download_,
                spec,
                err,
                vid);

            std::string saved_icon_png;
            if (ok && !created_inst_id.empty()) {
                QMetaObject::invokeMethod(this, [this]() {
                    mods_status_ = QStringLiteral("Applying modpack icon...");
                    mods_progress_ = 98;
                    emit modsChanged();
                }, Qt::QueuedConnection);
                std::string resolved_icon = init_icon_url.empty()
                                                ? mods::ModPlatform::FetchProjectIconUrl(plat, pid, cf_key)
                                                : init_icon_url;
                if (!resolved_icon.empty()) {
                    saved_icon_png = DownloadAndSaveInstanceIcon(resolved_icon, created_inst_id);
                }
            }

            QMetaObject::invokeMethod(this, [this, ok, spec, err, created_inst_id, saved_icon_png, preferred_title]() {
                mods_busy_ = false;
                download_active_ = false;
                mods_progress_ = 0;
                mods_activity_title_.clear();
                busy_project_id_.clear();
                busy_version_id_.clear();
                if (ok) {
                    auto* target = !created_inst_id.empty() ? instances_.FindById(created_inst_id) : instances_.SelectedInstance();
                    if (target) {
                        target->modpack_version_id = spec.version_id;
                        target->modpack_version_name = spec.version_number;
                        if (!saved_icon_png.empty()) {
                            target->icon_path = saved_icon_png;
                        }
                        instances_.Save();
                    }
                    const std::string display_name = !preferred_title.empty() ? preferred_title : spec.name;
                    mods_status_ = QString::fromStdString(
                        "Created modpack instance '" + display_name + "' (" + spec.loader + " " + spec.mc_version + ").");
                    notice_banner_ = mods_status_;
                    AppendLog("[MODPACK] Installed modpack '" + display_name + "' v" + spec.version_number);
                    refreshWorlds();
                    refreshInstanceFiles();
                } else {
                    mods_status_.clear();
                    error_banner_ = QString::fromStdString(err);
                    AppendLog("[MODPACK ERROR] " + err);
                }
                emit modsChanged();
                emit stateChanged();
                emit projectDetailsChanged();
            }, Qt::QueuedConnection);
        });
        return;
    }

    installProjectToInstance(selectedId(), platform, projectId, projectType, versionId, title, slug, QString(), iconUrl);
}

void BlazeBackend::importModpackFile(const QString& fileUrlOrPath) {
    if (mods_busy_ || fileUrlOrPath.trimmed().isEmpty()) return;
    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path archive_path(paths::Utf8ToWide(local_str.toStdString()));

    if (mods_thread_.joinable()) mods_thread_.join();
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 4;
    mods_activity_title_ = QStringLiteral("Importing Modpack");
    mods_error_.clear();
    mods_status_ = QString("Importing %1...").arg(QString::fromStdString(archive_path.filename().string()));
    cancel_download_.store(false);
    emit modsChanged();

    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    int def_ram = instances_.Config().default_ram_mb;

    mods_thread_ = std::thread([this, archive_path, cf_key, def_ram]() {
        mods::InstalledModpackSpec spec;
        std::string err;

        auto create_dir_cb = [this, def_ram](const mods::InstalledModpackSpec& s) -> std::filesystem::path {
            std::filesystem::path created_dir;
            QMetaObject::invokeMethod(
                this,
                [this, s, def_ram, &created_dir]() {
                    auto& inst = instances_.CreateInstance(
                        s.name, s.mc_version, std::max(def_ram, 4096), s.loader, s.loader_version,
                        s.is_modpack ? instances::InstanceManager::kGroupModpacks : "");
                    created_dir = instances_.InstanceGameDir(inst);
                    emit stateChanged();
                },
                Qt::BlockingQueuedConnection);
            return created_dir;
        };

        bool ok = mods::ModPlatform::InstallModpackArchive(
            archive_path,
            cf_key,
            create_dir_cb,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    mods_status_ = qst;
                    mods_progress_ = std::clamp(pct, 0, 100);
                    emit modsChanged();
                }, Qt::QueuedConnection);
            },
            cancel_download_,
            spec,
            err);

        QMetaObject::invokeMethod(this, [this, ok, spec, err]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            if (ok) {
                mods_status_ = QString::fromStdString("Imported '" + spec.name + "' (" + spec.loader + " " + spec.mc_version + ").");
                notice_banner_ = mods_status_;
                AppendLog("[MODPACK] Imported archive '" + spec.name + "'");
                refreshWorlds();
            } else {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[MODPACK ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
            emit projectDetailsChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::saveSettings(const QString& clientId,
                                const QString& cfApiKey,
                                int ramMb,
                                const QString& customJava,
                                bool showSnapshots,
                                const QString& dependencyPolicy) {
    instances_.Config().ms_client_id = clientId.trimmed().toStdString();
    instances_.Config().cf_api_key = cfApiKey.trimmed().toStdString();
    instances_.Config().default_ram_mb = std::clamp(ramMb, 1024, 32768);
    instances_.Config().custom_java_path = customJava.trimmed().toStdString();
    instances_.Config().show_snapshots = showSnapshots;
    if (!dependencyPolicy.trimmed().isEmpty()) {
        std::string dp = ToLowerAscii(dependencyPolicy.trimmed().toStdString());
        if (dp == "ask" || dp == "always" || dp == "never") {
            instances_.Config().dependency_install_policy = dp;
        }
    }
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Settings saved.");
    emit settingsChanged();
    emit stateChanged();
}

void BlazeBackend::setLauncherBehavior(const QString& onLaunchBehavior,
                                       bool refocusOnExit,
                                       bool showPlaytime,
                                       bool autoOpenLogsOnCrash,
                                       bool showSnapshots,
                                       const QString& dependencyPolicy) {
    auto& cfg = instances_.Config();
    std::string beh = ToLowerAscii(onLaunchBehavior.trimmed().toStdString());
    cfg.on_launch_behavior = (beh == "minimize") ? "minimize" : "stay";
    cfg.refocus_on_exit = refocusOnExit;
    cfg.show_playtime = showPlaytime;
    cfg.auto_open_logs_on_crash = autoOpenLogsOnCrash;
    cfg.show_snapshots = showSnapshots;
    if (!dependencyPolicy.trimmed().isEmpty()) {
        std::string dp = ToLowerAscii(dependencyPolicy.trimmed().toStdString());
        if (dp == "ask" || dp == "always" || dp == "never") {
            cfg.dependency_install_policy = dp;
        }
    }
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Launcher behaviour saved.");
    emit settingsChanged();
    emit stateChanged();
}

void BlazeBackend::setMemoryAndWindowDefaults(int minRamMb,
                                              int maxRamMb,
                                              const QString& extraJvmArgs,
                                              bool fullscreen,
                                              bool customWindowSize,
                                              int windowWidth,
                                              int windowHeight) {
    auto& cfg = instances_.Config();
    cfg.default_ram_mb = std::clamp(maxRamMb, 1024, 32768);
    cfg.default_min_ram_mb = std::clamp(minRamMb, 256, cfg.default_ram_mb);
    cfg.default_extra_jvm_args = extraJvmArgs.trimmed().toStdString();
    cfg.default_fullscreen = fullscreen;
    cfg.default_custom_window_size = customWindowSize;
    cfg.default_window_width = std::clamp(windowWidth, 320, 7680);
    cfg.default_window_height = std::clamp(windowHeight, 240, 4320);
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Memory and window defaults saved.");
    emit settingsChanged();
}

void BlazeBackend::setGlobalLaunchHooks(const QString& preLaunchCmd,
                                        const QString& wrapperCmd,
                                        const QString& postExitCmd) {
    auto& cfg = instances_.Config();
    cfg.default_pre_launch_cmd = preLaunchCmd.trimmed().toStdString();
    cfg.default_wrapper_cmd = wrapperCmd.trimmed().toStdString();
    cfg.default_post_exit_cmd = postExitCmd.trimmed().toStdString();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Global launch hooks saved.");
    emit settingsChanged();
}

void BlazeBackend::setJavaOverride(const QString& customJava) {
    QUrl qurl(customJava);
    QString pathStr = qurl.isLocalFile() ? qurl.toLocalFile() : customJava.trimmed();
    instances_.Config().custom_java_path = pathStr.toStdString();
    instances_.SaveConfig();
    settings_notice_ = pathStr.isEmpty()
                           ? QStringLiteral("Java override cleared (auto-match enabled).")
                           : QStringLiteral("Global Java path saved.");
    emit settingsChanged();
}

void BlazeBackend::setPlatformKeys(const QString& clientId, const QString& cfApiKey) {
    if constexpr (blaze::build_config::kIsOfficialRelease) {
        return;
    }
    instances_.Config().ms_client_id = clientId.trimmed().toStdString();
    instances_.Config().cf_api_key = cfApiKey.trimmed().toStdString();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Authentication and platform keys saved.");
    emit settingsChanged();
}

void BlazeBackend::openDataDir() {
    proc::OpenFolderInExplorer(paths::DataDir());
}

void BlazeBackend::openUrl(const QString& url) {
    proc::OpenUrlInBrowser(url.toStdString());
}

void BlazeBackend::clearLogs() {
    {
        std::lock_guard<std::mutex> lock(pending_logs_mutex_);
        pending_logs_.clear();
    }
    logs_.clear();
    emit logsChanged();
}

void BlazeBackend::clearError() {
    error_banner_.clear();
    emit stateChanged();
}

void BlazeBackend::clearNotice() {
    notice_banner_.clear();
    emit stateChanged();
}

void BlazeBackend::clearProjectDetailsCache() {
    if (!project_details_raw_.isEmpty() || !project_details_error_.isEmpty()) {
        project_details_raw_.clear();
        project_details_error_.clear();
    }
}

void BlazeBackend::trimUiMemory(bool clearPortraits) {
    if (clearPortraits && head_provider_) {
        head_provider_->ClearPortraitCache();
    }
    if (qml_engine_) {
        qml_engine_->collectGarbage();
        qml_engine_->trimComponentCache();
        qml_engine_->collectGarbage();
    }
#ifdef _WIN32
    DWORD num_heaps = GetProcessHeaps(0, nullptr);
    if (num_heaps > 0 && num_heaps <= 128) {
        std::vector<HANDLE> heaps(num_heaps);
        DWORD got = GetProcessHeaps(num_heaps, heaps.data());
        for (DWORD i = 0; i < got && i < num_heaps; ++i) {
            if (heaps[i]) {
                HeapCompact(heaps[i], 0);
            }
        }
    }
#endif
}

void BlazeBackend::selectServer(const QString& id) {
    servers_.SetSelectedServerId(id.toStdString());
    server_crash_mod_alert_.clear();
    emit serversChanged();
    emit serverLogsChanged();
    refreshSelectedServerPlayers();
    refreshSelectedServerContent();
    syncSelectedServerContent();
    refreshServerSnapshots();
    if (snapshot_target_is_server_) {
        refreshInstanceSnapshots();
    }
}

void BlazeBackend::fetchServerPlatformVersions(const QString& platform) {
    QString plat = platform.trimmed();
    if (plat.isEmpty()) plat = QStringLiteral("Paper");

    const bool include_snaps = instances_.Config().show_snapshots;
    std::string cache_key = ToLowerAscii(plat.toStdString()) + (include_snaps ? ":snap" : ":rel");

    // Vanilla uses the already-loaded Mojang manifest directly (no extra network hop)
    if (ToLowerAscii(plat.toStdString()) == "vanilla") {
        std::vector<std::string> vers;
        std::string err;
        servers::ServerManager::FetchAvailablePlatformVersions("Vanilla", manifest_, include_snaps, vers, err);
        QStringList list;
        list.reserve(static_cast<int>(vers.size()));
        for (const auto& v : vers) list.append(QString::fromStdString(v));
        server_platform_versions_pending_.clear();
        server_platform_versions_platform_ = plat;
        server_platform_versions_ = std::move(list);
        server_platform_versions_busy_ = false;
        server_platform_versions_error_ = server_platform_versions_.isEmpty() ? QString::fromStdString(err) : QString();
        emit serverPlatformVersionsChanged();
        return;
    }

    if (auto it = server_platform_versions_cache_.find(cache_key); it != server_platform_versions_cache_.end() && !it->second.isEmpty()) {
        server_platform_versions_pending_.clear();
        server_platform_versions_platform_ = plat;
        server_platform_versions_ = it->second;
        server_platform_versions_busy_ = false;
        server_platform_versions_error_.clear();
        emit serverPlatformVersionsChanged();
        return;
    }

    server_platform_versions_platform_ = plat;
    server_platform_versions_busy_ = true;
    server_platform_versions_error_.clear();
    server_platform_versions_.clear();
    emit serverPlatformVersionsChanged();

    if (server_platform_versions_in_flight_) {
        server_platform_versions_pending_ = plat;
        return;
    }

    StartFetchServerPlatformVersions(plat);
}

void BlazeBackend::StartFetchServerPlatformVersions(const QString& platform) {
    if (server_platform_versions_thread_.joinable()) {
        server_platform_versions_thread_.join();
    }
    server_platform_versions_in_flight_ = true;

    const std::string plat_s = platform.toStdString();
    const bool include_snaps = instances_.Config().show_snapshots;
    const std::string cache_key = ToLowerAscii(plat_s) + (include_snaps ? ":snap" : ":rel");
    const mojang::VersionManifest manifest_copy = manifest_;

    server_platform_versions_thread_ = std::thread([this, platform, plat_s, include_snaps, cache_key, manifest_copy]() {
        std::vector<std::string> vers;
        std::string err;
        bool ok = servers::ServerManager::FetchAvailablePlatformVersions(plat_s, manifest_copy, include_snaps, vers, err);

        QStringList list;
        list.reserve(static_cast<int>(vers.size()));
        for (const auto& v : vers) list.append(QString::fromStdString(v));

        QMetaObject::invokeMethod(this, [this, platform, cache_key, ok, list = std::move(list), err = std::move(err)]() mutable {
            if (ok && !list.isEmpty()) {
                server_platform_versions_cache_[cache_key] = list;
            }
            if (!server_platform_versions_pending_.isEmpty()) {
                QString next_plat = server_platform_versions_pending_;
                server_platform_versions_pending_.clear();
                const bool snaps_now = instances_.Config().show_snapshots;
                std::string next_key = ToLowerAscii(next_plat.toStdString()) + (snaps_now ? ":snap" : ":rel");
                if (auto it = server_platform_versions_cache_.find(next_key); it != server_platform_versions_cache_.end() && !it->second.isEmpty()) {
                    if (server_platform_versions_thread_.joinable()) server_platform_versions_thread_.join();
                    server_platform_versions_in_flight_ = false;
                    server_platform_versions_platform_ = next_plat;
                    server_platform_versions_ = it->second;
                    server_platform_versions_busy_ = false;
                    server_platform_versions_error_.clear();
                    emit serverPlatformVersionsChanged();
                    return;
                }
                StartFetchServerPlatformVersions(next_plat);
                return;
            }

            if (server_platform_versions_thread_.joinable()) {
                server_platform_versions_thread_.join();
            }
            server_platform_versions_in_flight_ = false;

            // Only update active UI list if this response matches the currently selected platform
            if (server_platform_versions_platform_.compare(platform, Qt::CaseInsensitive) == 0) {
                server_platform_versions_ = std::move(list);
                server_platform_versions_busy_ = false;
                server_platform_versions_error_ = ok ? QString() : QString::fromStdString(err);
                emit serverPlatformVersionsChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::createServer(const QString& name,
                                const QString& platform,
                                const QString& mcVersion,
                                int ramMb,
                                int port,
                                bool eulaAccepted,
                                const QString& networkMode) {
    auto& srv = servers_.CreateServer(
        name.trimmed().toStdString(),
        platform.trimmed().toStdString(),
        mcVersion.trimmed().toStdString(),
        ramMb,
        port,
        eulaAccepted);
    std::string mode = ToLowerAscii(networkMode.trimmed().toStdString());
    if (mode != "playit" && mode != "port_forward" && mode != "localhost") mode = "localhost";
    srv.network_mode = mode;
    srv.playit_auto_start = (mode == "playit");
    servers_.Save();
    server_crash_mod_alert_.clear();
    AppendServerLog("[SERVER] Created " + srv.platform + " " + srv.mc_version +
                    " server '" + srv.name + "' on port " + std::to_string(srv.port), srv.id);
    notice_banner_ = QString::fromStdString("Created server '" + srv.name + "' (" + srv.platform + " " + srv.mc_version + ").");
    emit serversChanged();
    emit serverLogsChanged();
    emit stateChanged();
    refreshSelectedServerPlayers();
    refreshSelectedServerContent();
    refreshServerSnapshots();
    refreshServerNetworkInfo();
    if (snapshot_target_is_server_) {
        refreshInstanceSnapshots();
    }
}

void BlazeBackend::deleteSelectedServer() {
    if (server_running_ || server_busy_) return;
    if (const auto* sel = servers_.SelectedServer()) {
        std::string del_id = sel->id;
        servers_.DeleteServer(del_id);
        server_logs_by_id_.erase(del_id);
        server_crash_mod_alert_.clear();
        emit serversChanged();
        emit serverLogsChanged();
        refreshSelectedServerPlayers();
        refreshSelectedServerContent();
        refreshServerSnapshots();
    }
}

void BlazeBackend::saveSelectedServerConfig(const QVariantMap& cfg) {
    auto* srv = servers_.SelectedServer();
    if (!srv) return;
    srv->port = std::clamp(cfg.value("port", srv->port).toInt(), 1024, 65535);
    srv->max_players = std::clamp(cfg.value("maxPlayers", srv->max_players).toInt(), 1, 1000);
    srv->motd = cfg.value("motd", QString::fromStdString(srv->motd)).toString().toStdString();
    srv->gamemode = cfg.value("gamemode", QString::fromStdString(srv->gamemode)).toString().toStdString();
    srv->difficulty = cfg.value("difficulty", QString::fromStdString(srv->difficulty)).toString().toStdString();
    srv->ram_mb = std::clamp(cfg.value("ramMb", srv->ram_mb).toInt(), 1024, 32768);
    if (cfg.contains("ramAllocationMode")) {
        std::string mode = ToLowerAscii(cfg.value("ramAllocationMode").toString().trimmed().toStdString());
        if (mode == "all_in" || mode == "progressive") srv->ram_allocation_mode = mode;
    }
    srv->online_mode = cfg.value("onlineMode", srv->online_mode).toBool();
    srv->eula_accepted = cfg.value("eulaAccepted", srv->eula_accepted).toBool();

    srv->jvm_preset = cfg.value("jvmPreset", QString::fromStdString(srv->jvm_preset)).toString().toStdString();
    srv->custom_jvm_args = cfg.value("customJvmArgs", QString::fromStdString(srv->custom_jvm_args)).toString().toStdString();
    srv->pvp = cfg.value("pvp", srv->pvp).toBool();
    srv->white_list = cfg.value("whiteList", srv->white_list).toBool();
    srv->allow_flight = cfg.value("allowFlight", srv->allow_flight).toBool();
    srv->hardcore = cfg.value("hardcore", srv->hardcore).toBool();
    srv->enable_command_block = cfg.value("enableCommandBlock", srv->enable_command_block).toBool();
    srv->view_distance = std::clamp(cfg.value("viewDistance", srv->view_distance).toInt(), 3, 32);
    srv->simulation_distance = std::clamp(cfg.value("simulationDistance", srv->simulation_distance).toInt(), 3, 32);
    srv->spawn_protection = std::clamp(cfg.value("spawnProtection", srv->spawn_protection).toInt(), 0, 256);
    srv->level_seed = cfg.value("levelSeed", QString::fromStdString(srv->level_seed)).toString().toStdString();
    srv->level_type = cfg.value("levelType", QString::fromStdString(srv->level_type)).toString().toStdString();
    srv->enforce_secure_profile = cfg.value("enforceSecureProfile", srv->enforce_secure_profile).toBool();
    srv->resource_pack = cfg.value("resourcePack", QString::fromStdString(srv->resource_pack)).toString().toStdString();

    servers_.WriteConfigFiles(*srv);
    servers_.Save();
    notice_banner_ = QString::fromStdString("Saved server.properties and JVM settings for '" + srv->name + "'.");
    emit serversChanged();
    emit stateChanged();
}

void BlazeBackend::saveSelectedServerAllProperties(const QVariantMap& props, const QVariantMap& meta) {
    auto* srv = servers_.SelectedServer();
    if (!srv) return;

    if (meta.contains("name")) {
        QString nm = meta.value("name").toString().trimmed();
        if (!nm.isEmpty()) srv->name = nm.toStdString();
    }
    if (meta.contains("ramMb")) srv->ram_mb = std::clamp(meta.value("ramMb").toInt(), 1024, 32768);
    if (meta.contains("ramAllocationMode")) {
        std::string mode = ToLowerAscii(meta.value("ramAllocationMode").toString().trimmed().toStdString());
        if (mode == "all_in" || mode == "progressive") srv->ram_allocation_mode = mode;
    }
    if (meta.contains("jvmPreset")) srv->jvm_preset = meta.value("jvmPreset").toString().toStdString();
    if (meta.contains("customJvmArgs")) srv->custom_jvm_args = meta.value("customJvmArgs").toString().toStdString();
    if (meta.contains("eulaAccepted")) srv->eula_accepted = meta.value("eulaAccepted").toBool();
    if (meta.contains("networkMode")) {
        std::string nm = ToLowerAscii(meta.value("networkMode").toString().trimmed().toStdString());
        if (nm == "playit" || nm == "port_forward" || nm == "localhost") {
            srv->network_mode = nm;
            if (nm == "playit") {
                srv->playit_auto_start = true;
                if (port_forward_server_id_.toStdString() == srv->id &&
                    port_forward_state_ != QStringLiteral("idle")) {
                    stopPortForwarding();
                }
            } else {
                srv->playit_auto_start = false;
                if (server_tunnel_server_id_.toStdString() == srv->id &&
                    server_tunnel_state_ != QStringLiteral("offline")) {
                    stopPlayitTunnel();
                }
                if (nm != "port_forward" &&
                    port_forward_server_id_.toStdString() == srv->id &&
                    port_forward_state_ != QStringLiteral("idle")) {
                    stopPortForwarding();
                }
            }
        }
    }
    if (meta.contains("playitAutoStart") && srv->network_mode == "playit") {
        srv->playit_auto_start = meta.value("playitAutoStart").toBool();
    }
    bool auto_sync_turned_on = false;
    std::string sync_source_inst_id;
    if (meta.contains("autoSyncFromInstance")) {
        const bool next_auto = meta.value("autoSyncFromInstance").toBool();
        if (next_auto && !srv->auto_sync_from_instance && !srv->source_instance_id.empty()) {
            auto_sync_turned_on = true;
            sync_source_inst_id = srv->source_instance_id;
        }
        srv->auto_sync_from_instance = next_auto;
    }

    std::map<std::string, std::string> pmap;
    for (auto it = props.cbegin(); it != props.cend(); ++it) {
        pmap[it.key().toStdString()] = it.value().toString().toStdString();
    }

    auto get_str = [&](const std::string& k, const std::string& def) {
        auto it = pmap.find(k);
        return it != pmap.end() ? it->second : def;
    };
    auto get_bool = [&](const std::string& k, bool def) {
        auto it = pmap.find(k);
        if (it == pmap.end()) return def;
        std::string v = it->second;
        for (char& c : v) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        return v == "true" || v == "1";
    };
    auto get_int = [&](const std::string& k, int def, int lo, int hi) {
        auto it = pmap.find(k);
        if (it == pmap.end()) return def;
        try {
            return std::clamp(std::stoi(it->second), lo, hi);
        } catch (...) {
            return def;
        }
    };

    srv->port = get_int("server-port", srv->port, 1024, 65535);
    srv->max_players = get_int("max-players", srv->max_players, 1, 1000);
    srv->motd = get_str("motd", srv->motd);
    srv->gamemode = get_str("gamemode", srv->gamemode);
    srv->difficulty = get_str("difficulty", srv->difficulty);
    srv->online_mode = get_bool("online-mode", srv->online_mode);
    srv->pvp = get_bool("pvp", srv->pvp);
    srv->white_list = get_bool("white-list", srv->white_list);
    srv->allow_flight = get_bool("allow-flight", srv->allow_flight);
    srv->hardcore = get_bool("hardcore", srv->hardcore);
    srv->enable_command_block = get_bool("enable-command-block", srv->enable_command_block);
    srv->view_distance = get_int("view-distance", srv->view_distance, 3, 32);
    srv->simulation_distance = get_int("simulation-distance", srv->simulation_distance, 3, 32);
    srv->spawn_protection = get_int("spawn-protection", srv->spawn_protection, 0, 256);
    srv->level_seed = get_str("level-seed", srv->level_seed);
    srv->level_type = get_str("level-type", srv->level_type);
    srv->enforce_secure_profile = get_bool("enforce-secure-profile", srv->enforce_secure_profile);
    srv->resource_pack = get_str("resource-pack", srv->resource_pack);

    std::string err;
    if (!servers::ServerManager::WriteAllProperties(servers_.ServerDir(*srv), pmap, srv->eula_accepted, err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return;
    }
    servers_.Save();
    notice_banner_ = QString::fromStdString("Saved all settings & server.properties for '" + srv->name + "'.");
    emit serversChanged();
    emit stateChanged();
    if (auto_sync_turned_on && !sync_source_inst_id.empty()) {
        AutoSyncLinkedServersForInstance(sync_source_inst_id);
    }
}

void BlazeBackend::setSelectedServerIcon(const QString& fileUrlOrPath) {
    const auto* srv = servers_.SelectedServer();
    if (!srv || fileUrlOrPath.trimmed().isEmpty()) return;

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    QImage img(local_str);
    if (img.isNull()) {
        error_banner_ = QStringLiteral("Could not load selected image for server-icon.png.");
        emit stateChanged();
        return;
    }

    // Center-crop to square and scale to exact 64x64 PNG as strictly required by Minecraft servers
    const int side = std::min(img.width(), img.height());
    QImage cropped = img.copy((img.width() - side) / 2, (img.height() - side) / 2, side, side);
    QImage scaled = cropped.scaled(64, 64, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                        .convertToFormat(QImage::Format_RGBA8888);

    auto dst = servers_.ServerDir(*srv) / "server-icon.png";
    std::error_code ec;
    std::filesystem::create_directories(dst.parent_path(), ec);
    if (!scaled.save(QString::fromStdString(dst.string()), "PNG")) {
        error_banner_ = QStringLiteral("Failed to save server-icon.png.");
        emit stateChanged();
        return;
    }

    ++server_icon_rev_;
    notice_banner_ = QStringLiteral("Updated server-icon.png (64x64 PNG).");
    emit serversChanged();
    emit stateChanged();
}

void BlazeBackend::clearSelectedServerIcon() {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    std::error_code ec;
    std::filesystem::remove(servers_.ServerDir(*srv) / "server-icon.png", ec);
    ++server_icon_rev_;
    notice_banner_ = QStringLiteral("Reset server icon to default.");
    emit serversChanged();
    emit stateChanged();
}

namespace {

bool ResolveSafeServerSubpath(const std::filesystem::path& srv_root,
                              const std::string& rel_raw,
                              std::filesystem::path& out_abs) {
    std::error_code ec;
    auto canon_root = std::filesystem::weakly_canonical(srv_root, ec);
    std::string rel = rel_raw;
    std::replace(rel.begin(), rel.end(), '\\', '/');
    while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
    if (rel.find("..") != std::string::npos) return false;
    auto target = rel.empty() ? canon_root : std::filesystem::weakly_canonical(canon_root / rel, ec);
    auto root_str = canon_root.generic_string();
    auto tgt_str = target.generic_string();
    if (tgt_str != root_str && tgt_str.rfind(root_str + "/", 0) != 0) return false;
    out_abs = target;
    return true;
}

bool IsEditableServerTextExt(const std::string& fname) {
    auto dot = fname.rfind('.');
    if (dot == std::string::npos) return false;
    std::string ext = fname.substr(dot + 1);
    for (char& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    static const std::unordered_set<std::string> kExts = {
        "properties", "txt", "json", "json5", "yml", "yaml", "toml", "cfg", "conf",
        "ini", "log", "md", "mcmeta", "snbt", "js", "zs", "bat", "sh", "xml", "csv"
    };
    return kExts.count(ext) > 0;
}

std::string DecompressGzipBytes(const std::string& gz) {
    if (gz.size() < 18 || static_cast<unsigned char>(gz[0]) != 0x1F || static_cast<unsigned char>(gz[1]) != 0x8B) {
        return {};
    }
    size_t pos = 10;
    unsigned char flg = static_cast<unsigned char>(gz[3]);
    if (flg & 0x04) { // FEXTRA
        if (pos + 2 > gz.size()) return {};
        uint16_t xlen = static_cast<uint16_t>(static_cast<unsigned char>(gz[pos]) |
                                              (static_cast<unsigned char>(gz[pos + 1]) << 8));
        pos += 2 + xlen;
    }
    if (flg & 0x08) { // FNAME
        while (pos < gz.size() && gz[pos] != '\0') ++pos;
        ++pos;
    }
    if (flg & 0x10) { // FCOMMENT
        while (pos < gz.size() && gz[pos] != '\0') ++pos;
        ++pos;
    }
    if (flg & 0x02) pos += 2; // FHCRC
    if (pos + 8 >= gz.size()) return {};

    size_t comp_len = gz.size() - pos - 8;
    size_t out_len = 0;
    void* raw = tinfl_decompress_mem_to_heap(gz.data() + pos, comp_len, &out_len, 0);
    if (!raw) return {};
    // Cap returned log display at 1.5 MB to keep UI snappy
    const size_t cap = std::min<size_t>(out_len, 1500000);
    std::string out(static_cast<const char*>(raw), cap);
    mz_free(raw);
    return out;
}

} // namespace

QVariantList BlazeBackend::listServerFiles(const QString& relDir) const {
    QVariantList out;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return out;

    auto root = servers_.ServerDir(*srv);
    std::filesystem::path dir;
    if (!ResolveSafeServerSubpath(root, relDir.toStdString(), dir)) return out;

    std::error_code ec;
    if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) return out;

    struct Row {
        std::string name;
        std::string rel;
        bool is_dir = false;
        uint64_t size = 0;
        bool is_text = false;
        std::string modified_at;
    };
    std::vector<Row> rows;
    for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
        std::string fn = entry.path().filename().string();
        if (fn == ".blaze-snapshots") continue;
        auto rel = std::filesystem::relative(entry.path(), root, ec);
        if (ec) continue;
        Row r;
        r.name = fn;
        r.rel = rel.generic_string();
        r.is_dir = entry.is_directory(ec);
        r.size = r.is_dir ? 0 : entry.file_size(ec);
        r.is_text = !r.is_dir && IsEditableServerTextExt(fn) && r.size <= 2 * 1024 * 1024;
        std::error_code tec;
        auto ftime = entry.last_write_time(tec);
        if (!tec) {
            auto sctp = std::chrono::time_point_cast<std::chrono::system_clock::duration>(
                ftime - std::filesystem::file_time_type::clock::now() + std::chrono::system_clock::now());
            std::time_t tt = std::chrono::system_clock::to_time_t(sctp);
            std::tm local_tm{};
#ifdef _WIN32
            localtime_s(&local_tm, &tt);
#else
            localtime_r(&tt, &local_tm);
#endif
            std::ostringstream oss;
            oss << std::put_time(&local_tm, "%Y-%m-%d %H:%M");
            r.modified_at = oss.str();
        }
        rows.push_back(std::move(r));
    }

    std::sort(rows.begin(), rows.end(), [](const Row& a, const Row& b) {
        if (a.is_dir != b.is_dir) return a.is_dir;
        std::string la = a.name, lb = b.name;
        for (char& c : la) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        for (char& c : lb) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        return la < lb;
    });

    const std::string ignore_pat = EffectiveSnapshotIgnorePatternsForServer(*srv);
    for (const auto& r : rows) {
        QVariantMap m;
        m["name"] = QString::fromStdString(r.name);
        m["relPath"] = QString::fromStdString(r.rel);
        m["isDir"] = r.is_dir;
        m["sizeBytes"] = static_cast<qint64>(r.size);
        m["isText"] = r.is_text;
        m["modifiedAt"] = QString::fromStdString(r.modified_at);
        const std::string probe = r.is_dir ? (r.rel + "/__probe__") : r.rel;
        m["snapshotIgnored"] = instances::SnapshotManager::IsPathIgnored(probe, ignore_pat);
        out.append(m);
    }
    return out;
}

QString BlazeBackend::readServerTextFile(const QString& relPath) const {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return {};
    std::filesystem::path target;
    if (!ResolveSafeServerSubpath(servers_.ServerDir(*srv), relPath.toStdString(), target)) return {};
    std::error_code ec;
    if (!std::filesystem::is_regular_file(target, ec) || std::filesystem::file_size(target, ec) > 2 * 1024 * 1024) {
        return {};
    }
    std::ifstream ifs(target, std::ios::binary);
    if (!ifs) return {};
    std::string content((std::istreambuf_iterator<char>(ifs)), {});
    return QString::fromUtf8(content.data(), static_cast<qsizetype>(content.size()));
}

bool BlazeBackend::writeServerTextFile(const QString& relPath, const QString& content) {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return false;
    std::filesystem::path target;
    if (!ResolveSafeServerSubpath(servers_.ServerDir(*srv), relPath.toStdString(), target)) return false;
    std::ofstream ofs(target, std::ios::binary | std::ios::trunc);
    if (!ofs) {
        error_banner_ = QStringLiteral("Failed to write file.");
        emit stateChanged();
        return false;
    }
    QByteArray utf8 = content.toUtf8();
    ofs.write(utf8.constData(), utf8.size());
    notice_banner_ = QString("Saved %1.").arg(relPath);
    emit serversChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::createServerFolder(const QString& relDir, const QString& folderName) {
    const auto* srv = servers_.SelectedServer();
    QString clean = folderName.trimmed();
    if (!srv || clean.isEmpty() || clean.contains('/') || clean.contains('\\') || clean.contains("..")) return false;
    std::string combined = relDir.trimmed().isEmpty() ? clean.toStdString()
                                                      : (relDir.trimmed().toStdString() + "/" + clean.toStdString());
    std::filesystem::path target;
    if (!ResolveSafeServerSubpath(servers_.ServerDir(*srv), combined, target)) return false;
    std::error_code ec;
    return std::filesystem::create_directories(target, ec);
}

bool BlazeBackend::deleteServerFile(const QString& relPath) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before deleting server files.");
        emit stateChanged();
        return false;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv || relPath.trimmed().isEmpty()) return false;
    std::filesystem::path target;
    if (!ResolveSafeServerSubpath(servers_.ServerDir(*srv), relPath.toStdString(), target)) return false;
    if (target == servers_.ServerDir(*srv)) return false;
    std::error_code ec;
    std::filesystem::remove_all(target, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Could not delete file: " + ec.message());
        emit stateChanged();
        return false;
    }
    refreshSelectedServerContent();
    refreshSelectedServerPlayers();
    return true;
}

void BlazeBackend::openServerPathInOs(const QString& relPath) {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    std::filesystem::path target;
    if (!ResolveSafeServerSubpath(servers_.ServerDir(*srv), relPath.toStdString(), target)) return;
    std::error_code ec;
    if (std::filesystem::is_regular_file(target, ec)) {
        proc::OpenFolderInExplorer(target.parent_path());
    } else {
        proc::OpenFolderInExplorer(target);
    }
}

QVariantList BlazeBackend::listServerLogFiles() const {
    QVariantList out;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return out;

    auto logs_dir = servers_.ServerDir(*srv) / "logs";
    std::error_code ec;
    if (!std::filesystem::exists(logs_dir, ec) || !std::filesystem::is_directory(logs_dir, ec)) return out;

    struct LRow {
        std::string name;
        uint64_t size = 0;
        std::filesystem::file_time_type mtime{};
    };
    std::vector<LRow> rows;
    for (const auto& entry : std::filesystem::directory_iterator(logs_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = fn;
        for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        bool ok = (low.size() > 4 && low.substr(low.size() - 4) == ".log") ||
                  (low.size() > 7 && low.substr(low.size() - 7) == ".log.gz");
        if (!ok) continue;
        rows.push_back({fn, entry.file_size(ec), entry.last_write_time(ec)});
    }

    std::sort(rows.begin(), rows.end(), [](const LRow& a, const LRow& b) {
        if (a.name == "latest.log") return true;
        if (b.name == "latest.log") return false;
        return a.mtime > b.mtime;
    });

    for (const auto& r : rows) {
        QVariantMap m;
        m["name"] = QString::fromStdString(r.name);
        m["sizeKb"] = static_cast<int>((r.size + 1023ULL) / 1024ULL);
        out.append(m);
    }
    return out;
}

QString BlazeBackend::readServerLogFile(const QString& fileName) const {
    const auto* srv = servers_.SelectedServer();
    QString clean = fileName.trimmed();
    if (!srv || clean.isEmpty() || clean.contains('/') || clean.contains('\\') || clean.contains("..")) return {};

    auto target = servers_.ServerDir(*srv) / "logs" / clean.toStdString();
    std::error_code ec;
    if (!std::filesystem::is_regular_file(target, ec)) return {};

    std::ifstream ifs(target, std::ios::binary);
    if (!ifs) return {};
    std::string raw((std::istreambuf_iterator<char>(ifs)), {});

    if (clean.endsWith(QStringLiteral(".gz"), Qt::CaseInsensitive)) {
        std::string text = DecompressGzipBytes(raw);
        return QString::fromUtf8(text.data(), static_cast<qsizetype>(text.size()));
    }
    if (raw.size() > 1500000) {
        raw = raw.substr(raw.size() - 1500000);
    }
    return QString::fromUtf8(raw.data(), static_cast<qsizetype>(raw.size()));
}

namespace {

std::string StripDisabledLower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    if (s.size() > 9 && s.compare(s.size() - 9, 9, ".disabled") == 0) {
        s.resize(s.size() - 9);
    }
    return s;
}

void SyncInstanceModsToServerIncremental(const std::filesystem::path& inst_dir,
                                         const std::filesystem::path& srv_dir,
                                         const std::string& srv_platform,
                                         const std::vector<std::string>& removed_files,
                                         int& out_copied,
                                         int& out_removed,
                                         int& out_skipped_client,
                                         bool& out_needs_meta_lookup) {
    out_copied = 0;
    out_removed = 0;
    out_skipped_client = 0;
    out_needs_meta_lookup = false;

    if (!servers::ServerManager::IsModdedPlatform(srv_platform)) return;

    std::error_code ec;
    const auto inst_mods = inst_dir / "mods";
    const auto srv_mods = srv_dir / "mods";
    if (!std::filesystem::exists(inst_mods, ec) || !std::filesystem::is_directory(inst_mods, ec)) return;
    std::filesystem::create_directories(srv_mods, ec);

    // 1. Analyze enabled instance mods (3-layer client-only filter)
    const auto analyzed = servers::ServerManager::AnalyzeInstanceModsForServer(inst_dir, true);

    // 2. Load source instance manifest & server manifest so icons/titles/authors travel immediately
    const auto inst_manifest = mods::ModPlatform::LoadContentManifest(inst_dir);
    std::unordered_map<std::string, mods::InstalledContentMeta> inst_meta_by_base;
    for (const auto& entry : inst_manifest) {
        if (entry.category == "mods" && !entry.file_name.empty()) {
            inst_meta_by_base[StripDisabledLower(entry.file_name)] = entry;
        }
    }

    auto srv_manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
    std::unordered_map<std::string, size_t> srv_meta_idx;
    for (size_t i = 0; i < srv_manifest.size(); ++i) {
        if (srv_manifest[i].category == "mods" && !srv_manifest[i].file_name.empty()) {
            srv_meta_idx[StripDisabledLower(srv_manifest[i].file_name)] = i;
        }
    }
    bool manifest_dirty = false;

    // 3. Copy or update compatible mods (skipping client-only and server-disabled mods)
    for (const auto& m : analyzed) {
        if (m.client_only) {
            ++out_skipped_client;
            continue;
        }
        const auto src = inst_mods / m.file_name;
        if (!std::filesystem::exists(src, ec)) continue;

        const auto dst_disabled = srv_mods / (m.file_name + ".disabled");
        if (std::filesystem::exists(dst_disabled, ec)) {
            // Respect explicit disable on the server side
            continue;
        }

        const auto dst = srv_mods / m.file_name;
        bool need_copy = true;
        if (std::filesystem::exists(dst, ec)) {
            const auto src_sz = std::filesystem::file_size(src, ec);
            const auto dst_sz = std::filesystem::file_size(dst, ec);
            if (!ec && src_sz == dst_sz) {
                const auto src_mt = std::filesystem::last_write_time(src, ec);
                const auto dst_mt = std::filesystem::last_write_time(dst, ec);
                if (!ec && dst_mt >= src_mt) {
                    need_copy = false;
                }
            }
        }
        if (need_copy) {
            std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
            if (!ec) ++out_copied;
        }

        const std::string base = StripDisabledLower(m.file_name);
        auto im_it = inst_meta_by_base.find(base);
        auto sm_it = srv_meta_idx.find(base);
        if (im_it != inst_meta_by_base.end()) {
            if (sm_it == srv_meta_idx.end()) {
                mods::InstalledContentMeta copy_meta = im_it->second;
                copy_meta.category = "mods";
                copy_meta.file_name = m.file_name;
                copy_meta.pinned = false;
                srv_meta_idx[base] = srv_manifest.size();
                srv_manifest.push_back(std::move(copy_meta));
                manifest_dirty = true;
            } else {
                auto& dst_meta = srv_manifest[sm_it->second];
                if (dst_meta.icon_url.empty() && !im_it->second.icon_url.empty()) {
                    dst_meta.icon_url = im_it->second.icon_url;
                    manifest_dirty = true;
                }
                if (dst_meta.title.empty() && !im_it->second.title.empty()) {
                    dst_meta.title = im_it->second.title;
                    manifest_dirty = true;
                }
                if (dst_meta.author.empty() && !im_it->second.author.empty()) {
                    dst_meta.author = im_it->second.author;
                    manifest_dirty = true;
                }
                if (dst_meta.project_id.empty() && !im_it->second.project_id.empty()) {
                    dst_meta.platform = im_it->second.platform;
                    dst_meta.project_id = im_it->second.project_id;
                    dst_meta.slug = im_it->second.slug;
                    dst_meta.version_id = im_it->second.version_id;
                    dst_meta.version_number = im_it->second.version_number;
                    manifest_dirty = true;
                }
            }
        } else if (sm_it == srv_meta_idx.end() || srv_manifest[sm_it->second].icon_url.empty()) {
            out_needs_meta_lookup = true;
        }
    }

    // 4. Remove explicitly removed/disabled mods & any mod currently .disabled in the instance
    std::unordered_set<std::string> remove_bases;
    for (const auto& rf : removed_files) {
        std::string b = StripDisabledLower(rf);
        if (!b.empty()) remove_bases.insert(std::move(b));
    }
    for (const auto& entry : std::filesystem::directory_iterator(inst_mods, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = fn;
        for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (low.size() > 13 && low.compare(low.size() - 13, 13, ".jar.disabled") == 0) {
            remove_bases.insert(StripDisabledLower(fn));
        }
    }

    if (!remove_bases.empty()) {
        for (const auto& entry : std::filesystem::directory_iterator(srv_mods, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            const std::string base = StripDisabledLower(entry.path().filename().string());
            if (remove_bases.count(base) > 0) {
                std::filesystem::remove(entry.path(), ec);
                if (!ec) ++out_removed;
            }
        }
        const size_t before = srv_manifest.size();
        srv_manifest.erase(
            std::remove_if(srv_manifest.begin(), srv_manifest.end(), [&](const mods::InstalledContentMeta& e) {
                return e.category == "mods" && remove_bases.count(StripDisabledLower(e.file_name)) > 0;
            }),
            srv_manifest.end());
        if (srv_manifest.size() != before) manifest_dirty = true;
    }

    if (manifest_dirty) {
        mods::ModPlatform::SaveContentManifest(srv_dir, srv_manifest);
    }
}

} // namespace

void BlazeBackend::startSelectedServer() {
    if (server_running_ || server_busy_) return;
    auto* srv_ptr = servers_.SelectedServer();
    if (!srv_ptr) return;

    if (!srv_ptr->eula_accepted) {
        error_banner_ = QStringLiteral("Accept the Minecraft EULA in Properties before starting the server.");
        emit stateChanged();
        return;
    }

    servers_.WriteConfigFiles(*srv_ptr);
    if (server_thread_.joinable()) server_thread_.join();

    servers::ServerInstance srv_copy = *srv_ptr;
    auto srv_dir = servers_.ServerDir(srv_copy);
    auto manifest_copy = manifest_;
    auto runtimes_copy = java_runtimes_;
    std::string custom_java = instances_.Config().custom_java_path;
    std::filesystem::path auto_sync_inst_dir;
    std::string auto_sync_inst_name;
    if (srv_copy.auto_sync_from_instance && !srv_copy.source_instance_id.empty() &&
        servers::ServerManager::IsModdedPlatform(srv_copy.platform)) {
        if (const auto* src_inst = instances_.FindById(srv_copy.source_instance_id)) {
            auto_sync_inst_dir = instances_.InstanceGameDir(*src_inst);
            auto_sync_inst_name = src_inst->name;
        }
    }

    {
        std::lock_guard<std::mutex> slock(server_session_logs_mutex_);
        server_session_logs_.clear();
    }
    server_crash_mod_alert_.clear();
    server_online_players_.clear();
    server_ready_for_players_ = false;
    server_busy_ = true;
    cancel_server_.store(false);
    server_status_ = QStringLiteral("Preparing server...");
    emit serversChanged();
    emit serverPlayersChanged();

    AppendServerLog("[SERVER] Preparing '" + srv_copy.name + "' (" + srv_copy.platform + " " + srv_copy.mc_version + ")...", srv_copy.id);

    server_thread_ = std::thread([this, srv_copy, srv_dir, manifest_copy, runtimes_copy, custom_java, auto_sync_inst_dir, auto_sync_inst_name]() mutable {
        const std::string sid_log = srv_copy.id;
        auto set_srv_status = [this](const std::string& st) {
            QString qst = QString::fromStdString(st);
            QMetaObject::invokeMethod(this, [this, qst]() {
                server_status_ = qst;
                emit serversChanged();
            }, Qt::QueuedConnection);
        };

        auto fail_srv = [this, sid_log](const std::string& err) {
            AppendServerLog("[ERROR] " + err, sid_log);
            QString qerr = QString::fromStdString(err);
            QMetaObject::invokeMethod(this, [this, qerr]() {
                server_busy_ = false;
                server_status_.clear();
                error_banner_ = qerr;
                emit serversChanged();
                emit stateChanged();
            }, Qt::QueuedConnection);
        };

        if (!auto_sync_inst_dir.empty()) {
            set_srv_status("Auto-syncing mods from '" + auto_sync_inst_name + "'...");
            int copied = 0, removed = 0, skipped = 0;
            bool needs_lookup = false;
            SyncInstanceModsToServerIncremental(auto_sync_inst_dir, srv_dir, srv_copy.platform, {},
                                                copied, removed, skipped, needs_lookup);
            if (copied > 0 || removed > 0) {
                AppendServerLog("[SYNC] Auto-synced mods from '" + auto_sync_inst_name + "' (+" +
                                std::to_string(copied) + " added/updated, -" + std::to_string(removed) +
                                " removed, " + std::to_string(skipped) + " client-only skipped).", sid_log);
                QMetaObject::invokeMethod(this, [this, sid_log, needs_lookup]() {
                    if (const auto* cur = servers_.SelectedServer(); cur && cur->id == sid_log) {
                        refreshSelectedServerContent();
                        if (needs_lookup) syncSelectedServerContent();
                    }
                }, Qt::QueuedConnection);
            }
        }

        int req_java_major = 21;
        std::string java_comp = "java-runtime-delta";
        servers::ServerManager::InferJavaRequirement(srv_copy.mc_version, manifest_copy, req_java_major, java_comp);

        std::string err;
        auto matched_java = mojang::JavaFinder::SelectBest(runtimes_copy, req_java_major, custom_java);
        if (!matched_java) {
            set_srv_status("Downloading official Java " + std::to_string(req_java_major) + " runtime for server...");
            std::filesystem::path dl_java;
            if (!mojang::GameDownloader::DownloadManagedJava(java_comp, nullptr, cancel_server_, dl_java, err)) {
                fail_srv("Could not install Java " + std::to_string(req_java_major) + " for server: " + err);
                return;
            }
            matched_java = mojang::JavaFinder::InspectJava(dl_java);
            if (!matched_java) {
                fail_srv("Downloaded Java runtime could not be verified.");
                return;
            }
        }

        std::filesystem::path java_exe = matched_java->executable;
        std::error_code ec;
        if (java_exe.filename() == "javaw.exe") {
            auto console_java = java_exe.parent_path() / "java.exe";
            if (std::filesystem::exists(console_java, ec)) java_exe = console_java;
        }

        std::vector<std::string> launch_args;
        if (!servers::ServerManager::EnsureServerPrepared(
                srv_copy,
                srv_dir,
                manifest_copy,
                java_exe,
                matched_java->major_version,
                set_srv_status,
                [this, sid_log](const std::string& line) { AppendServerLog(line, sid_log); },
                cancel_server_,
                launch_args,
                err)) {
            fail_srv(err);
            return;
        }

        // Clean up any stale orphaned server PID recorded from an earlier abrupt crash before launching
        const auto pid_file = srv_dir / ".blaze-server.pid";
        {
            std::error_code pid_ec;
            if (std::filesystem::exists(pid_file, pid_ec)) {
                uint32_t stale_pid = 0;
                if (std::ifstream pifs(pid_file); pifs >> stale_pid && stale_pid > 0) {
                    if (proc::TerminateStaleJavaProcess(stale_pid)) {
                        AppendServerLog("[SERVER] Cleaned up orphaned server process (PID " + std::to_string(stale_pid) + ") from a previous session.", sid_log);
                    }
                }
                std::filesystem::remove(pid_file, pid_ec);
            }
        }

        const std::string alloc_label = (srv_copy.ram_allocation_mode == "all_in") ? "all-in" : "progressive";
        AppendServerLog("[SERVER] Launching with Java " + std::to_string(matched_java->major_version) +
                        " (" + srv_copy.jvm_preset + " preset, " + std::to_string(srv_copy.ram_mb) + " MB " + alloc_label + "): " + java_exe.string(), sid_log);
        bool started = server_process_.Start(
            java_exe,
            launch_args,
            srv_dir,
            [this, sid_log](const std::string& line) {
                AppendServerLog(line, sid_log);
            },
            [this, sid_exited = srv_copy.id, sname = srv_copy.name, sdir = srv_dir, pid_file, is_modded = servers::ServerManager::IsModdedPlatform(srv_copy.platform)](int exit_code) {
                std::error_code rm_ec;
                std::filesystem::remove(pid_file, rm_ec);
                AppendServerLog("[SERVER] '" + sname + "' stopped (exit code " + std::to_string(exit_code) + ").", sid_exited);

                // Inspect recent logs for client-only mod crashes on dedicated servers
                servers::ClientCrashModDetection crash_det;
                if (is_modded && exit_code != 0) {
                    std::vector<std::string> logs_copy;
                    {
                        std::lock_guard<std::mutex> slock(server_session_logs_mutex_);
                        logs_copy = server_session_logs_;
                    }
                    crash_det = servers::ServerManager::DetectClientOnlyCrashMod(sdir, logs_copy);
                    if (crash_det.found) {
                        AppendServerLog("[BLAZE] Detected client-only mod crash caused by '" +
                                        crash_det.mod_name + "' (" + crash_det.mod_file + ").", sid_exited);
                    }
                }

                QVariantMap alert;
                if (crash_det.found) {
                    alert["found"] = true;
                    alert["modFile"] = QString::fromStdString(crash_det.mod_file);
                    alert["modId"] = QString::fromStdString(crash_det.mod_id);
                    alert["modName"] = QString::fromStdString(crash_det.mod_name);
                    alert["reason"] = QString::fromStdString(crash_det.reason);
                }

                QMetaObject::invokeMethod(this, [this, alert, sid_exited]() {
                    server_stats_timer_.stop();
                    server_running_ = false;
                    server_ready_for_players_ = false;
                    running_server_id_.clear();
                    server_status_.clear();
                    server_online_players_.clear();
                    server_telemetry_.clear();
                    server_crash_mod_alert_ = alert;
                    if (server_tunnel_server_id_.toStdString() == sid_exited &&
                        server_tunnel_state_ != QStringLiteral("offline")) {
                        stopPlayitTunnel();
                    }
                    if (port_forward_server_id_.toStdString() == sid_exited &&
                        port_forward_state_ != QStringLiteral("idle")) {
                        stopPortForwarding();
                    }
                    UpdateDiscordPresence();
                    emit serversChanged();
                    emit serverTelemetryChanged();
                    emit serverPlayersChanged();
                    refreshSelectedServerPlayers();
                }, Qt::QueuedConnection);
            },
            err,
            /*kill_on_parent_exit=*/true);

        if (started && server_process_.Pid() > 0) {
            std::ofstream pofs(pid_file, std::ios::trunc);
            if (pofs) pofs << server_process_.Pid();
        }

        if (!started) {
            fail_srv(err);
            return;
        }

        QMetaObject::invokeMethod(this, [this, sid = srv_copy.id, port = srv_copy.port, ram = srv_copy.ram_mb, maxp = srv_copy.max_players, net_mode = srv_copy.network_mode, auto_playit = (srv_copy.network_mode == "playit" || srv_copy.playit_auto_start)]() {
            server_busy_ = false;
            server_running_ = true;
            server_ready_for_players_ = false;
            running_server_id_ = QString::fromStdString(sid);
            server_status_ = QString("Listening on localhost:%1").arg(port);
            server_started_epoch_sec_ = std::chrono::duration_cast<std::chrono::seconds>(
                                            std::chrono::steady_clock::now().time_since_epoch())
                                            .count();
            QVariantMap tel;
            tel["ramMb"] = 0;
            tel["maxRamMb"] = ram;
            tel["cpuPercent"] = 0.0;
            tel["uptimeText"] = QStringLiteral("0m 00s");
            tel["onlineCount"] = 0;
            tel["maxPlayers"] = maxp;
            tel["ready"] = false;
            server_telemetry_ = tel;
            server_stats_timer_.start();
            UpdateDiscordPresence();
            emit serversChanged();
            emit serverTelemetryChanged();
            refreshServerNetworkInfo();
            if (auto_playit && server_tunnel_state_ == QStringLiteral("offline")) {
                startPlayitTunnel();
            } else if (net_mode == "port_forward") {
                startPortForwarding();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::stopServerGracefully() {
    if (!server_running_) return;
    AppendServerLog("> stop", running_server_id_.toStdString());
    server_status_ = QStringLiteral("Saving chunks and stopping...");
    emit serversChanged();
    server_process_.WriteStdin("stop");
}

void BlazeBackend::killServer() {
    if (server_busy_) {
        cancel_server_.store(true);
    }
    if (server_running_) {
        AppendServerLog("[SERVER] Force-killing server process...", running_server_id_.toStdString());
        server_process_.Stop();
    }
}

void BlazeBackend::startPlayitTunnel() {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    if (server_tunnel_state_ == QStringLiteral("downloading") ||
        server_tunnel_state_ == QStringLiteral("claiming") ||
        server_tunnel_state_ == QStringLiteral("configuring") ||
        server_tunnel_state_ == QStringLiteral("connecting") ||
        server_tunnel_state_ == QStringLiteral("online")) {
        return;
    }

    if (playit_thread_.joinable()) {
        cancel_playit_.store(true);
        playit_process_.Stop();
        playit_thread_.join();
    }

    const std::string srv_id = srv->id;
    const std::string srv_name = srv->name;
    const int srv_port = srv->port;
    const std::string saved_tunnel_id = srv->playit_tunnel_id;

    cancel_playit_.store(false);
    server_tunnel_server_id_ = QString::fromStdString(srv_id);
    server_tunnel_address_.clear();
    server_tunnel_state_ = QStringLiteral("downloading");
    server_tunnel_status_ = QStringLiteral("Preparing playit.gg tunnel...");
    server_tunnel_error_.clear();
    server_tunnel_claim_url_.clear();
    server_tunnel_existing_tunnels_.clear();
    emit serverTunnelChanged();

    const bool auto_reuse_tunnel = instances_.Config().auto_reuse_playit_tunnel;
    std::unordered_set<std::string> other_server_tunnels;
    for (const auto& other : servers_.Servers()) {
        if (other.id != srv_id && !other.playit_tunnel_id.empty()) {
            other_server_tunnels.insert(other.playit_tunnel_id);
        }
    }

    playit_thread_ = std::thread([this, srv_id, srv_name, srv_port, saved_tunnel_id, auto_reuse_tunnel, other_server_tunnels = std::move(other_server_tunnels)]() {
        auto set_state = [this](const QString& st, const QString& msg, const QString& claim = QString()) {
            QMetaObject::invokeMethod(this, [this, st, msg, claim]() {
                server_tunnel_state_ = st;
                server_tunnel_status_ = msg;
                if (!claim.isNull()) server_tunnel_claim_url_ = claim;
                emit serverTunnelChanged();
            }, Qt::QueuedConnection);
        };

        auto fail_tunnel = [this, srv_id](const std::string& reason) {
            if (cancel_playit_.load()) {
                QMetaObject::invokeMethod(this, [this]() {
                    server_tunnel_state_ = QStringLiteral("offline");
                    server_tunnel_status_.clear();
                    server_tunnel_claim_url_.clear();
                    server_tunnel_error_.clear();
                    emit serverTunnelChanged();
                }, Qt::QueuedConnection);
                return;
            }
            AppendServerLog("[PLAYIT] Error: " + reason, srv_id);
            QMetaObject::invokeMethod(this, [this, r = QString::fromStdString(reason)]() {
                server_tunnel_state_ = QStringLiteral("error");
                server_tunnel_error_ = r;
                server_tunnel_status_.clear();
                server_tunnel_claim_url_.clear();
                emit serverTunnelChanged();
            }, Qt::QueuedConnection);
        };

        // Clean up any stale orphaned playitd.exe PID from an earlier crash
        const auto playit_pid_file = servers::PlayitManager::PidFilePath();
        {
            std::error_code ec;
            if (std::filesystem::exists(playit_pid_file, ec)) {
                uint32_t stale_pid = 0;
                if (std::ifstream pifs(playit_pid_file); pifs >> stale_pid && stale_pid > 0) {
                    proc::TerminateStaleProcessByExeName(stale_pid, "playitd.exe");
                }
                std::filesystem::remove(playit_pid_file, ec);
            }
        }

        // 1. Ensure playitd.exe binary is downloaded
        std::filesystem::path daemon_exe;
        std::string err;
        if (!servers::PlayitManager::EnsureDaemonBinary(
                [&](const std::string& msg) { set_state(QStringLiteral("downloading"), QString::fromStdString(msg)); },
                cancel_playit_,
                daemon_exe,
                err)) {
            fail_tunnel(err);
            return;
        }
        if (cancel_playit_.load()) { fail_tunnel(""); return; }

        // 2. Verify saved agent secret, or guide user through one-time playit.gg claim
        servers::PlayitStoredAccount acc;
        servers::PlayitRunData run_data;
        bool have_valid_secret = false;

        if (servers::PlayitManager::LoadStoredAccount(acc)) {
            set_state(QStringLiteral("configuring"), QStringLiteral("Verifying playit.gg account..."));
            bool auth_invalid = false;
            if (servers::PlayitManager::FetchRunData(acc.secret_key, run_data, auth_invalid, err)) {
                have_valid_secret = true;
                acc.agent_id = run_data.agent_id;
                acc.is_guest = run_data.is_guest;
                std::string save_err;
                servers::PlayitManager::SaveStoredAccount(acc, save_err);
            } else if (auth_invalid) {
                AppendServerLog("[PLAYIT] Saved agent key expired/revoked — starting fresh claim.", srv_id);
                servers::PlayitManager::ClearStoredAccount();
            } else {
                fail_tunnel(err);
                return;
            }
        }

        if (!have_valid_secret) {
            std::string code = servers::PlayitManager::GenerateClaimCode();
            std::string claim_url = servers::PlayitManager::BuildClaimUrl(code);
            AppendServerLog("[PLAYIT] One-time setup required. Claim URL: " + claim_url, srv_id);

            // Register code with playit.gg before prompting the user to open the URL
            std::string poll_err;
            auto st = servers::PlayitManager::PollClaimSetup(code, poll_err);
            if (st == servers::PlayitClaimState::Error) {
                fail_tunnel(poll_err);
                return;
            }

            set_state(QStringLiteral("claiming"),
                      QStringLiteral("Open the playit.gg link in your browser and click Claim (one-time setup)."),
                      QString::fromStdString(claim_url));

            while (!cancel_playit_.load()) {
                for (int i = 0; i < 20 && !cancel_playit_.load(); ++i) {
                    std::this_thread::sleep_for(std::chrono::milliseconds(100));
                }
                if (cancel_playit_.load()) { fail_tunnel(""); return; }

                st = servers::PlayitManager::PollClaimSetup(code, poll_err);
                if (st == servers::PlayitClaimState::UserAccepted) {
                    set_state(QStringLiteral("configuring"), QStringLiteral("Claim approved! Saving agent key..."), QString());
                    std::string secret;
                    if (!servers::PlayitManager::ExchangeClaimForSecret(code, secret, err)) {
                        fail_tunnel(err);
                        return;
                    }
                    bool auth_inv = false;
                    if (!servers::PlayitManager::FetchRunData(secret, run_data, auth_inv, err)) {
                        fail_tunnel(err);
                        return;
                    }
                    acc.secret_key = secret;
                    acc.agent_id = run_data.agent_id;
                    acc.is_guest = run_data.is_guest;
                    if (!servers::PlayitManager::SaveStoredAccount(acc, err)) {
                        fail_tunnel(err);
                        return;
                    }
                    have_valid_secret = true;
                    break;
                } else if (st == servers::PlayitClaimState::UserRejected) {
                    fail_tunnel("playit.gg agent claim was rejected in browser.");
                    return;
                } else if (st == servers::PlayitClaimState::ExpiredOrInvalid) {
                    code = servers::PlayitManager::GenerateClaimCode();
                    claim_url = servers::PlayitManager::BuildClaimUrl(code);
                    AppendServerLog("[PLAYIT] Claim code refreshed: " + claim_url, srv_id);
                    servers::PlayitManager::PollClaimSetup(code, poll_err);
                    set_state(QStringLiteral("claiming"),
                              QStringLiteral("Claim code refreshed — open the new playit.gg link in your browser."),
                              QString::fromStdString(claim_url));
                }
            }
        }

        if (!have_valid_secret || cancel_playit_.load()) {
            fail_tunnel("");
            return;
        }

        QMetaObject::invokeMethod(this, [this, is_guest = acc.is_guest]() {
            server_tunnel_linked_ = true;
            server_tunnel_is_guest_ = is_guest;
            emit serverTunnelChanged();
        }, Qt::QueuedConnection);

        // 3. Launch playitd.exe IMMEDIATELY so the agent connects to playit.gg datacenters FIRST.
        //    This turns the browser setup page online right away and registers the agent version/schema
        //    so /v1/tunnels/create and /v1/tunnels/config succeed without AgentVersionUnknown.
        set_state(QStringLiteral("connecting"), QStringLiteral("Connecting playit.gg agent..."), QString());

        const auto secret_toml = servers::PlayitManager::SecretTomlPath();
        std::vector<std::string> args = {
            "--secret-path", secret_toml.string(),
            "--socket-path", "\\\\.\\pipe\\blaze-playit"
        };

        AppendServerLog("[PLAYIT] Starting playitd agent daemon (target 127.0.0.1:" + std::to_string(srv_port) + ")...", srv_id);

        auto agent_connected = std::make_shared<std::atomic<bool>>(false);
        bool started = playit_process_.Start(
            daemon_exe,
            args,
            servers::PlayitManager::PlayitDir(),
            [this, srv_id, agent_connected](const std::string& line) {
                if (!line.empty()) {
                    AppendServerLog("[PLAYIT] " + line, srv_id);
                    std::string low = line;
                    for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
                    if (low.find("tunnel") != std::string::npos ||
                        low.find("registered") != std::string::npos ||
                        low.find("connected") != std::string::npos ||
                        low.find("control") != std::string::npos ||
                        low.find("running") != std::string::npos) {
                        agent_connected->store(true);
                    }
                }
            },
            [this, srv_id, playit_pid_file](int exit_code) {
                std::error_code rm_ec;
                std::filesystem::remove(playit_pid_file, rm_ec);
                const bool was_cancelled = cancel_playit_.load();
                AppendServerLog("[PLAYIT] Tunnel daemon stopped (exit code " + std::to_string(exit_code) + ").", srv_id);
                QMetaObject::invokeMethod(this, [this, exit_code, was_cancelled]() {
                    if (!was_cancelled && exit_code != 0 && server_tunnel_state_ == QStringLiteral("online")) {
                        server_tunnel_state_ = QStringLiteral("error");
                        server_tunnel_error_ = QString("playit.gg daemon exited unexpectedly (code %1).").arg(exit_code);
                    } else if (server_tunnel_state_ != QStringLiteral("error") &&
                               server_tunnel_state_ != QStringLiteral("limit_reached")) {
                        server_tunnel_state_ = QStringLiteral("offline");
                    }
                    server_tunnel_status_.clear();
                    server_tunnel_claim_url_.clear();
                    emit serverTunnelChanged();
                }, Qt::QueuedConnection);
            },
            err,
            /*kill_on_parent_exit=*/true);

        if (!started) {
            fail_tunnel(err);
            return;
        }

        if (playit_process_.Pid() > 0) {
            std::ofstream pofs(playit_pid_file, std::ios::trunc);
            if (pofs) pofs << playit_process_.Pid();
        }

        // Wait briefly for playitd.exe to establish its control channel with playit.gg
        for (int w = 0; w < 35 && !cancel_playit_.load(); ++w) {
            if (!playit_process_.IsRunning()) {
                fail_tunnel("playit.gg daemon stopped unexpectedly during startup. Check Server Console logs.");
                return;
            }
            if (agent_connected->load() && w >= 10) break;
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }

        if (cancel_playit_.load()) {
            playit_process_.Stop();
            fail_tunnel("");
            return;
        }

        // 4. Now that playitd is online, ensure a dedicated Minecraft Java tunnel exists pointing to 127.0.0.1:<srv_port>
        servers::PlayitTunnelInfo tunnel_info;
        bool limit_reached = false;
        std::vector<servers::PlayitTunnelInfo> existing_tunnels;
        bool tunnel_ok = servers::PlayitManager::EnsureMinecraftJavaTunnel(
                acc.secret_key,
                run_data.agent_id,
                srv_name,
                srv_port,
                saved_tunnel_id,
                cancel_playit_,
                [&](const std::string& msg) { set_state(QStringLiteral("configuring"), QString::fromStdString(msg), QString()); },
                tunnel_info,
                limit_reached,
                existing_tunnels,
                err);

        if (!tunnel_ok && limit_reached && !existing_tunnels.empty() && auto_reuse_tunnel && !cancel_playit_.load()) {
            const servers::PlayitTunnelInfo* chosen = &existing_tunnels.front();
            for (const auto& t : existing_tunnels) {
                if (other_server_tunnels.count(t.id) == 0) {
                    chosen = &t;
                    break;
                }
            }
            AppendServerLog("[PLAYIT] Free tunnel quota exhausted — automatically reusing available tunnel '" +
                            (chosen->name.empty() ? "Minecraft Java Tunnel" : chosen->name) +
                            "' (" + chosen->display_address + ").", srv_id);
            set_state(QStringLiteral("configuring"), QStringLiteral("Reusing available playit.gg tunnel..."), QString());

            bool retry_limit = false;
            std::vector<servers::PlayitTunnelInfo> retry_existing;
            std::string retry_err;
            if (servers::PlayitManager::EnsureMinecraftJavaTunnel(
                    acc.secret_key,
                    run_data.agent_id,
                    srv_name,
                    srv_port,
                    chosen->id,
                    cancel_playit_,
                    [&](const std::string& msg) { set_state(QStringLiteral("configuring"), QString::fromStdString(msg), QString()); },
                    tunnel_info,
                    retry_limit,
                    retry_existing,
                    retry_err)) {
                tunnel_ok = true;
            } else {
                err = retry_err.empty() ? err : retry_err;
            }
        }

        if (!tunnel_ok) {
            playit_process_.Stop();
            if (limit_reached && !existing_tunnels.empty()) {
                AppendServerLog("[PLAYIT] Free tunnel limit reached (" + std::to_string(existing_tunnels.size()) +
                                " existing tunnel(s) available to reuse).", srv_id);
                QMetaObject::invokeMethod(this, [this, existing_tunnels, r = QString::fromStdString(err)]() {
                    QVariantList tlist;
                    tlist.reserve(static_cast<qsizetype>(existing_tunnels.size()));
                    for (const auto& t : existing_tunnels) {
                        QVariantMap tm;
                        tm["id"] = QString::fromStdString(t.id);
                        tm["name"] = QString::fromStdString(t.name.empty() ? "Minecraft Java Tunnel" : t.name);
                        tm["displayAddress"] = QString::fromStdString(t.display_address);
                        tm["localPort"] = t.local_port;
                        QString used_by;
                        for (const auto& s : servers_.Servers()) {
                            if (s.playit_tunnel_id == t.id) {
                                if (!used_by.isEmpty()) used_by += QStringLiteral(", ");
                                used_by += QString::fromStdString(s.name);
                            }
                        }
                        tm["usedByServer"] = used_by;
                        tlist.append(std::move(tm));
                    }
                    server_tunnel_existing_tunnels_ = std::move(tlist);
                    server_tunnel_address_.clear();
                    server_tunnel_state_ = QStringLiteral("limit_reached");
                    server_tunnel_error_ = r;
                    server_tunnel_status_.clear();
                    server_tunnel_claim_url_.clear();
                    emit serverTunnelChanged();
                }, Qt::QueuedConnection);
                return;
            }
            fail_tunnel(err);
            return;
        }

        if (cancel_playit_.load() || !playit_process_.IsRunning()) {
            playit_process_.Stop();
            fail_tunnel(cancel_playit_.load() ? "" : "playit.gg daemon exited before tunnel came online.");
            return;
        }

        AppendServerLog("[PLAYIT] Public address ready: " + tunnel_info.display_address +
                        " -> 127.0.0.1:" + std::to_string(srv_port), srv_id);

        QMetaObject::invokeMethod(this, [this, srv_id, tid = tunnel_info.id, addr = tunnel_info.display_address]() {
            if (auto* s = servers_.FindById(srv_id)) {
                s->playit_tunnel_id = tid;
                s->playit_public_address = addr;
                if (s->network_mode == "playit") {
                    s->playit_auto_start = true;
                }
                servers_.Save();
            }
            server_tunnel_state_ = QStringLiteral("online");
            server_tunnel_address_ = QString::fromStdString(addr);
            server_tunnel_status_ = QStringLiteral("Public tunnel online");
            server_tunnel_error_.clear();
            server_tunnel_claim_url_.clear();
            emit serversChanged();
            emit serverTunnelChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::stopPlayitTunnel() {
    cancel_playit_.store(true);
    playit_process_.Stop();
    server_tunnel_state_ = QStringLiteral("offline");
    server_tunnel_address_.clear();
    server_tunnel_status_.clear();
    server_tunnel_claim_url_.clear();
    server_tunnel_error_.clear();
    server_tunnel_existing_tunnels_.clear();
    emit serverTunnelChanged();
}

void BlazeBackend::dismissPlayitError() {
    if (server_tunnel_state_ == QStringLiteral("error") ||
        server_tunnel_state_ == QStringLiteral("limit_reached")) {
        server_tunnel_state_ = QStringLiteral("offline");
        server_tunnel_error_.clear();
        server_tunnel_existing_tunnels_.clear();
        emit serverTunnelChanged();
    }
}

void BlazeBackend::resetPlayitAccount() {
    stopPlayitTunnel();
    if (playit_thread_.joinable()) {
        playit_thread_.join();
    }
    servers::PlayitManager::ClearStoredAccount();
    server_tunnel_linked_ = false;
    server_tunnel_is_guest_ = false;
    server_tunnel_address_.clear();
    server_tunnel_server_id_.clear();
    server_tunnel_existing_tunnels_.clear();
    for (auto& srv : servers_.Servers()) {
        srv.playit_auto_start = (srv.network_mode == "playit");
        srv.playit_tunnel_id.clear();
        srv.playit_public_address.clear();
        srv.playit_voice_tunnel_id.clear();
        srv.playit_voice_address.clear();
    }
    servers_.Save();
    notice_banner_ = QStringLiteral("Unlinked playit.gg account. Start a playit.gg server or use the three-dot menu to link a new agent.");
    emit serversChanged();
    emit serverTunnelChanged();
    emit stateChanged();
}

void BlazeBackend::openPlayitClaimUrl() {
    if (!server_tunnel_claim_url_.isEmpty()) {
        proc::OpenUrlInBrowser(server_tunnel_claim_url_.toStdString());
    }
}

void BlazeBackend::reuseExistingPlayitTunnel(const QString& tunnelId) {
    QString tid = tunnelId.trimmed();
    if (tid.isEmpty()) return;
    auto* srv = servers_.SelectedServer();
    if (!srv) return;

    srv->playit_tunnel_id = tid.toStdString();
    for (const QVariant& v : server_tunnel_existing_tunnels_) {
        const QVariantMap m = v.toMap();
        if (m.value("id").toString() == tid) {
            QString addr = m.value("displayAddress").toString().trimmed();
            if (!addr.isEmpty()) srv->playit_public_address = addr.toStdString();
            break;
        }
    }
    servers_.Save();
    server_tunnel_existing_tunnels_.clear();
    server_tunnel_error_.clear();
    server_tunnel_state_ = QStringLiteral("offline");
    emit serversChanged();
    emit serverTunnelChanged();
    startPlayitTunnel();
}

void BlazeBackend::setSelectedServerNetworkMode(const QString& mode) {
    auto* srv = servers_.SelectedServer();
    if (!srv) return;
    std::string nm = ToLowerAscii(mode.trimmed().toStdString());
    if (nm != "playit" && nm != "port_forward" && nm != "localhost") return;

    const std::string sid = srv->id;
    srv->network_mode = nm;
    srv->playit_auto_start = (nm == "playit");
    servers_.Save();

    if (nm != "playit") {
        if (server_tunnel_server_id_.toStdString() == sid &&
            server_tunnel_state_ != QStringLiteral("offline")) {
            stopPlayitTunnel();
        }
    }
    if (nm != "port_forward") {
        if (port_forward_server_id_.toStdString() == sid &&
            port_forward_state_ != QStringLiteral("idle")) {
            stopPortForwarding();
        }
    }

    const QString label = (nm == "playit")
                              ? QStringLiteral("playit.gg")
                              : (nm == "port_forward" ? QStringLiteral("Port Forwarding") : QStringLiteral("Localhost"));
    notice_banner_ = QString("Switched '%1' to %2 mode.").arg(QString::fromStdString(srv->name), label);
    error_banner_.clear();
    emit serversChanged();
    emit stateChanged();
    refreshServerNetworkInfo();

    const bool this_running = (server_running_ && running_server_id_.toStdString() == sid);
    if (this_running) {
        if (nm == "playit" && server_tunnel_state_ == QStringLiteral("offline")) {
            startPlayitTunnel();
        } else if (nm == "port_forward") {
            startPortForwarding();
        }
    }
}

void BlazeBackend::refreshServerNetworkInfo() {
    auto local = servers::ServerNetworkManager::DetectLocalNetworkInfo();
    server_lan_ip_ = QString::fromStdString(local.lan_ip);
    server_gateway_ip_ = QString::fromStdString(local.gateway_ip);
    server_tailscale_ip_ = QString::fromStdString(local.tailscale_ip);

    server_voice_detected_ = false;
    server_voice_plugin_name_.clear();
    server_voice_udp_port_ = 0;
    server_voice_tunnel_error_.clear();

    if (const auto* srv = servers_.SelectedServer()) {
        auto vc = servers::ServerNetworkManager::DetectVoiceChatConfig(servers_.ServerDir(*srv));
        server_voice_detected_ = vc.detected;
        server_voice_plugin_name_ = QString::fromStdString(vc.plugin_name);
        server_voice_udp_port_ = vc.udp_port;
    }
    emit serverTunnelChanged();
}

void BlazeBackend::startPortForwarding() {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;

    cancel_port_forward_.store(true);
    if (port_forward_thread_.joinable()) {
        port_forward_thread_.join();
    }

    // Release any previous port mappings before creating new ones
    {
        std::vector<servers::PortForwardMapping> old_maps;
        {
            std::lock_guard<std::mutex> lk(port_mappings_mutex_);
            old_maps.swap(active_port_mappings_);
        }
        if (!old_maps.empty()) {
            servers::ServerNetworkManager::ClosePortForwarding(old_maps);
        }
    }

    const std::string srv_id = srv->id;
    const int srv_port = srv->port;
    const auto srv_dir = servers_.ServerDir(*srv);
    auto vc = servers::ServerNetworkManager::DetectVoiceChatConfig(srv_dir);

    cancel_port_forward_.store(false);
    port_forward_server_id_ = QString::fromStdString(srv_id);
    port_forward_state_ = QStringLiteral("mapping");
    port_forward_method_.clear();
    port_forward_status_ = QStringLiteral("Mapping port via UPnP / NAT-PMP...");
    port_forward_error_.clear();
    server_cgnat_detected_ = false;
    server_voice_detected_ = vc.detected;
    server_voice_plugin_name_ = QString::fromStdString(vc.plugin_name);
    server_voice_udp_port_ = vc.udp_port;
    server_voice_udp_mapped_ = false;
    emit serverTunnelChanged();

    AppendServerLog("[NET] Attempting automatic UPnP / NAT-PMP port forwarding for TCP " + std::to_string(srv_port) +
                    (vc.detected ? (" + " + vc.plugin_name + " UDP " + std::to_string(vc.udp_port)) : "") + "...", srv_id);

    port_forward_thread_ = std::thread([this, srv_id, srv_port, vc]() {
        auto result = servers::ServerNetworkManager::OpenPortForwarding(
            srv_port,
            vc.detected ? vc.udp_port : 0,
            vc.plugin_name,
            cancel_port_forward_,
            [this](const std::string& st) {
                QMetaObject::invokeMethod(this, [this, qst = QString::fromStdString(st)]() {
                    if (port_forward_state_ == QStringLiteral("mapping")) {
                        port_forward_status_ = qst;
                        emit serverTunnelChanged();
                    }
                }, Qt::QueuedConnection);
            });

        if (cancel_port_forward_.load()) {
            if (!result.active_mappings.empty()) {
                servers::ServerNetworkManager::ClosePortForwarding(result.active_mappings);
            }
            return;
        }

        {
            std::lock_guard<std::mutex> lk(port_mappings_mutex_);
            active_port_mappings_ = result.active_mappings;
        }

        if (result.cgnat_detected) {
            AppendServerLog("[NET] CGNAT detected: " + result.cgnat_reason, srv_id);
        } else if (result.mapped) {
            std::string proto_lbl = (result.method == "upnp") ? "UPnP" : "NAT-PMP";
            AppendServerLog("[NET] Port forwarding active via " + proto_lbl + ": ***.***.***.***:" +
                            std::to_string(srv_port) + " -> " + result.lan_ip + ":" + std::to_string(srv_port) +
                            " (public IP hidden — use the Copy button in the header).", srv_id);
            if (result.voice_udp_mapped) {
                AppendServerLog("[NET] Forwarded " + result.voice_plugin_name + " UDP port " +
                                std::to_string(result.voice_udp_port) + " via " + proto_lbl + ".", srv_id);
            }
        } else if (!result.error.empty()) {
            AppendServerLog("[NET] " + result.error, srv_id);
        }

        QMetaObject::invokeMethod(this, [this, srv_id, result]() {
            if (port_forward_server_id_.toStdString() != srv_id) return;
            if (!result.lan_ip.empty()) server_lan_ip_ = QString::fromStdString(result.lan_ip);
            if (!result.gateway_ip.empty()) server_gateway_ip_ = QString::fromStdString(result.gateway_ip);
            server_public_ip_ = QString::fromStdString(result.public_ip.empty() ? result.router_wan_ip : result.public_ip);
            server_router_wan_ip_ = QString::fromStdString(result.router_wan_ip);
            server_cgnat_detected_ = result.cgnat_detected;
            port_forward_method_ = QString::fromStdString(result.method);
            server_voice_udp_mapped_ = result.voice_udp_mapped;

            if (result.cgnat_detected) {
                port_forward_state_ = QStringLiteral("cgnat");
                port_forward_status_.clear();
                port_forward_error_ = QString::fromStdString(result.cgnat_reason);
            } else if (result.mapped) {
                port_forward_state_ = QStringLiteral("mapped");
                port_forward_status_ = (result.method == "upnp")
                                           ? QStringLiteral("Forwarded via UPnP")
                                           : QStringLiteral("Forwarded via NAT-PMP");
                port_forward_error_.clear();
            } else {
                port_forward_state_ = QStringLiteral("unavailable");
                port_forward_status_.clear();
                port_forward_error_ = QString::fromStdString(result.error);
            }
            emit serverTunnelChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::stopPortForwarding() {
    cancel_port_forward_.store(true);
    std::vector<servers::PortForwardMapping> to_close;
    {
        std::lock_guard<std::mutex> lk(port_mappings_mutex_);
        to_close.swap(active_port_mappings_);
    }
    if (!to_close.empty()) {
        std::thread([to_close = std::move(to_close)]() {
            servers::ServerNetworkManager::ClosePortForwarding(to_close);
        }).detach();
        AppendServerLog("[NET] Released UPnP / NAT-PMP port mappings.", port_forward_server_id_.toStdString());
    }
    port_forward_state_ = QStringLiteral("idle");
    port_forward_method_.clear();
    port_forward_status_.clear();
    port_forward_error_.clear();
    server_cgnat_detected_ = false;
    server_voice_udp_mapped_ = false;
    emit serverTunnelChanged();
}

void BlazeBackend::dismissPortForwardBanner() {
    if (port_forward_state_ == QStringLiteral("cgnat") ||
        port_forward_state_ == QStringLiteral("unavailable")) {
        port_forward_state_ = QStringLiteral("idle");
        port_forward_error_.clear();
        emit serverTunnelChanged();
    }
}

void BlazeBackend::createPlayitVoiceTunnel() {
    if (server_voice_tunnel_busy_) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;

    auto vc = servers::ServerNetworkManager::DetectVoiceChatConfig(servers_.ServerDir(*srv));
    if (!vc.detected || vc.udp_port <= 0) {
        server_voice_tunnel_error_ = QStringLiteral("No Simple Voice Chat or Plasmo Voice plugin/mod detected on this server.");
        emit serverTunnelChanged();
        return;
    }

    servers::PlayitStoredAccount acc;
    if (!servers::PlayitManager::LoadStoredAccount(acc) || acc.secret_key.empty()) {
        server_voice_tunnel_error_ = QStringLiteral("Link your playit.gg account first by starting a playit.gg server.");
        emit serverTunnelChanged();
        return;
    }

    if (voice_tunnel_thread_.joinable()) {
        voice_tunnel_thread_.join();
    }

    const std::string srv_id = srv->id;
    const std::string srv_name = srv->name;
    const std::string saved_vtid = srv->playit_voice_tunnel_id;
    const int udp_port = vc.udp_port;

    server_voice_tunnel_busy_ = true;
    server_voice_tunnel_error_.clear();
    emit serverTunnelChanged();

    voice_tunnel_thread_ = std::thread([this, srv_id, srv_name, saved_vtid, udp_port, acc]() mutable {
        std::string err;
        servers::PlayitRunData rdata;
        bool auth_bad = false;
        if (acc.agent_id.empty()) {
            servers::PlayitManager::FetchRunData(acc.secret_key, rdata, auth_bad, err);
            acc.agent_id = rdata.agent_id;
        }
        servers::PlayitTunnelInfo vt;
        bool ok = !acc.agent_id.empty() && servers::PlayitManager::EnsureVoiceUdpTunnel(
            acc.secret_key,
            acc.agent_id,
            srv_name,
            udp_port,
            saved_vtid,
            cancel_playit_,
            nullptr,
            vt,
            err);

        QMetaObject::invokeMethod(this, [this, srv_id, ok, vt, err, udp_port]() {
            server_voice_tunnel_busy_ = false;
            if (ok && !vt.display_address.empty()) {
                if (auto* s = servers_.FindById(srv_id)) {
                    s->playit_voice_tunnel_id = vt.id;
                    s->playit_voice_address = vt.display_address;
                    servers_.Save();
                }
                server_voice_tunnel_error_.clear();
                AppendServerLog("[PLAYIT] Voice Chat UDP tunnel ready: " + vt.display_address +
                                " -> 127.0.0.1:" + std::to_string(udp_port), srv_id);
                notice_banner_ = QString("Voice Chat UDP tunnel ready: %1 (paste into voice_host).").arg(QString::fromStdString(vt.display_address));
                emit serversChanged();
                emit stateChanged();
            } else {
                server_voice_tunnel_error_ = QString::fromStdString(
                    err.empty() ? "Could not create playit.gg voice UDP tunnel." : err);
            }
            emit serverTunnelChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::setHideServerNetworkGuide(bool hide) {
    instances_.Config().hide_server_network_guide = hide;
    instances_.Save();
    emit stateChanged();
}

void BlazeBackend::setAutoReusePlayitTunnel(bool enabled) {
    instances_.Config().auto_reuse_playit_tunnel = enabled;
    instances_.Save();
    emit settingsChanged();
}

void BlazeBackend::sendServerCommand(const QString& command) {
    QString trimmed = command.trimmed();
    const auto* srv = servers_.SelectedServer();
    if (!server_running_ || !srv || trimmed.isEmpty()) return;
    if (running_server_id_.toStdString() != srv->id) return;
    if (trimmed.startsWith('/')) trimmed.remove(0, 1);
    AppendServerLog("> " + trimmed.toStdString(), srv->id);
    server_process_.WriteStdin(trimmed.toStdString());
}

void BlazeBackend::clearServerLogs() {
    const std::string sel_id = servers_.SelectedServer() ? servers_.SelectedServer()->id : std::string{};
    if (sel_id.empty()) return;
    {
        std::lock_guard<std::mutex> lock(pending_logs_mutex_);
        pending_server_logs_.erase(
            std::remove_if(pending_server_logs_.begin(), pending_server_logs_.end(),
                           [&](const PendingLogEntry& e) { return e.instance_id == sel_id; }),
            pending_server_logs_.end());
    }
    server_logs_by_id_.erase(sel_id);
    emit serverLogsChanged();
}

void BlazeBackend::openServerSubfolder(const QString& subfolder) {
    if (const auto* srv = servers_.SelectedServer()) {
        auto dir = servers_.ServerDir(*srv);
        if (!subfolder.trimmed().isEmpty()) {
            dir /= subfolder.trimmed().toStdString();
        }
        std::error_code ec;
        std::filesystem::create_directories(dir, ec);
        proc::OpenFolderInExplorer(dir);
    }
}

void BlazeBackend::analyzeInstanceForServer(const QString& instanceId) {
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst) {
        server_instance_analysis_.clear();
        server_analysis_busy_ = false;
        emit serverAnalysisChanged();
        return;
    }

    if (server_aux_thread_.joinable()) server_aux_thread_.join();
    auto game_dir = instances_.InstanceGameDir(*inst);
    server_analysis_busy_ = true;
    server_instance_analysis_.clear();
    emit serverAnalysisChanged();

    server_aux_thread_ = std::thread([this, game_dir]() {
        auto analysis = servers::ServerManager::AnalyzeInstanceModsForServer(game_dir, true);
        QVariantList out;
        out.reserve(static_cast<int>(analysis.size()));
        for (const auto& m : analysis) {
            QVariantMap row;
            row["fileName"] = QString::fromStdString(m.file_name);
            row["displayName"] = QString::fromStdString(m.display_name);
            row["modId"] = QString::fromStdString(m.mod_id);
            row["version"] = QString::fromStdString(m.version);
            row["clientOnly"] = m.client_only;
            row["include"] = m.include;
            row["reason"] = QString::fromStdString(m.reason);
            row["sizeKb"] = static_cast<int>((m.size_bytes + 1023ULL) / 1024ULL);
            out.append(row);
        }
        QMetaObject::invokeMethod(this, [this, out]() {
            server_instance_analysis_ = out;
            server_analysis_busy_ = false;
            emit serverAnalysisChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::createServerFromInstance(const QString& instanceId,
                                            const QString& serverName,
                                            int ramMb,
                                            int port,
                                            bool eulaAccepted,
                                            bool copyConfigs,
                                            const QStringList& includedModFiles,
                                            const QString& networkMode,
                                            bool autoSyncFromInstance,
                                            const QString& sourceWorldFolder) {
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst) {
        error_banner_ = QStringLiteral("Source instance not found.");
        emit stateChanged();
        return;
    }

    std::string plat = inst->loader.empty() ? "Vanilla" : inst->loader;
    std::string mc_ver = inst->mc_version.empty() ? "1.21.4" : inst->mc_version;
    std::string ldr_ver = inst->loader_version;
    std::string name_s = serverName.trimmed().isEmpty() ? (inst->name + " Server") : serverName.trimmed().toStdString();

    auto& srv = servers_.CreateServer(name_s, plat, mc_ver, ramMb, port, eulaAccepted, ldr_ver, inst->id);
    std::string mode = ToLowerAscii(networkMode.trimmed().toStdString());
    if (mode != "playit" && mode != "port_forward" && mode != "localhost") mode = "localhost";
    srv.network_mode = mode;
    srv.playit_auto_start = (mode == "playit");
    srv.auto_sync_from_instance = autoSyncFromInstance;
    servers_.Save();
    auto srv_dir = servers_.ServerDir(srv);
    auto inst_dir = instances_.InstanceGameDir(*inst);

    std::set<std::string> mod_set;
    for (const auto& f : includedModFiles) {
        if (!f.trimmed().isEmpty()) mod_set.insert(f.toStdString());
    }

    int mods_copied = 0;
    int cfgs_copied = 0;
    std::string err;
    servers::ServerManager::SyncFilesFromInstance(inst_dir, srv_dir, mod_set, copyConfigs, false, mods_copied, cfgs_copied, err);

    std::string copied_world_name;
    const std::string wf = sourceWorldFolder.trimmed().toStdString();
    if (!wf.empty() && wf.find("..") == std::string::npos &&
        wf.find('/') == std::string::npos && wf.find('\\') == std::string::npos) {
        std::error_code wec;
        const auto src_world_dir = inst_dir / "saves" / wf;
        if (std::filesystem::exists(src_world_dir, wec) && std::filesystem::is_directory(src_world_dir, wec)) {
            const auto dst_world_dir = srv_dir / "world";
            std::filesystem::remove_all(dst_world_dir, wec);
            std::filesystem::create_directories(dst_world_dir, wec);
            std::filesystem::copy(src_world_dir, dst_world_dir,
                                  std::filesystem::copy_options::recursive |
                                      std::filesystem::copy_options::overwrite_existing,
                                  wec);
            std::filesystem::remove(dst_world_dir / "session.lock", wec);
            if (!wec) copied_world_name = wf;
        }
    }

    // Create an automatic initial server snapshot so changes & updates can always be rolled back
    {
        instances::SnapshotRuntimeState rt;
        rt.mc_version = srv.mc_version;
        rt.loader = srv.platform;
        rt.loader_version = srv.loader_version;
        rt.extra_jvm_args = srv.custom_jvm_args;
        instances::SnapshotMeta smeta;
        std::string serr;
        const auto& cfg = instances_.Config();
        bool do_auto = false;
        int max_auto = 15;
        bool backup_jars = true;
        EffectiveSnapshotSettingsForServer(srv, do_auto, max_auto, backup_jars);
        const std::string ignore_pat = EffectiveSnapshotIgnorePatternsForServer(srv);
        instances::SnapshotManager::CreateSnapshot(
            srv_dir,
            rt,
            "Initial Server Snapshot",
            "manual",
            false,
            backup_jars,
            cfg.server_snapshot_storage_mode,
            max_auto,
            ignore_pat,
            smeta,
            serr);
    }

    server_crash_mod_alert_.clear();
    AppendServerLog("[SERVER] Created dedicated " + srv.platform + " " + srv.mc_version +
                    " server '" + srv.name + "' from instance '" + inst->name +
                    "' (" + std::to_string(mods_copied) + " mods, " + std::to_string(cfgs_copied) + " config files" +
                    (copied_world_name.empty() ? "" : (", world '" + copied_world_name + "'")) +
                    (srv.auto_sync_from_instance ? ", auto-sync enabled" : "") + ").", srv.id);
    notice_banner_ = copied_world_name.empty()
                         ? QString("Created '%1' from '%2' (%3 server mods, %4 configs).")
                               .arg(QString::fromStdString(srv.name))
                               .arg(QString::fromStdString(inst->name))
                               .arg(mods_copied)
                               .arg(cfgs_copied)
                         : QString("Created '%1' from '%2' with world '%3' (%4 mods, %5 configs).")
                               .arg(QString::fromStdString(srv.name))
                               .arg(QString::fromStdString(inst->name))
                               .arg(QString::fromStdString(copied_world_name))
                               .arg(mods_copied)
                               .arg(cfgs_copied);
    emit serversChanged();
    emit serverLogsChanged();
    emit stateChanged();
    refreshSelectedServerPlayers();
    refreshSelectedServerContent();
    syncSelectedServerContent();
    refreshServerSnapshots();
    refreshServerNetworkInfo();
    if (snapshot_target_is_server_) {
        refreshInstanceSnapshots();
    }
}

void BlazeBackend::syncSelectedServerFromSourceInstance(bool copyConfigs,
                                                        const QStringList& includedModFiles) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before syncing mods and configs from the source instance.");
        emit stateChanged();
        return;
    }
    auto* srv = servers_.SelectedServer();
    if (!srv || srv->source_instance_id.empty()) {
        error_banner_ = QStringLiteral("This server is not linked to a client instance.");
        emit stateChanged();
        return;
    }
    const auto* inst = instances_.FindById(srv->source_instance_id);
    if (!inst) {
        error_banner_ = QStringLiteral("Linked source instance no longer exists.");
        emit stateChanged();
        return;
    }

    auto srv_dir = servers_.ServerDir(*srv);
    auto inst_dir = instances_.InstanceGameDir(*inst);

    // Pre-update safety snapshot honoring this server's snapshot settings
    TryAutoSnapshotServer(*srv, "Auto-Snapshot before Instance Sync", "auto_update");

    std::set<std::string> mod_set;
    for (const auto& f : includedModFiles) {
        if (!f.trimmed().isEmpty()) mod_set.insert(f.toStdString());
    }

    int mods_copied = 0;
    int cfgs_copied = 0;
    std::string err;
    servers::ServerManager::SyncFilesFromInstance(inst_dir, srv_dir, mod_set, copyConfigs, true, mods_copied, cfgs_copied, err);

    AppendServerLog("[SERVER] Synced " + std::to_string(mods_copied) + " mods and " +
                    std::to_string(cfgs_copied) + " config files from '" + inst->name + "' (pre-sync snapshot saved).", srv->id);
    notice_banner_ = QString("Synced %1 mods and %2 config files from '%3' (auto-snapshot saved).")
                         .arg(mods_copied)
                         .arg(cfgs_copied)
                         .arg(QString::fromStdString(inst->name));
    emit serversChanged();
    emit stateChanged();
    refreshSelectedServerContent();
    syncSelectedServerContent();
    refreshServerSnapshots();
}

void BlazeBackend::AutoSyncLinkedServersForInstance(const std::string& instance_id,
                                                    const std::vector<std::string>& removed_files) {
    if (instance_id.empty()) return;
    const auto* inst = instances_.FindById(instance_id);
    if (!inst) return;

    struct SyncTarget {
        std::string id;
        std::string name;
        std::string platform;
        std::filesystem::path srv_dir;
    };

    std::vector<SyncTarget> targets;
    for (const auto& s : servers_.Servers()) {
        if (!s.auto_sync_from_instance || s.source_instance_id != instance_id) continue;
        if (!servers::ServerManager::IsModdedPlatform(s.platform)) continue;
        if (server_running_ && running_server_id_.toStdString() == s.id) {
            AppendServerLog("[SYNC] Mods changed in '" + inst->name +
                            "' — will sync automatically next time this server starts.", s.id);
            continue;
        }
        targets.push_back({s.id, s.name, s.platform, servers_.ServerDir(s)});
    }
    if (targets.empty()) return;

    if (auto_sync_servers_in_flight_) {
        for (auto& pending : pending_auto_sync_reqs_) {
            if (pending.instance_id == instance_id) {
                pending.removed_files.insert(pending.removed_files.end(), removed_files.begin(), removed_files.end());
                return;
            }
        }
        pending_auto_sync_reqs_.push_back({instance_id, removed_files});
        return;
    }

    if (auto_sync_servers_thread_.joinable()) auto_sync_servers_thread_.join();
    auto_sync_servers_in_flight_ = true;

    const auto inst_dir = instances_.InstanceGameDir(*inst);
    const std::string inst_name = inst->name;

    auto_sync_servers_thread_ = std::thread([this, inst_dir, inst_name, removed_files, targets = std::move(targets)]() mutable {
        struct SyncOutcome {
            std::string server_id;
            int copied = 0;
            int removed = 0;
            int skipped = 0;
            bool needs_lookup = false;
        };
        std::vector<SyncOutcome> outcomes;
        outcomes.reserve(targets.size());

        for (const auto& t : targets) {
            SyncOutcome o;
            o.server_id = t.id;
            SyncInstanceModsToServerIncremental(inst_dir, t.srv_dir, t.platform, removed_files,
                                                o.copied, o.removed, o.skipped, o.needs_lookup);
            outcomes.push_back(std::move(o));
        }

        QMetaObject::invokeMethod(this, [this, inst_name, outcomes = std::move(outcomes)]() mutable {
            auto_sync_servers_in_flight_ = false;
            bool refresh_selected = false;
            bool sync_selected_meta = false;
            const std::string selected_srv_id = servers_.SelectedServer() ? servers_.SelectedServer()->id : std::string{};

            for (const auto& o : outcomes) {
                if (o.copied > 0 || o.removed > 0) {
                    AppendServerLog("[SYNC] Auto-synced mods from '" + inst_name + "' (+" +
                                    std::to_string(o.copied) + " added/updated, -" + std::to_string(o.removed) +
                                    " removed, " + std::to_string(o.skipped) + " client-only skipped).", o.server_id);
                    if (o.server_id == selected_srv_id) {
                        refresh_selected = true;
                        if (o.needs_lookup) sync_selected_meta = true;
                    }
                } else if (o.server_id == selected_srv_id && o.needs_lookup) {
                    sync_selected_meta = true;
                }
            }

            if (refresh_selected) {
                refreshSelectedServerContent();
            }
            if (sync_selected_meta) {
                syncSelectedServerContent();
            }

            if (!pending_auto_sync_reqs_.empty()) {
                auto next = std::move(pending_auto_sync_reqs_.front());
                pending_auto_sync_reqs_.erase(pending_auto_sync_reqs_.begin());
                AutoSyncLinkedServersForInstance(next.instance_id, next.removed_files);
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::disableCrashModAndRestart() {
    if (server_running_ || server_busy_) return;
    QString modFile = server_crash_mod_alert_.value("modFile").toString();
    if (modFile.isEmpty()) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;

    std::string err;
    if (!instances::InstanceContent::ToggleItem(servers_.ServerDir(*srv), "mods", modFile.toStdString(), err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return;
    }

    AppendServerLog("[BLAZE] Disabled client-only mod '" + modFile.toStdString() + "' and restarting server...");
    server_crash_mod_alert_.clear();
    emit serversChanged();
    refreshSelectedServerContent();
    startSelectedServer();
}

void BlazeBackend::dismissServerCrashAlert() {
    server_crash_mod_alert_.clear();
    emit serversChanged();
}

void BlazeBackend::refreshSelectedServerPlayers() {
    QVariantMap out;
    QVariantList known_list;
    QVariantList ops_list;
    QVariantList wl_list;
    QVariantList ban_list;
    if (const auto* srv = servers_.SelectedServer()) {
        auto st = servers::ServerManager::LoadPlayersState(servers_.ServerDir(*srv));

        std::map<std::string, QVariantMap> merged_known;
        auto norm_key = [](const QString& n) { return n.trimmed().toLower().toStdString(); };

        for (const auto& p : st.known_players) {
            QVariantMap m;
            QString qname = QString::fromStdString(p.name);
            m["name"] = qname;
            m["uuid"] = QString::fromStdString(p.uuid);
            m["isOp"] = p.is_op;
            m["opLevel"] = p.op_level;
            m["isWhitelisted"] = p.is_whitelisted;
            m["isBanned"] = p.is_banned;
            m["banReason"] = QString::fromStdString(p.ban_reason);
            m["lastSeen"] = QString::fromStdString(p.last_seen);
            m["isOnline"] = server_online_players_.contains(qname, Qt::CaseInsensitive);
            merged_known[norm_key(qname)] = m;
        }
        // Also ensure any live online players not yet flushed to usercache.json appear immediately
        for (const auto& onl : server_online_players_) {
            std::string k = norm_key(onl);
            if (merged_known.find(k) == merged_known.end()) {
                QVariantMap m;
                m["name"] = onl;
                m["uuid"] = QString();
                m["isOp"] = false;
                m["opLevel"] = 4;
                m["isWhitelisted"] = false;
                m["isBanned"] = false;
                m["banReason"] = QString();
                m["lastSeen"] = QStringLiteral("Online now");
                m["isOnline"] = true;
                merged_known[k] = m;
            } else {
                merged_known[k]["isOnline"] = true;
            }
        }

        // Online players first, then alphabetical
        std::vector<QVariantMap> sorted_known;
        for (auto& [_, m] : merged_known) sorted_known.push_back(m);
        std::sort(sorted_known.begin(), sorted_known.end(), [](const QVariantMap& a, const QVariantMap& b) {
            bool ao = a.value("isOnline").toBool();
            bool bo = b.value("isOnline").toBool();
            if (ao != bo) return ao;
            return a.value("name").toString().toLower() < b.value("name").toString().toLower();
        });
        for (const auto& m : sorted_known) known_list.append(m);

        for (const auto& p : st.ops) {
            QVariantMap m;
            m["name"] = QString::fromStdString(p.name);
            m["uuid"] = QString::fromStdString(p.uuid);
            m["level"] = p.op_level;
            ops_list.append(m);
        }
        for (const auto& p : st.whitelist) {
            QVariantMap m;
            m["name"] = QString::fromStdString(p.name);
            m["uuid"] = QString::fromStdString(p.uuid);
            wl_list.append(m);
        }
        for (const auto& p : st.banned) {
            QVariantMap m;
            m["name"] = QString::fromStdString(p.name);
            m["uuid"] = QString::fromStdString(p.uuid);
            m["reason"] = QString::fromStdString(p.ban_reason);
            m["created"] = QString::fromStdString(p.ban_created);
            ban_list.append(m);
        }
    }
    out["knownPlayers"] = known_list;
    out["ops"] = ops_list;
    out["whitelist"] = wl_list;
    out["banned"] = ban_list;
    server_players_state_ = out;
    emit serverPlayersChanged();
}

void BlazeBackend::serverPlayerAction(const QString& action,
                                      const QString& username,
                                      const QString& reason) {
    const auto* srv = servers_.SelectedServer();
    QString user = username.trimmed();
    if (!srv || user.isEmpty()) return;

    const QString act = action.trimmed().toLower();
    const bool is_this_running = server_running_ && running_server_id_ == QString::fromStdString(srv->id);

    if (is_this_running) {
        if (act == "op") sendServerCommand("op " + user);
        else if (act == "deop") sendServerCommand("deop " + user);
        else if (act == "whitelist_add") sendServerCommand("whitelist add " + user);
        else if (act == "whitelist_remove") sendServerCommand("whitelist remove " + user);
        else if (act == "kick") sendServerCommand(reason.trimmed().isEmpty() ? ("kick " + user) : ("kick " + user + " " + reason.trimmed()));
        else if (act == "ban") sendServerCommand(reason.trimmed().isEmpty() ? ("ban " + user) : ("ban " + user + " " + reason.trimmed()));
        else if (act == "pardon") sendServerCommand("pardon " + user);

        // Reload JSON files shortly after the running server flushes ops.json / whitelist.json / banned-players.json
        QTimer::singleShot(450, this, [this]() { refreshSelectedServerPlayers(); });
        return;
    }

    if (act == "kick") {
        error_banner_ = QStringLiteral("Server must be running to kick an online player.");
        emit stateChanged();
        return;
    }

    // Offline JSON edit (resolve Mojang UUID on background thread so UI never blocks)
    if (server_aux_thread_.joinable()) server_aux_thread_.join();
    auto srv_dir = servers_.ServerDir(*srv);
    bool online_mode = srv->online_mode;
    std::string act_s = act.toStdString();
    std::string user_s = user.toStdString();
    std::string reason_s = reason.trimmed().toStdString();

    server_aux_thread_ = std::thread([this, srv_dir, online_mode, act_s, user_s, reason_s]() {
        std::string err;
        bool ok = false;
        if (act_s == "op") ok = servers::ServerManager::AddOp(srv_dir, user_s, 4, online_mode, err);
        else if (act_s == "deop") ok = servers::ServerManager::RemoveOp(srv_dir, user_s, err);
        else if (act_s == "whitelist_add") ok = servers::ServerManager::AddWhitelist(srv_dir, user_s, online_mode, err);
        else if (act_s == "whitelist_remove") ok = servers::ServerManager::RemoveWhitelist(srv_dir, user_s, err);
        else if (act_s == "ban") ok = servers::ServerManager::AddBan(srv_dir, user_s, reason_s, online_mode, err);
        else if (act_s == "pardon") ok = servers::ServerManager::RemoveBan(srv_dir, user_s, err);

        QMetaObject::invokeMethod(this, [this, ok, err, act_s, user_s]() {
            if (!ok && !err.empty()) {
                error_banner_ = QString::fromStdString(err);
                emit stateChanged();
            } else {
                AppendServerLog("[SERVER] Updated player list (" + act_s + "): " + user_s);
            }
            refreshSelectedServerPlayers();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::refreshSelectedServerContent() {
    QVariantList out;
    if (const auto* srv = servers_.SelectedServer()) {
        const auto srv_dir = servers_.ServerDir(*srv);
        std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
        auto items = instances::InstanceContent::ListItems(srv_dir, cat);

        auto strip_disabled_low = [](std::string s) {
            for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (s.size() > 9 && s.substr(s.size() - 9) == ".disabled") s.resize(s.size() - 9);
            return s;
        };

        // One-time migration/merge from legacy shared servers/blaze-content.json -> per-server <srv_dir>/blaze-content.json
        std::error_code ec;
        auto local_mf = srv_dir / "blaze-content.json";
        auto legacy_mf = srv_dir.parent_path() / "blaze-content.json";
        if (std::filesystem::exists(legacy_mf, ec)) {
            try {
                auto existing = mods::ModPlatform::LoadContentManifest(srv_dir);
                std::set<std::string> existing_bases;
                for (const auto& em : existing) {
                    if (!em.file_name.empty()) existing_bases.insert(strip_disabled_low(em.file_name));
                }
                std::set<std::string> disk_bases;
                for (const auto& di : items) {
                    disk_bases.insert(strip_disabled_low(di.display_name.empty() ? di.file_name : di.display_name));
                }
                bool need_legacy = false;
                for (const auto& db : disk_bases) {
                    if (existing_bases.count(db) == 0) { need_legacy = true; break; }
                }
                if (need_legacy) {
                    std::ifstream lifs(legacy_mf, std::ios::binary);
                    if (lifs) {
                        auto lj = nlohmann::json::parse(lifs);
                        if (lj.contains("items") && lj["items"].is_array()) {
                            bool added_any = false;
                            for (const auto& it : lj["items"]) {
                                if (!it.is_object()) continue;
                                std::string fn = it.value("file_name", "");
                                std::string base = strip_disabled_low(fn);
                                if (base.empty() || disk_bases.count(base) == 0 || existing_bases.count(base) > 0) continue;
                                mods::InstalledContentMeta m;
                                m.category = it.value("category", cat);
                                m.platform = it.value("platform", "modrinth");
                                m.project_id = it.value("project_id", "");
                                m.slug = it.value("slug", "");
                                m.title = it.value("title", "");
                                m.author = it.value("author", "");
                                m.icon_url = it.value("icon_url", "");
                                m.version_id = it.value("version_id", "");
                                m.version_number = it.value("version_number", "");
                                m.file_name = fn;
                                m.sha1 = it.value("sha1", "");
                                m.installed_loader = it.value("installed_loader", "");
                                m.pinned = it.value("pinned", false);
                                existing.push_back(std::move(m));
                                existing_bases.insert(base);
                                added_any = true;
                            }
                            if (added_any) {
                                mods::ModPlatform::SaveContentManifest(srv_dir, existing);
                            }
                        }
                    }
                }
            } catch (...) {}
        }

        auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
        std::unordered_map<std::string, const mods::InstalledContentMeta*> meta_by_file;
        for (const auto& entry : manifest) {
            if (!entry.file_name.empty()) {
                meta_by_file[strip_disabled_low(entry.file_name)] = &entry;
            }
        }

        struct RowPair {
            bool pinned = false;
            std::string sort_key;
            QVariantMap map;
        };
        std::vector<RowPair> rows;
        rows.reserve(items.size());

        for (const auto& it : items) {
            QVariantMap m;
            m["fileName"] = QString::fromStdString(it.file_name);
            m["displayName"] = QString::fromStdString(it.display_name);
            m["enabled"] = it.enabled;
            m["sizeKb"] = static_cast<int>((it.size_bytes + 1023ULL) / 1024ULL);
            m["sizeLabel"] = FormatBytesCompact(it.size_bytes);
            m["category"] = QString::fromStdString(cat);

            std::string base_low = strip_disabled_low(it.display_name.empty() ? it.file_name : it.display_name);
            const mods::InstalledContentMeta* meta = nullptr;
            auto mit = meta_by_file.find(base_low);
            if (mit != meta_by_file.end()) meta = mit->second;

            std::string title_s = (meta && !meta->title.empty()) ? meta->title : "";
            std::string author_s = (meta && !meta->author.empty()) ? meta->author : "";
            std::string icon_s = (meta && !meta->icon_url.empty()) ? meta->icon_url : "";
            std::string ver_s = (meta && !meta->version_number.empty()) ? meta->version_number : "";
            std::string vid_s = (meta && !meta->version_id.empty()) ? meta->version_id : "";
            std::string pid_s = (meta && !meta->project_id.empty()) ? meta->project_id : "";
            std::string slug_s = (meta && !meta->slug.empty()) ? meta->slug : "";
            std::string plat_s = (meta && !meta->platform.empty()) ? meta->platform : "";
            bool is_pinned = meta ? meta->pinned : false;

            bool has_upd = false;
            std::string lat_ver;
            std::string lat_vid;
            if (!pid_s.empty()) {
                auto uit = server_updates_by_key_.find(srv->id + "|" + pid_s);
                if (uit != server_updates_by_key_.end()) {
                    has_upd = uit->second.has_update && !is_pinned;
                    lat_ver = uit->second.latest_version_number;
                    lat_vid = uit->second.latest_version_id;
                }
            }

            m["projectTitle"] = QString::fromStdString(title_s);
            m["author"] = QString::fromStdString(author_s);
            m["iconUrl"] = QString::fromStdString(icon_s);
            m["iconKey"] = EncodeModIconKey(icon_s, false);
            m["installedVersion"] = QString::fromStdString(ver_s);
            m["versionId"] = QString::fromStdString(vid_s);
            m["projectId"] = QString::fromStdString(pid_s);
            m["slug"] = QString::fromStdString(slug_s);
            m["platform"] = QString::fromStdString(plat_s);
            m["pinned"] = is_pinned;
            m["hasUpdate"] = has_upd;
            m["latestVersion"] = QString::fromStdString(lat_ver);
            m["latestVersionId"] = QString::fromStdString(lat_vid);

            std::string sk = title_s.empty() ? it.display_name : title_s;
            for (char& c : sk) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            rows.push_back({is_pinned, std::move(sk), std::move(m)});
        }

        std::sort(rows.begin(), rows.end(), [](const RowPair& a, const RowPair& b) {
            if (a.pinned != b.pinned) return a.pinned > b.pinned;
            return a.sort_key < b.sort_key;
        });

        for (auto& r : rows) out.append(std::move(r.map));
    }
    server_content_items_ = out;
    emit serverContentChanged();
}

void BlazeBackend::toggleServerContentPin(const QString& fileName) {
    const auto* srv = servers_.SelectedServer();
    if (!srv || fileName.trimmed().isEmpty()) return;
    const auto srv_dir = servers_.ServerDir(*srv);
    std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";

    auto strip_disabled = [](std::string s) {
        std::string low = s;
        for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (low.size() > 9 && low.substr(low.size() - 9) == ".disabled") s.resize(s.size() - 9);
        return s;
    };
    std::string target_base = strip_disabled(fileName.trimmed().toStdString());
    std::string target_low = target_base;
    for (char& c : target_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));

    auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
    bool found = false;
    for (auto& m : manifest) {
        std::string bl = strip_disabled(m.file_name);
        for (char& c : bl) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (bl == target_low) {
            m.pinned = !m.pinned;
            found = true;
            break;
        }
    }
    if (!found) {
        mods::InstalledContentMeta meta;
        meta.category = cat;
        meta.file_name = target_base;
        meta.pinned = true;
        manifest.push_back(std::move(meta));
    }
    mods::ModPlatform::SaveContentManifest(srv_dir, manifest);
    refreshSelectedServerContent();
}

void BlazeBackend::toggleServerContentItem(const QString& fileName) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before enabling or disabling mods/plugins.");
        emit stateChanged();
        return;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
    std::string err;
    if (!instances::InstanceContent::ToggleItem(servers_.ServerDir(*srv), cat, fileName.toStdString(), err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return;
    }
    refreshSelectedServerContent();
}

void BlazeBackend::deleteServerContentItem(const QString& fileName) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before deleting mods/plugins.");
        emit stateChanged();
        return;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
    TryAutoSnapshotServer(*srv, "Before removing " + fileName.toStdString(), "auto_delete");
    std::string err;
    if (!instances::InstanceContent::DeleteItem(servers_.ServerDir(*srv), cat, fileName.toStdString(), err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return;
    }
    {
        auto srv_dir = servers_.ServerDir(*srv);
        std::string target_low = fileName.toStdString();
        for (char& c : target_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (target_low.size() > 9 && target_low.substr(target_low.size() - 9) == ".disabled") {
            target_low.resize(target_low.size() - 9);
        }
        auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
        manifest.erase(std::remove_if(manifest.begin(), manifest.end(), [&](const mods::InstalledContentMeta& m) {
            std::string fn = m.file_name;
            for (char& c : fn) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (fn.size() > 9 && fn.substr(fn.size() - 9) == ".disabled") fn.resize(fn.size() - 9);
            return fn == target_low;
        }), manifest.end());
        mods::ModPlatform::SaveContentManifest(srv_dir, manifest);
    }
    refreshSelectedServerContent();
}

void BlazeBackend::bulkSetServerContentEnabled(const QStringList& fileNames, bool enabled) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before enabling or disabling mods/plugins.");
        emit stateChanged();
        return;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv || fileNames.isEmpty()) return;

    const auto srv_dir = servers_.ServerDir(*srv);
    const std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
    auto items = instances::InstanceContent::ListItems(srv_dir, cat);

    auto strip_dis_low = [](std::string s) {
        for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (s.size() > 9 && s.substr(s.size() - 9) == ".disabled") s.resize(s.size() - 9);
        return s;
    };
    std::set<std::string> wanted;
    for (const QString& fn : fileNames) {
        std::string s = strip_dis_low(fn.trimmed().toStdString());
        if (!s.empty()) wanted.insert(std::move(s));
    }

    int changed = 0;
    for (const auto& it : items) {
        if (wanted.count(strip_dis_low(it.file_name)) == 0) continue;
        if (it.enabled == enabled) continue;
        std::string err;
        if (instances::InstanceContent::ToggleItem(srv_dir, cat, it.file_name, err)) {
            ++changed;
        }
    }
    if (changed > 0) {
        notice_banner_ = QString("%1 %2 server %3.")
                             .arg(enabled ? "Enabled" : "Disabled")
                             .arg(changed)
                             .arg(cat == "plugins" ? (changed == 1 ? "plugin" : "plugins") : (changed == 1 ? "mod" : "mods"));
        error_banner_.clear();
        refreshSelectedServerContent();
        emit stateChanged();
    }
}

void BlazeBackend::bulkDeleteServerContent(const QStringList& fileNames) {
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before deleting mods/plugins.");
        emit stateChanged();
        return;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv || fileNames.isEmpty()) return;

    const auto srv_dir = servers_.ServerDir(*srv);
    const std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
    auto items = instances::InstanceContent::ListItems(srv_dir, cat);

    auto strip_dis_low = [](std::string s) {
        for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (s.size() > 9 && s.substr(s.size() - 9) == ".disabled") s.resize(s.size() - 9);
        return s;
    };
    std::set<std::string> wanted;
    for (const QString& fn : fileNames) {
        std::string s = strip_dis_low(fn.trimmed().toStdString());
        if (!s.empty()) wanted.insert(std::move(s));
    }

    std::vector<std::string> to_delete;
    for (const auto& it : items) {
        if (wanted.count(strip_dis_low(it.file_name)) > 0) {
            to_delete.push_back(it.file_name);
        }
    }
    if (to_delete.empty()) return;

    TryAutoSnapshotServer(*srv, "Before bulk removing " + std::to_string(to_delete.size()) + " " + cat, "auto_bulk");

    int removed = 0;
    for (const auto& fn : to_delete) {
        std::string err;
        if (instances::InstanceContent::DeleteItem(srv_dir, cat, fn, err)) {
            ++removed;
        }
    }
    {
        auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
        manifest.erase(std::remove_if(manifest.begin(), manifest.end(), [&](const mods::InstalledContentMeta& m) {
            return wanted.count(strip_dis_low(m.file_name)) > 0;
        }), manifest.end());
        mods::ModPlatform::SaveContentManifest(srv_dir, manifest);
    }

    if (removed > 0) {
        notice_banner_ = QString("Removed %1 server %2.")
                             .arg(removed)
                             .arg(cat == "plugins" ? (removed == 1 ? "plugin" : "plugins") : (removed == 1 ? "mod" : "mods"));
        error_banner_.clear();
    }
    refreshSelectedServerContent();
    emit stateChanged();
}

void BlazeBackend::syncSelectedServerContent() {
    const auto* srv = servers_.SelectedServer();
    if (!srv || server_content_syncing_) return;
    if (server_content_sync_thread_.joinable()) server_content_sync_thread_.join();

    const std::string srv_id = srv->id;
    const auto srv_dir = servers_.ServerDir(*srv);
    std::string plat_low = srv->platform;
    for (char& c : plat_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    const std::string mc_ver = srv->mc_version;
    const bool is_plugin = servers::ServerManager::IsPluginPlatform(srv->platform);
    const bool is_modded = servers::ServerManager::IsModdedPlatform(srv->platform);
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    server_content_syncing_ = true;
    emit serverContentChanged();

    server_content_sync_thread_ = std::thread([this, srv_id, srv_dir, plat_low, mc_ver, is_plugin, is_modded, cf_key]() {
        auto jstr = [](const nlohmann::json& obj, const char* key) -> std::string {
            auto it = obj.find(key);
            if (it != obj.end() && it->is_string()) return it->get<std::string>();
            return {};
        };

        auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
        std::unordered_map<std::string, ServerUpdateInfo> found_updates;

        if (is_modded) {
            // Identify any untracked mod JARs via Modrinth SHA-1 + CurseForge fingerprint,
            // backfill icons/titles/authors/slugs, check updates, and persist blaze-content.json
            mods::ModPlatform::SyncAndCheckInstalledContent(srv_dir, mc_ver, plat_low, cf_key, manifest);
            for (const auto& m : manifest) {
                if (!m.project_id.empty() && !m.latest_version_id.empty()) {
                    ServerUpdateInfo info;
                    info.has_update = m.has_update;
                    info.latest_version_id = m.latest_version_id;
                    info.latest_version_number = m.latest_version_number;
                    found_updates[srv_id + "|" + m.project_id] = std::move(info);
                }
            }
        } else {
            bool manifest_dirty = false;

            // 0. For plugin servers, identify untracked plugin JARs via Modrinth batch SHA-1 lookup
            if (is_plugin) {
                std::error_code ec;
                const auto pdir = srv_dir / "plugins";
                if (std::filesystem::exists(pdir, ec) && std::filesystem::is_directory(pdir, ec)) {
                    nlohmann::json unknown_hashes = nlohmann::json::array();
                    std::unordered_map<std::string, size_t> hash_to_idx;
                    for (const auto& entry : std::filesystem::directory_iterator(pdir, ec)) {
                        if (!entry.is_regular_file(ec)) continue;
                        std::string raw_name = entry.path().filename().string();
                        if (raw_name.empty() || raw_name[0] == '.') continue;
                        std::string base_low = StripDisabledLower(raw_name);
                        if (base_low.size() < 4 || base_low.compare(base_low.size() - 4, 4, ".jar") != 0) continue;
                        std::string base_name = raw_name;
                        if (base_name.size() > 9 &&
                            ToLowerAscii(base_name.substr(base_name.size() - 9)) == ".disabled") {
                            base_name.resize(base_name.size() - 9);
                        }
                        auto it = std::find_if(manifest.begin(), manifest.end(), [&](const mods::InstalledContentMeta& m) {
                            return m.category == "plugins" && StripDisabledLower(m.file_name) == base_low;
                        });
                        if (it == manifest.end()) {
                            mods::InstalledContentMeta m;
                            m.category = "plugins";
                            m.file_name = base_name;
                            if (auto h = crypto::Sha1FileHex(entry.path())) {
                                m.sha1 = ToLowerAscii(*h);
                                hash_to_idx[m.sha1] = manifest.size();
                                unknown_hashes.push_back(m.sha1);
                            }
                            manifest.push_back(std::move(m));
                        } else if (it->project_id.empty()) {
                            if (it->sha1.empty()) {
                                if (auto h = crypto::Sha1FileHex(entry.path())) {
                                    it->sha1 = ToLowerAscii(*h);
                                    manifest_dirty = true;
                                }
                            }
                            if (!it->sha1.empty()) {
                                hash_to_idx[it->sha1] = static_cast<size_t>(it - manifest.begin());
                                unknown_hashes.push_back(it->sha1);
                            }
                        }
                    }
                    if (!unknown_hashes.empty()) {
                        nlohmann::json body = {{"hashes", unknown_hashes}, {"algorithm", "sha1"}};
                        auto resp = http::Client::PostJson("https://api.modrinth.com/v2/version_files", body.dump());
                        if (resp.Ok()) {
                            try {
                                auto j = nlohmann::json::parse(resp.body);
                                if (j.is_object()) {
                                    for (auto& [hkey, ver_obj] : j.items()) {
                                        auto hit = hash_to_idx.find(ToLowerAscii(hkey));
                                        if (hit == hash_to_idx.end() || !ver_obj.is_object()) continue;
                                        auto& m = manifest[hit->second];
                                        m.platform = "modrinth";
                                        m.project_id = jstr(ver_obj, "project_id");
                                        m.version_id = jstr(ver_obj, "id");
                                        m.version_number = jstr(ver_obj, "version_number");
                                        manifest_dirty = true;
                                    }
                                }
                            } catch (...) {}
                        }
                    }
                }
            }

            // 1. Backfill missing icon_url / title / slug / author for Modrinth entries
            std::vector<std::string> ids_need_meta;
            for (const auto& m : manifest) {
                if (m.platform == "modrinth" && !m.project_id.empty() &&
                    (m.icon_url.empty() || m.title.empty() || m.slug.empty() || m.author.empty())) {
                    ids_need_meta.push_back(m.project_id);
                }
            }
            if (!ids_need_meta.empty()) {
                nlohmann::json id_arr = nlohmann::json::array();
                for (const auto& id : ids_need_meta) id_arr.push_back(id);
                auto presp = http::Client::Get(
                    "https://api.modrinth.com/v2/projects?ids=" + http::Client::UrlEncode(id_arr.dump()),
                    {{"Accept", "application/json"}});
                if (presp.Ok()) {
                    try {
                        auto arr = nlohmann::json::parse(presp.body);
                        if (arr.is_array()) {
                            std::unordered_map<std::string, nlohmann::json> by_id;
                            for (const auto& p : arr) {
                                if (p.is_object()) {
                                    std::string id = jstr(p, "id");
                                    if (!id.empty()) by_id[id] = p;
                                }
                            }
                            for (auto& m : manifest) {
                                auto it = by_id.find(m.project_id);
                                if (it == by_id.end()) continue;
                                const auto& p = it->second;
                                if (m.title.empty()) { std::string t = jstr(p, "title"); if (!t.empty()) { m.title = t; manifest_dirty = true; } }
                                if (m.slug.empty()) { std::string sl = jstr(p, "slug"); if (!sl.empty()) { m.slug = sl; manifest_dirty = true; } }
                                if (m.icon_url.empty()) { std::string ic = jstr(p, "icon_url"); if (!ic.empty()) { m.icon_url = ic; manifest_dirty = true; } }
                                if (m.author.empty()) {
                                    std::string tid = jstr(p, "team");
                                    if (!tid.empty()) {
                                        auto tresp = http::Client::Get(
                                            "https://api.modrinth.com/v2/team/" + http::Client::UrlEncode(tid) + "/members",
                                            {{"Accept", "application/json"}});
                                        if (tresp.Ok()) {
                                            try {
                                                auto tarr = nlohmann::json::parse(tresp.body);
                                                if (tarr.is_array() && !tarr.empty()) {
                                                    std::string chosen_user;
                                                    for (const auto& mem : tarr) {
                                                        if (!mem.is_object() || !mem.contains("user") || !mem["user"].is_object()) continue;
                                                        std::string uname = jstr(mem["user"], "username");
                                                        if (chosen_user.empty()) chosen_user = uname;
                                                        if (ToLowerAscii(jstr(mem, "role")) == "owner" && !uname.empty()) {
                                                            chosen_user = uname;
                                                            break;
                                                        }
                                                    }
                                                    if (!chosen_user.empty()) {
                                                        m.author = chosen_user;
                                                        manifest_dirty = true;
                                                    }
                                                }
                                            } catch (...) {}
                                        }
                                    }
                                }
                            }
                        }
                    } catch (...) {}
                }
            }
            if (manifest_dirty) {
                mods::ModPlatform::SaveContentManifest(srv_dir, manifest);
            }

            // 2. Check for updates for all tracked Modrinth plugins/datapacks
            nlohmann::json loaders = nlohmann::json::array();
            if (is_plugin) {
                if (plat_low == "purpur") loaders = {"purpur", "paper", "spigot", "bukkit"};
                else loaders = {"paper", "spigot", "bukkit"};
            } else {
                loaders = {"datapack"};
            }
            nlohmann::json gvers = nlohmann::json::array({mc_ver});

            for (const auto& m : manifest) {
                if (m.platform != "modrinth" || m.project_id.empty()) continue;
                std::string url = "https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(m.project_id) +
                                  "/version?loaders=" + http::Client::UrlEncode(loaders.dump()) +
                                  "&game_versions=" + http::Client::UrlEncode(gvers.dump());
                auto resp = http::Client::Get(url, {{"Accept", "application/json"}});
                std::string latest_vid, latest_vnum;
                auto parse_top = [&](const std::string& body) -> bool {
                    try {
                        auto arr = nlohmann::json::parse(body);
                        if (!arr.is_array() || arr.empty() || !arr[0].is_object()) return false;
                        latest_vid = jstr(arr[0], "id");
                        latest_vnum = jstr(arr[0], "version_number");
                        return !latest_vid.empty();
                    } catch (...) {
                        return false;
                    }
                };
                bool ok = resp.Ok() && parse_top(resp.body);
                if (!ok && is_plugin) {
                    std::string fb = "https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(m.project_id) +
                                     "/version?loaders=" + http::Client::UrlEncode(loaders.dump());
                    auto fresp = http::Client::Get(fb, {{"Accept", "application/json"}});
                    ok = fresp.Ok() && parse_top(fresp.body);
                }
                if (ok) {
                    ServerUpdateInfo info;
                    info.latest_version_id = latest_vid;
                    info.latest_version_number = latest_vnum;
                    info.has_update = (!m.version_id.empty() && latest_vid != m.version_id);
                    found_updates[srv_id + "|" + m.project_id] = std::move(info);
                }
            }
        }

        QMetaObject::invokeMethod(this, [this, srv_id, found_updates = std::move(found_updates)]() mutable {
            server_content_syncing_ = false;
            for (auto& [k, v] : found_updates) {
                server_updates_by_key_[k] = std::move(v);
            }
            if (const auto* cur = servers_.SelectedServer(); cur && cur->id == srv_id) {
                refreshSelectedServerContent();
            } else {
                emit serverContentChanged();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::bulkUpdateServerContent(const QStringList& fileNames) {
    if (server_running_ || server_busy_ || server_content_updating_ || !server_hub_installing_id_.isEmpty()) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    if (server_hub_install_thread_.joinable()) server_hub_install_thread_.join();

    const std::string srv_id = srv->id;
    const auto srv_dir = servers_.ServerDir(*srv);
    std::string plat_low = srv->platform;
    for (char& c : plat_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    const std::string mc_ver = srv->mc_version;
    const bool is_plugin = servers::ServerManager::IsPluginPlatform(srv->platform);
    const bool is_modded = servers::ServerManager::IsModdedPlatform(srv->platform);
    const std::string cat = is_plugin ? "plugins" : (is_modded ? "mods" : "datapacks");

    auto strip_dis_low = [](std::string s) {
        for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (s.size() > 9 && s.substr(s.size() - 9) == ".disabled") s.resize(s.size() - 9);
        return s;
    };
    std::set<std::string> filter_set;
    for (const QString& fn : fileNames) {
        std::string s = strip_dis_low(fn.trimmed().toStdString());
        if (!s.empty()) filter_set.insert(std::move(s));
    }

    struct UpdateJob {
        mods::InstalledContentMeta meta;
        std::string target_version_id;
    };
    std::vector<UpdateJob> jobs;
    auto manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
    for (const auto& m : manifest) {
        if (m.platform != "modrinth" || m.project_id.empty() || m.pinned) continue;
        if (!filter_set.empty() && filter_set.count(strip_dis_low(m.file_name)) == 0) continue;
        auto uit = server_updates_by_key_.find(srv_id + "|" + m.project_id);
        if (uit != server_updates_by_key_.end() && uit->second.has_update && !uit->second.latest_version_id.empty()) {
            jobs.push_back({m, uit->second.latest_version_id});
        }
    }
    if (jobs.empty()) return;

    bool snap_auto = false;
    int snap_max_auto = 15;
    bool snap_backup_jars = true;
    EffectiveSnapshotSettingsForServer(*srv, snap_auto, snap_max_auto, snap_backup_jars);
    const std::string snap_ignore = EffectiveSnapshotIgnorePatternsForServer(*srv);
    const std::string snap_storage = instances_.Config().server_snapshot_storage_mode;
    const instances::SnapshotRuntimeState snap_rt{
        srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};

    server_content_updating_ = true;
    emit serverHubChanged();

    server_hub_install_thread_ = std::thread([this, srv_id, srv_dir, plat_low, is_plugin, is_modded, cat,
                                              jobs = std::move(jobs), snap_auto, snap_max_auto, snap_backup_jars,
                                              snap_ignore, snap_storage, snap_rt]() {
        if (snap_auto) {
            instances::SnapshotMeta sm;
            std::string serr;
            instances::SnapshotManager::CreateSnapshot(
                srv_dir, snap_rt,
                "Before updating " + std::to_string(jobs.size()) + " server " + cat,
                "auto_update", true, snap_backup_jars, snap_storage, snap_max_auto, snap_ignore, sm, serr);
        }

        auto jstr = [](const nlohmann::json& obj, const char* key) -> std::string {
            auto it = obj.find(key);
            if (it != obj.end() && it->is_string()) return it->get<std::string>();
            return {};
        };

        std::filesystem::path target_dir = is_plugin ? (srv_dir / "plugins")
                                                     : (is_modded ? (srv_dir / "mods") : (srv_dir / "world" / "datapacks"));
        std::error_code ec;
        std::filesystem::create_directories(target_dir, ec);

        auto mf = mods::ModPlatform::LoadContentManifest(srv_dir);
        std::vector<std::string> updated_pids;
        int updated_count = 0;

        for (const auto& job : jobs) {
            auto vresp = http::Client::Get(
                "https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(job.target_version_id),
                {{"Accept", "application/json"}});
            if (!vresp.Ok()) continue;
            try {
                auto v = nlohmann::json::parse(vresp.body);
                if (!v.is_object() || !v.contains("files") || !v["files"].is_array() || v["files"].empty()) continue;
                const nlohmann::json* chosen = &v["files"][0];
                for (const auto& f : v["files"]) {
                    if (f.is_object() && f.contains("primary") && f["primary"].is_boolean() && f["primary"].get<bool>()) {
                        chosen = &f;
                        break;
                    }
                }
                std::string dl_url = jstr(*chosen, "url");
                std::string new_fn = jstr(*chosen, "filename");
                std::string new_vnum = jstr(v, "version_number");
                std::string new_sha1 = (chosen->contains("hashes") && (*chosen)["hashes"].is_object())
                                           ? jstr((*chosen)["hashes"], "sha1") : "";
                if (dl_url.empty() || new_fn.empty()) continue;

                // Preserve disabled state if the old file was disabled
                bool was_disabled = !std::filesystem::exists(target_dir / job.meta.file_name, ec) &&
                                    std::filesystem::exists(target_dir / (job.meta.file_name + ".disabled"), ec);
                std::string dl_err;
                auto dst = target_dir / (was_disabled ? (new_fn + ".disabled") : new_fn);
                if (!http::Client::DownloadFile(dl_url, dst, dl_err)) continue;

                if (ToLowerAscii(job.meta.file_name) != ToLowerAscii(new_fn)) {
                    std::filesystem::remove(target_dir / job.meta.file_name, ec);
                    std::filesystem::remove(target_dir / (job.meta.file_name + ".disabled"), ec);
                }
                for (auto& m : mf) {
                    if (m.project_id == job.meta.project_id) {
                        m.version_id = job.target_version_id;
                        m.version_number = new_vnum;
                        m.file_name = new_fn;
                        m.sha1 = new_sha1;
                        m.installed_loader = plat_low;
                        break;
                    }
                }
                updated_pids.push_back(job.meta.project_id);
                ++updated_count;
            } catch (...) {}
        }

        if (updated_count > 0) {
            mods::ModPlatform::SaveContentManifest(srv_dir, mf);
        }

        QMetaObject::invokeMethod(this, [this, srv_id, cat, updated_count, updated_pids]() {
            server_content_updating_ = false;
            for (const auto& pid : updated_pids) {
                server_updates_by_key_.erase(srv_id + "|" + pid);
            }
            if (updated_count > 0) {
                notice_banner_ = QString("Updated %1 server %2.")
                                     .arg(updated_count)
                                     .arg(cat == "plugins" ? (updated_count == 1 ? "plugin" : "plugins") : (updated_count == 1 ? "mod" : "mods"));
                AppendServerLog("[SERVER] " + notice_banner_.toStdString());
                refreshSelectedServerContent();
                refreshServerSnapshots();
                if (snapshot_target_is_server_) refreshInstanceSnapshots();
            }
            emit serverHubChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::updateAllServerContent() {
    bulkUpdateServerContent(QStringList{});
}

void BlazeBackend::importServerContentFile(const QString& fileUrlOrPath) {
    const auto* srv = servers_.SelectedServer();
    if (!srv || fileUrlOrPath.trimmed().isEmpty()) return;

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));

    std::string cat = servers::ServerManager::IsPluginPlatform(srv->platform) ? "plugins" : "mods";
    std::string err;
    if (instances::InstanceContent::ImportLocalFile(servers_.ServerDir(*srv), cat, src, err)) {
        AppendServerLog("[SERVER] Added " + src.filename().string() + " into " + cat + "/", srv->id);
        notice_banner_ = QString::fromStdString("Added " + src.filename().string() + " to server " + cat + ".");
        refreshSelectedServerContent();
        syncSelectedServerContent();
        emit stateChanged();
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::refreshServerSnapshots() {
    const auto* srv = servers_.SelectedServer();
    if (!srv) {
        server_snapshots_.clear();
        server_snapshots_storage_label_.clear();
        emit serverSnapshotsChanged();
        return;
    }
    auto srv_dir = servers_.ServerDir(*srv);
    auto list = instances::SnapshotManager::ListSnapshots(srv_dir);
    uint64_t bytes = instances::SnapshotManager::GetTotalStorageBytes(srv_dir);

    QVariantList out;
    for (const auto& s : list) {
        QVariantMap m;
        m["id"] = QString::fromStdString(s.id);
        m["parentId"] = QString::fromStdString(s.parent_id);
        m["label"] = QString::fromStdString(s.label);
        m["trigger"] = QString::fromStdString(s.trigger);
        m["isAuto"] = s.is_auto;
        m["isHead"] = s.is_head;
        m["createdAt"] = QString::fromStdString(s.created_at);
        m["mcVersion"] = QString::fromStdString(s.mc_version);
        m["loader"] = QString::fromStdString(s.loader);
        m["modCount"] = s.mod_count;
        m["configCount"] = s.config_file_count;
        m["hasJarBackups"] = s.has_jar_backups;
        out.append(m);
    }

    QString sz_label;
    if (bytes >= 1024ULL * 1024ULL) {
        sz_label = QString::number(static_cast<double>(bytes) / (1024.0 * 1024.0), 'f', 2) + " MB";
    } else if (bytes >= 1024ULL) {
        sz_label = QString::number(bytes / 1024ULL) + " KB";
    } else {
        sz_label = QString::number(bytes) + " B";
    }

    server_snapshots_ = out;
    server_snapshots_storage_label_ = sz_label;
    emit serverSnapshotsChanged();
}

void BlazeBackend::createServerSnapshot(const QString& label) {
    if (server_snapshots_busy_) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    if (server_snap_thread_.joinable()) server_snap_thread_.join();

    auto srv_dir = servers_.ServerDir(*srv);
    instances::SnapshotRuntimeState rt{srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};
    std::string lbl = label.trimmed().isEmpty() ? "Manual Server Snapshot" : label.trimmed().toStdString();
    const auto cfg = instances_.Config();

    server_snapshots_busy_ = true;
    emit serverSnapshotsChanged();

    server_snap_thread_ = std::thread([this, srv_dir, rt, lbl, cfg]() {
        instances::SnapshotMeta meta;
        std::string err;
        const std::string ignore_pat = cfg.server_snapshot_ignore_customized
                                           ? cfg.server_snapshot_ignore_patterns
                                           : instances::SnapshotManager::DefaultServerIgnorePatterns();
        bool ok = instances::SnapshotManager::CreateSnapshot(
            srv_dir,
            rt,
            lbl,
            "manual",
            false,
            cfg.server_snapshot_backup_jars,
            cfg.server_snapshot_storage_mode,
            cfg.server_max_auto_snapshots,
            ignore_pat,
            meta,
            err);
        QMetaObject::invokeMethod(this, [this, ok, err, meta]() {
            server_snapshots_busy_ = false;
            if (ok) {
                notice_banner_ = QString::fromStdString("Created server snapshot '" + meta.label + "'.");
                AppendServerLog("[SERVER] Snapshot created: " + meta.label);
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            refreshServerSnapshots();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::rollbackServerSnapshot(const QString& snapshotId) {
    if (server_snapshots_busy_) return;
    if (server_running_ || server_busy_) {
        error_banner_ = QStringLiteral("Stop the server before rolling back a snapshot.");
        emit stateChanged();
        return;
    }
    const auto* srv = servers_.SelectedServer();
    if (!srv || snapshotId.trimmed().isEmpty()) return;
    if (server_snap_thread_.joinable()) server_snap_thread_.join();

    auto srv_dir = servers_.ServerDir(*srv);
    instances::SnapshotRuntimeState rt{srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};
    std::string sid = snapshotId.toStdString();
    const auto cfg = instances_.Config();
    std::string cf_key = cfg.EffectiveCfApiKey();

    server_snapshots_busy_ = true;
    emit serverSnapshotsChanged();

    server_snap_thread_ = std::thread([this, srv_dir, rt, sid, cfg, cf_key]() {
        instances::SnapshotRollbackResult res;
        std::string err;
        const std::string ignore_pat = cfg.server_snapshot_ignore_customized
                                           ? cfg.server_snapshot_ignore_patterns
                                           : instances::SnapshotManager::DefaultServerIgnorePatterns();
        bool ok = instances::SnapshotManager::RollbackSnapshot(
            srv_dir,
            rt,
            sid,
            true,
            true,
            true,
            cfg.server_snapshot_backup_jars,
            cfg.server_snapshot_storage_mode,
            cf_key,
            cfg.server_max_auto_snapshots,
            ignore_pat,
            res,
            err,
            false);
        QMetaObject::invokeMethod(this, [this, ok, err, res]() {
            server_snapshots_busy_ = false;
            if (ok) {
                notice_banner_ = QString("Restored server snapshot (%1 mods/plugins, %2 config files).")
                                     .arg(res.mods_restored)
                                     .arg(res.files_restored);
                AppendServerLog("[SERVER] Rolled back server snapshot (" + std::to_string(res.mods_restored) +
                                " mods/plugins, " + std::to_string(res.files_restored) + " configs).");
                refreshSelectedServerPlayers();
                refreshSelectedServerContent();
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            refreshServerSnapshots();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::deleteServerSnapshot(const QString& snapshotId) {
    if (server_snapshots_busy_) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv || snapshotId.trimmed().isEmpty()) return;
    std::string err;
    if (!instances::SnapshotManager::DeleteSnapshot(servers_.ServerDir(*srv), snapshotId.toStdString(), err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return;
    }
    refreshServerSnapshots();
}

QVariantMap BlazeBackend::computeServerSnapshotDiff(const QString& snapshotId) const {
    QVariantMap out;
    const auto* srv = servers_.SelectedServer();
    if (!srv) return out;
    auto srv_dir = servers_.ServerDir(*srv);
    const auto& cfg = instances_.Config();
    const std::string ignore_pat = cfg.snapshot_ignore_customized
                                       ? cfg.snapshot_ignore_patterns
                                       : instances::SnapshotManager::DefaultIgnorePatterns();
    instances::SnapshotRuntimeState rt{srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};

    instances::SnapshotDiffResult diff;
    std::string err;
    bool ok = false;
    if (snapshotId == QStringLiteral("__WORKING__") || snapshotId.isEmpty()) {
        std::string head_id = instances::SnapshotManager::GetHeadSnapshotId(srv_dir);
        if (head_id.empty()) {
            out["hasChanges"] = false;
            out["noSnapshots"] = true;
            return out;
        }
        ok = instances::SnapshotManager::ComputeDiff(srv_dir, head_id, "", rt, ignore_pat, diff, err);
    } else {
        ok = instances::SnapshotManager::ComputeCommitDiff(srv_dir, snapshotId.toStdString(), diff, err);
    }
    if (!ok) return out;

    QVariantList rlist, mlist, flist;
    for (const auto& rd : diff.runtime_diffs) {
        QVariantMap m;
        m["field"] = QString::fromStdString(rd.field);
        m["label"] = QString::fromStdString(rd.label);
        m["oldValue"] = QString::fromStdString(rd.old_value);
        m["newValue"] = QString::fromStdString(rd.new_value);
        rlist.append(m);
    }
    for (const auto& md : diff.mod_diffs) {
        QVariantMap m;
        m["category"] = QString::fromStdString(md.category);
        m["status"] = QString::fromStdString(md.status);
        m["displayName"] = QString::fromStdString(md.display_name);
        m["oldVersion"] = QString::fromStdString(md.old_version);
        m["newVersion"] = QString::fromStdString(md.new_version);
        m["oldFile"] = QString::fromStdString(md.old_file);
        m["newFile"] = QString::fromStdString(md.new_file);
        mlist.append(m);
    }
    for (const auto& fd : diff.file_diffs) {
        QVariantMap m;
        m["relPath"] = QString::fromStdString(fd.rel_path);
        m["status"] = QString::fromStdString(fd.status);
        m["oldSize"] = static_cast<qint64>(fd.old_size);
        m["newSize"] = static_cast<qint64>(fd.new_size);
        m["isBinary"] = fd.is_binary;
        flist.append(m);
    }

    out["baseLabel"] = QString::fromStdString(diff.base_label);
    out["targetLabel"] = QString::fromStdString(diff.target_label);
    out["runtimeDiffs"] = rlist;
    out["modDiffs"] = mlist;
    out["fileDiffs"] = flist;
    out["hasChanges"] = (!rlist.isEmpty() || !mlist.isEmpty() || !flist.isEmpty());
    return out;
}

void BlazeBackend::searchServerHub(const QString& query, const QString& sortBy, int page, bool filterVersion) {
    const auto* srv = servers_.SelectedServer();
    if (!srv) return;
    if (server_hub_thread_.joinable()) server_hub_thread_.join();

    auto srv_dir = servers_.ServerDir(*srv);
    std::string plat = srv->platform;
    std::string plat_low = plat;
    for (char& c : plat_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    std::string mc_ver = srv->mc_version;
    bool is_plugin = servers::ServerManager::IsPluginPlatform(plat);
    bool is_modded = servers::ServerManager::IsModdedPlatform(plat);
    std::string q = query.trimmed().toStdString();
    std::string sort_s = sortBy.trimmed().isEmpty() ? "downloads" : sortBy.trimmed().toStdString();
    int pg = std::max(1, page);

    server_hub_busy_ = true;
    server_hub_error_.clear();
    emit serverHubChanged();

    server_hub_thread_ = std::thread([this, srv_dir, plat_low, mc_ver, is_plugin, is_modded, q, sort_s, pg, filterVersion]() {
        // Index already-installed project IDs & slugs from blaze-content.json
        std::set<std::string> installed_ids;
        std::set<std::string> installed_slugs;
        for (const auto& it : mods::ModPlatform::LoadContentManifest(srv_dir)) {
            if (!it.project_id.empty()) installed_ids.insert(it.project_id);
            if (!it.slug.empty()) installed_slugs.insert(it.slug);
        }

        // Build Modrinth facets array
        nlohmann::json facets = nlohmann::json::array();
        if (is_plugin) {
            // Include both pure plugins and cross-platform projects (e.g. ViaVersion, Geyser) tagged for Paper/Spigot/Bukkit
            facets.push_back(nlohmann::json::array({"project_type:plugin", "project_type:mod"}));
            if (plat_low == "purpur") {
                facets.push_back(nlohmann::json::array({"categories:purpur", "categories:paper", "categories:spigot", "categories:bukkit"}));
            } else {
                facets.push_back(nlohmann::json::array({"categories:paper", "categories:spigot", "categories:bukkit"}));
            }
        } else if (is_modded) {
            facets.push_back(nlohmann::json::array({"project_type:mod"}));
            facets.push_back(nlohmann::json::array({"categories:" + plat_low}));
            facets.push_back(nlohmann::json::array({"server_side:required", "server_side:optional"}));
        } else {
            facets.push_back(nlohmann::json::array({"project_type:datapack"}));
        }
        if (filterVersion && !mc_ver.empty()) {
            facets.push_back(nlohmann::json::array({"versions:" + mc_ver}));
        }

        const int page_size = 20;
        const int offset = (pg - 1) * page_size;
        std::string url = "https://api.modrinth.com/v2/search?limit=" + std::to_string(page_size) +
                          "&offset=" + std::to_string(offset) +
                          "&index=" + http::Client::UrlEncode(sort_s) +
                          "&query=" + http::Client::UrlEncode(q) +
                          "&facets=" + http::Client::UrlEncode(facets.dump());

        auto jstr = [](const nlohmann::json& obj, const char* key, const std::string& fallback = "") -> std::string {
            auto it = obj.find(key);
            if (it != obj.end() && it->is_string()) return it->get<std::string>();
            return fallback;
        };

        auto resp = http::Client::Get(url, {{"Accept", "application/json"}});
        QVariantList out;
        int total_hits = 0;
        QString err_str;
        if (!resp.Ok()) {
            err_str = QString::fromStdString(
                !resp.error.empty()
                    ? resp.error
                    : ("Modrinth API returned HTTP " + std::to_string(resp.status_code)));
        } else {
            try {
                auto j = nlohmann::json::parse(resp.body);
                if (j.contains("total_hits") && j["total_hits"].is_number_integer()) {
                    total_hits = std::max(0, j["total_hits"].get<int>());
                }
                if (j.contains("hits") && j["hits"].is_array()) {
                    for (const auto& h : j["hits"]) {
                        if (!h.is_object()) continue;
                        std::string pid = jstr(h, "project_id");
                        if (pid.empty()) continue;
                        std::string slug = jstr(h, "slug");
                        QVariantMap row;
                        row["projectId"] = QString::fromStdString(pid);
                        row["slug"] = QString::fromStdString(slug);
                        row["title"] = QString::fromStdString(jstr(h, "title", slug.empty() ? "Untitled" : slug));
                        row["author"] = QString::fromStdString(jstr(h, "author"));
                        row["summary"] = QString::fromStdString(jstr(h, "description"));
                        std::string icon_url = jstr(h, "icon_url");
                        row["iconUrl"] = QString::fromStdString(icon_url);
                        row["iconKey"] = EncodeModIconKey(icon_url, false);
                        uint64_t dl = 0;
                        if (h.contains("downloads") && h["downloads"].is_number_unsigned()) {
                            dl = h["downloads"].get<uint64_t>();
                        } else if (h.contains("downloads") && h["downloads"].is_number_integer()) {
                            dl = static_cast<uint64_t>(std::max<int64_t>(0, h["downloads"].get<int64_t>()));
                        }
                        row["downloads"] = static_cast<qint64>(dl);
                        row["installed"] = (installed_ids.count(pid) > 0 || (!slug.empty() && installed_slugs.count(slug) > 0));
                        out.append(std::move(row));
                    }
                }
            } catch (const std::exception& e) {
                err_str = QString("Failed to parse Modrinth response: %1").arg(QString::fromUtf8(e.what()));
            }
        }

        QMetaObject::invokeMethod(this, [this, out, total_hits, err_str]() {
            server_hub_results_ = out;
            server_hub_total_hits_ = total_hits;
            server_hub_error_ = err_str;
            server_hub_busy_ = false;
            emit serverHubChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::installServerHubProject(const QString& projectId,
                                           const QString& title,
                                           const QString& slug,
                                           const QString& iconUrl,
                                           const QString& author,
                                           const QString& specificVersionId) {
    if (!server_hub_installing_id_.isEmpty() || server_content_updating_) return;
    const auto* srv = servers_.SelectedServer();
    if (!srv || projectId.trimmed().isEmpty()) return;
    if (server_hub_install_thread_.joinable()) server_hub_install_thread_.join();

    const std::string srv_id = srv->id;
    auto srv_dir = servers_.ServerDir(*srv);
    std::string plat_low = srv->platform;
    for (char& c : plat_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    std::string mc_ver = srv->mc_version;
    bool is_plugin = servers::ServerManager::IsPluginPlatform(srv->platform);
    bool is_modded = servers::ServerManager::IsModdedPlatform(srv->platform);
    std::string pid = projectId.trimmed().toStdString();
    std::string title_s = title.toStdString();
    std::string slug_s = slug.toStdString();
    std::string icon_s = iconUrl.toStdString();
    std::string author_s = author.toStdString();
    std::string spec_vid = specificVersionId.trimmed().toStdString();

    bool snap_auto = false;
    int snap_max_auto = 15;
    bool snap_backup_jars = true;
    EffectiveSnapshotSettingsForServer(*srv, snap_auto, snap_max_auto, snap_backup_jars);
    const std::string snap_ignore = EffectiveSnapshotIgnorePatternsForServer(*srv);
    const std::string snap_storage = instances_.Config().server_snapshot_storage_mode;
    const instances::SnapshotRuntimeState snap_rt{
        srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};

    server_hub_installing_id_ = projectId;
    emit serverHubChanged();

    server_hub_install_thread_ = std::thread([this, srv_id, srv_dir, plat_low, mc_ver, is_plugin, is_modded, pid, title_s, slug_s, icon_s, author_s, spec_vid,
                                              snap_auto, snap_max_auto, snap_backup_jars, snap_ignore, snap_storage, snap_rt]() {
        nlohmann::json loaders = nlohmann::json::array();
        if (is_plugin) {
            if (plat_low == "purpur") loaders = {"purpur", "paper", "spigot", "bukkit"};
            else loaders = {"paper", "spigot", "bukkit"};
        } else if (is_modded) {
            loaders = {plat_low};
        } else {
            loaders = {"datapack"};
        }

        std::string dl_url, file_name, ver_id, ver_num, sha1;
        std::string err;

        auto pick_from_version_obj = [&](const nlohmann::json& v) -> bool {
            auto jstr = [](const nlohmann::json& obj, const char* key) -> std::string {
                auto it = obj.find(key);
                if (it != obj.end() && it->is_string()) return it->get<std::string>();
                return {};
            };
            if (!v.is_object()) return false;
            ver_id = jstr(v, "id");
            ver_num = jstr(v, "version_number");
            if (!v.contains("files") || !v["files"].is_array() || v["files"].empty()) return false;
            const nlohmann::json* chosen = &v["files"][0];
            for (const auto& f : v["files"]) {
                if (f.is_object() && f.contains("primary") && f["primary"].is_boolean() && f["primary"].get<bool>()) {
                    chosen = &f;
                    break;
                }
            }
            if (!chosen->is_object()) return false;
            dl_url = jstr(*chosen, "url");
            file_name = jstr(*chosen, "filename");
            if (chosen->contains("hashes") && (*chosen)["hashes"].is_object()) {
                sha1 = jstr((*chosen)["hashes"], "sha1");
            }
            return !dl_url.empty() && !file_name.empty();
        };

        auto pick_version = [&](const std::string& body) -> bool {
            try {
                auto arr = nlohmann::json::parse(body);
                if (!arr.is_array() || arr.empty()) return false;
                return pick_from_version_obj(arr[0]);
            } catch (...) {
                return false;
            }
        };

        bool found = false;
        if (!spec_vid.empty()) {
            auto sresp = http::Client::Get(
                "https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(spec_vid),
                {{"Accept", "application/json"}});
            if (sresp.Ok()) {
                try {
                    found = pick_from_version_obj(nlohmann::json::parse(sresp.body));
                } catch (...) {}
            }
        } else {
            nlohmann::json gvers = nlohmann::json::array({mc_ver});
            std::string vurl = "https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(pid) +
                               "/version?loaders=" + http::Client::UrlEncode(loaders.dump()) +
                               "&game_versions=" + http::Client::UrlEncode(gvers.dump());
            auto resp = http::Client::Get(vurl, {{"Accept", "application/json"}});
            found = resp.Ok() && pick_version(resp.body);
            if (!found) {
                std::string fallback_url = "https://api.modrinth.com/v2/project/" + http::Client::UrlEncode(pid) +
                                           "/version?loaders=" + http::Client::UrlEncode(loaders.dump());
                auto fresp = http::Client::Get(fallback_url, {{"Accept", "application/json"}});
                found = fresp.Ok() && pick_version(fresp.body);
            }
        }

        bool ok = false;
        if (!found) {
            err = "No compatible Modrinth release found for " + title_s + " (" + plat_low + " " + mc_ver + ").";
        } else {
            if (snap_auto) {
                instances::SnapshotMeta sm;
                std::string serr;
                instances::SnapshotManager::CreateSnapshot(
                    srv_dir, snap_rt,
                    "Before installing " + title_s, "auto_install", true,
                    snap_backup_jars, snap_storage, snap_max_auto, snap_ignore, sm, serr);
            }
            std::string cat = is_plugin ? "plugins" : (is_modded ? "mods" : "datapacks");
            std::filesystem::path target_dir = is_plugin ? (srv_dir / "plugins")
                                                         : (is_modded ? (srv_dir / "mods") : (srv_dir / "world" / "datapacks"));
            std::error_code ec;
            std::filesystem::create_directories(target_dir, ec);

            // Detect any previous file & pinned status for this project (for clean updates)
            auto prev_manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
            bool prev_pinned = false;
            std::string prev_fn;
            std::string prev_author;
            std::string prev_icon;
            std::string prev_slug;
            for (const auto& pm : prev_manifest) {
                if (pm.category == cat && pm.project_id == pid) {
                    prev_pinned = pm.pinned;
                    prev_fn = pm.file_name;
                    prev_author = pm.author;
                    prev_icon = pm.icon_url;
                    prev_slug = pm.slug;
                    break;
                }
            }

            auto dst = target_dir / file_name;
            ok = http::Client::DownloadFile(dl_url, dst, err);
            if (ok) {
                if (!prev_fn.empty() && ToLowerAscii(prev_fn) != ToLowerAscii(file_name)) {
                    std::filesystem::remove(target_dir / prev_fn, ec);
                    std::filesystem::remove(target_dir / (prev_fn + ".disabled"), ec);
                }
                prev_manifest.erase(std::remove_if(prev_manifest.begin(), prev_manifest.end(), [&](const mods::InstalledContentMeta& m) {
                    return m.category == cat && (m.project_id == pid || ToLowerAscii(m.file_name) == ToLowerAscii(file_name));
                }), prev_manifest.end());
                mods::InstalledContentMeta meta;
                meta.category = cat;
                meta.platform = "modrinth";
                meta.project_id = pid;
                meta.slug = slug_s.empty() ? prev_slug : slug_s;
                meta.title = title_s;
                meta.author = author_s.empty() ? prev_author : author_s;
                meta.icon_url = icon_s.empty() ? prev_icon : icon_s;
                meta.version_id = ver_id;
                meta.version_number = ver_num;
                meta.file_name = file_name;
                meta.sha1 = sha1;
                meta.installed_loader = plat_low;
                meta.pinned = prev_pinned;
                prev_manifest.push_back(std::move(meta));
                mods::ModPlatform::SaveContentManifest(srv_dir, prev_manifest);
            }
        }

        QMetaObject::invokeMethod(this, [this, srv_id, ok, err, pid, title_s, file_name]() {
            server_hub_installing_id_.clear();
            if (ok) {
                server_updates_by_key_.erase(srv_id + "|" + pid);
                for (int i = 0; i < server_hub_results_.size(); ++i) {
                    QVariantMap m = server_hub_results_[i].toMap();
                    if (m.value("projectId").toString().toStdString() == pid) {
                        m["installed"] = true;
                        server_hub_results_[i] = m;
                    }
                }
                notice_banner_ = QString::fromStdString("Installed '" + title_s + "' (" + file_name + ").");
                AppendServerLog("[SERVER] Installed from Modrinth: " + title_s + " (" + file_name + ")", srv_id);
                refreshSelectedServerContent();
                refreshServerSnapshots();
                if (snapshot_target_is_server_) {
                    refreshInstanceSnapshots();
                }
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit serverHubChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::CheckAllModpackUpdatesAsync() {
    struct Target {
        std::string inst_id;
        std::string platform;
        std::string project_id;
        std::string current_ver_id;
        std::string current_ver_name;
    };
    std::vector<Target> targets;
    for (const auto& inst : instances_.Instances()) {
        if (inst.modpack_project_id.empty()) continue;
        targets.push_back({
            inst.id,
            inst.modpack_platform.empty() ? "modrinth" : inst.modpack_platform,
            inst.modpack_project_id,
            inst.modpack_version_id,
            inst.modpack_version_name
        });
    }
    if (targets.empty()) return;

    if (modpack_update_check_thread_.joinable()) modpack_update_check_thread_.join();
    std::string cf_key = instances_.Config().EffectiveCfApiKey();

    modpack_update_check_thread_ = std::thread([this, targets = std::move(targets), cf_key]() {
        std::unordered_map<std::string, ModpackUpdateInfo> results;
        for (const auto& t : targets) {
            if (cancel_download_.load()) break;
            std::vector<mods::ModpackVersionInfo> vers;
            std::string err;
            if (!mods::ModPlatform::FetchModpackVersions(t.platform, t.project_id, cf_key, vers, err) || vers.empty()) {
                continue;
            }
            const auto& latest = vers.front();
            ModpackUpdateInfo info;
            info.latest_version_id = latest.version_id;
            info.latest_version_name = latest.version_number.empty() ? latest.name : latest.version_number;
            info.latest_mc_version = latest.mc_version;
            if (!t.current_ver_id.empty()) {
                info.has_update = (latest.version_id != t.current_ver_id);
            } else if (!t.current_ver_name.empty()) {
                info.has_update = (info.latest_version_name != t.current_ver_name);
            }
            results[t.inst_id] = std::move(info);
        }

        if (results.empty()) return;
        QMetaObject::invokeMethod(this, [this, results = std::move(results)]() mutable {
            int upd_count = 0;
            for (auto& [iid, info] : results) {
                if (info.has_update) ++upd_count;
                modpack_updates_[iid] = std::move(info);
            }
            if (upd_count > 0) {
                AppendLog("[MODPACK] Found updates available for " + std::to_string(upd_count) + " modpack instance(s).");
            }
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::fetchSelectedModpackVersions() {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || inst->modpack_project_id.empty()) {
        modpack_versions_.clear();
        emit modpackVersionsChanged();
        return;
    }

    ++modpack_versions_gen_;
    if (modpack_versions_busy_) {
        pending_modpack_versions_refresh_ = true;
        return;
    }
    if (modpack_versions_thread_.joinable()) modpack_versions_thread_.join();

    modpack_versions_busy_ = true;
    emit modpackVersionsChanged();

    const uint64_t gen = modpack_versions_gen_;
    const std::string inst_id = inst->id;
    const std::string plat = inst->modpack_platform.empty() ? "modrinth" : inst->modpack_platform;
    const std::string pid = inst->modpack_project_id;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    modpack_versions_thread_ = std::thread([this, gen, inst_id, plat, pid, cf_key]() {
        std::vector<mods::ModpackVersionInfo> vers;
        std::string err;
        bool ok = mods::ModPlatform::FetchModpackVersions(plat, pid, cf_key, vers, err);
        QVariantList qlist;
        if (ok) {
            for (const auto& v : vers) {
                QVariantMap m;
                m["versionId"] = QString::fromStdString(v.version_id);
                m["versionNumber"] = QString::fromStdString(v.version_number.empty() ? v.name : v.version_number);
                QString label = QString::fromStdString(v.version_number.empty() ? v.name : v.version_number);
                if (!v.mc_version.empty()) {
                    label += QString("  (MC %1%2)")
                                 .arg(QString::fromStdString(v.mc_version),
                                      v.loader.empty() ? QString() : QString(" " + QString::fromStdString(v.loader)));
                }
                m["label"] = label;
                m["mcVersion"] = QString::fromStdString(v.mc_version);
                m["loader"] = QString::fromStdString(v.loader);
                qlist.append(m);
            }
        }
        QMetaObject::invokeMethod(this, [this, gen, inst_id, qlist = std::move(qlist)]() mutable {
            modpack_versions_busy_ = false;
            const auto* cur = instances_.SelectedInstance();
            if (cur && cur->id == inst_id && gen == modpack_versions_gen_) {
                modpack_versions_ = std::move(qlist);
                // Update modpack update notification state directly from the fresh version list
                if (!modpack_versions_.isEmpty()) {
                    const QVariantMap latest = modpack_versions_.first().toMap();
                    ModpackUpdateInfo info;
                    info.latest_version_id = latest.value("versionId").toString().toStdString();
                    info.latest_version_name = latest.value("versionNumber").toString().toStdString();
                    info.latest_mc_version = latest.value("mcVersion").toString().toStdString();
                    if (!cur->modpack_version_id.empty()) {
                        info.has_update = (info.latest_version_id != cur->modpack_version_id);
                    } else if (!cur->modpack_version_name.empty()) {
                        info.has_update = (info.latest_version_name != cur->modpack_version_name);
                    }
                    modpack_updates_[inst_id] = std::move(info);
                }
                // Backfill human-readable version name if missing on older saved instances
                if (auto* mut = instances_.FindById(inst_id); mut && mut->modpack_version_name.empty() && !modpack_versions_.isEmpty()) {
                    for (const QVariant& vv : modpack_versions_) {
                        const QVariantMap vm = vv.toMap();
                        if (!mut->modpack_version_id.empty() &&
                            vm.value("versionId").toString().toStdString() == mut->modpack_version_id) {
                            mut->modpack_version_name = vm.value("versionNumber").toString().toStdString();
                            instances_.Save();
                            break;
                        }
                    }
                }
                emit stateChanged();
            }
            emit modpackVersionsChanged();
            if (pending_modpack_versions_refresh_) {
                pending_modpack_versions_refresh_ = false;
                fetchSelectedModpackVersions();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::reinstallOrSwitchModpack(const QString& targetVersionId) {
    if (is_busy_ || selectedRunning() || mods_busy_) return;
    auto* sel = instances_.SelectedInstance();
    if (!sel) return;

    if (sel->modpack_project_id.empty()) {
        prepareSelectedAgain();
        return;
    }

    if (mods_thread_.joinable()) mods_thread_.join();
    mods_busy_ = true;
    download_active_ = true;
    is_busy_ = true;
    progress_pct_ = 4;
    mods_progress_ = 4;
    mods_activity_title_ = QStringLiteral("Reconfiguring Modpack");
    mods_status_ = QStringLiteral("Preparing modpack version switch...");
    status_text_ = QStringLiteral("Reconfiguring modpack...");
    error_banner_.clear();
    cancel_download_.store(false);
    emit modsChanged();
    emit stateChanged();
    emit launchProgressChanged();

    std::string inst_id = sel->id;
    std::string plat = sel->modpack_platform.empty() ? "modrinth" : sel->modpack_platform;
    std::string pid = sel->modpack_project_id;
    std::string req_ver = targetVersionId.trimmed().isEmpty() ? sel->modpack_version_id : targetVersionId.trimmed().toStdString();
    std::string cf_key = instances_.Config().EffectiveCfApiKey();
    std::filesystem::path game_dir = instances_.InstanceGameDir(*sel);
    instances::SnapshotRuntimeState snap_rt{
        sel->mc_version, sel->loader, sel->loader_version, sel->extra_jvm_args};
    std::string snap_ignore = EffectiveSnapshotIgnorePatternsFor(*sel);
    std::string cur_mp_ver = sel->modpack_version_name;
    std::string snap_storage = instances_.Config().snapshot_storage_mode;
    bool snap_auto = false;
    int snap_max_auto = 15;
    bool snap_jars = true;
    EffectiveSnapshotSettingsFor(*sel, snap_auto, snap_max_auto, snap_jars);

    mods_thread_ = std::thread([this, inst_id, plat, pid, req_ver, cf_key, game_dir,
                                snap_rt, snap_ignore, snap_storage, cur_mp_ver, snap_auto, snap_max_auto, snap_jars]() {
        if (snap_auto) {
            instances::SnapshotMeta sm;
            std::string serr;
            std::string slabel = "Before Modpack Update" + (cur_mp_ver.empty() ? "" : (" (from " + cur_mp_ver + ")"));
            if (instances::SnapshotManager::CreateSnapshot(
                    game_dir, snap_rt, slabel, "auto_modpack", true, snap_jars, snap_storage, snap_max_auto, snap_ignore, sm, serr)) {
                AppendLog("[SNAPSHOT] Auto-created '" + sm.label + "'", inst_id);
            }
        }
        mods::InstalledModpackSpec spec;
        std::string err;
        bool ok = mods::ModPlatform::DownloadAndExtractModpack(
            plat,
            pid,
            "",
            cf_key,
            [game_dir](const mods::InstalledModpackSpec&) { return game_dir; },
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                int clamped = std::clamp(pct, 0, 100);
                QMetaObject::invokeMethod(this, [this, qst, clamped]() {
                    status_text_ = qst;
                    progress_pct_ = clamped;
                    mods_status_ = qst;
                    mods_progress_ = clamped;
                    emit modsChanged();
                    emit launchProgressChanged();
                }, Qt::QueuedConnection);
            },
            cancel_download_,
            spec,
            err,
            req_ver,
            true);

        QMetaObject::invokeMethod(this, [this, ok, inst_id, spec, err]() {
            mods_busy_ = false;
            download_active_ = false;
            is_busy_ = false;
            progress_pct_ = 0;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            mods_status_.clear();
            status_text_ = QStringLiteral("Ready to play");
            if (ok) {
                if (auto* ptr = instances_.FindById(inst_id)) {
                    if (!spec.mc_version.empty()) ptr->mc_version = spec.mc_version;
                    if (!spec.loader.empty()) ptr->loader = spec.loader;
                    ptr->loader_version = spec.loader_version;
                    if (!spec.version_id.empty()) ptr->modpack_version_id = spec.version_id;
                    if (!spec.version_number.empty()) ptr->modpack_version_name = spec.version_number;
                    instances_.Save();
                    if (auto uit = modpack_updates_.find(inst_id); uit != modpack_updates_.end()) {
                        uit->second.has_update = (!uit->second.latest_version_id.empty() &&
                                                  uit->second.latest_version_id != ptr->modpack_version_id);
                    }
                }
                QString vlabel = QString::fromStdString(!spec.version_number.empty() ? spec.version_number : spec.mc_version);
                notice_banner_ = QString("Reconfigured modpack to %1 (%2 unchanged, %3 downloaded, %4 removed; worlds & settings preserved).")
                                     .arg(vlabel)
                                     .arg(spec.kept_files)
                                     .arg(spec.downloaded_files)
                                     .arg(spec.removed_files);
                AppendLog("[MODPACK] " + notice_banner_.toStdString());
                LoadTrackedContentFast();
                refreshInstanceFiles();
                SyncInstalledContentAsync();
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[MODPACK ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
            emit launchProgressChanged();
            emit contentChanged();
            emit projectDetailsChanged();
        }, Qt::QueuedConnection);
    });
}

// =============================================================================
// Built-In Instance File Manager (.minecraft)
// =============================================================================
namespace {

bool ResolveSafeInstancePath(const std::filesystem::path& game_dir,
                             const QString& rel_q,
                             std::filesystem::path& out_path) {
    std::error_code ec;
    std::filesystem::create_directories(game_dir, ec);
    const auto base = std::filesystem::weakly_canonical(game_dir, ec);
    QString clean = rel_q;
    clean.replace('\\', '/');
    while (clean.startsWith('/')) clean.remove(0, 1);
    if (clean.contains(QStringLiteral(".."))) return false;

    auto candidate = clean.isEmpty() ? base : std::filesystem::weakly_canonical(base / paths::Utf8ToWide(clean.toStdString()), ec);
    std::wstring base_w = base.wstring();
    std::wstring cand_w = candidate.wstring();
    if (cand_w.size() < base_w.size()) return false;
    for (size_t i = 0; i < base_w.size(); ++i) {
        if (towlower(cand_w[i]) != towlower(base_w[i])) return false;
    }
    out_path = std::move(candidate);
    return true;
}

bool IsEditableTextExtension(const std::string& ext_raw) {
    std::string ext = ext_raw;
    for (char& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    static const char* kExts[] = {
        ".txt", ".json", ".json5", ".toml", ".properties", ".cfg", ".conf",
        ".yml", ".yaml", ".ini", ".log", ".mcmeta", ".lang", ".zs", ".snbt"
    };
    for (const char* k : kExts) {
        if (ext == k) return true;
    }
    return false;
}

QString ClassifyFileKind(bool is_dir, bool is_editable, const std::string& ext_raw) {
    if (is_dir) return QStringLiteral("dir");
    std::string ext = ext_raw;
    for (char& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    if (ext == ".jar" || ext == ".zip" || ext == ".gz" || ext == ".mrpack" || ext == ".rar" || ext == ".7z" || ext == ".tar") {
        return QStringLiteral("archive");
    }
    if (ext == ".png" || ext == ".jpg" || ext == ".jpeg" || ext == ".webp" || ext == ".gif" || ext == ".bmp" || ext == ".ico") {
        return QStringLiteral("image");
    }
    if (is_editable || ext == ".log" || ext == ".md" || ext == ".xml" || ext == ".csv") {
        return QStringLiteral("text");
    }
    return QStringLiteral("file");
}

bool IsSubpathOrEqual(const std::filesystem::path& candidate, const std::filesystem::path& ancestor) {
    std::error_code ec;
    auto c = std::filesystem::weakly_canonical(candidate, ec).wstring();
    auto a = std::filesystem::weakly_canonical(ancestor, ec).wstring();
    if (c.size() < a.size()) return false;
    for (size_t i = 0; i < a.size(); ++i) {
        if (towlower(c[i]) != towlower(a[i])) return false;
    }
    return c.size() == a.size() || c[a.size()] == L'\\' || c[a.size()] == L'/';
}

QString FormatFileModifiedTime(const std::filesystem::file_time_type& ftime) {
    try {
        auto sctp = std::chrono::time_point_cast<std::chrono::system_clock::duration>(
            ftime - std::filesystem::file_time_type::clock::now() + std::chrono::system_clock::now());
        std::time_t tt = std::chrono::system_clock::to_time_t(sctp);
        std::tm tm_buf{};
#ifdef _WIN32
        localtime_s(&tm_buf, &tt);
#else
        localtime_r(&tt, &tm_buf);
#endif
        std::ostringstream oss;
        oss << std::put_time(&tm_buf, "%Y-%m-%d %H:%M");
        return QString::fromStdString(oss.str());
    } catch (...) {
        return QString();
    }
}

} // namespace

QVariantList BlazeBackend::instanceFiles() const {
    QVariantList out;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return out;

    auto game_dir = instances_.InstanceGameDir(*inst);
    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(game_dir, current_files_subpath_, cur_dir)) {
        cur_dir = game_dir;
    }

    std::error_code ec;
    if (!std::filesystem::exists(cur_dir, ec) || !std::filesystem::is_directory(cur_dir, ec)) {
        return out;
    }

    struct Row {
        bool is_dir = false;
        std::string name;
        std::string rel;
        uint64_t bytes = 0;
        bool editable = false;
        QString file_kind;
        QString modified;
    };
    std::vector<Row> rows;

    const auto base = std::filesystem::weakly_canonical(game_dir, ec);
    for (const auto& entry : std::filesystem::directory_iterator(cur_dir, ec)) {
        std::string nm = entry.path().filename().string();
        if (nm.empty()) continue;
        Row r;
        r.is_dir = entry.is_directory(ec);
        r.name = nm;
        auto rel_p = std::filesystem::relative(entry.path(), base, ec);
        r.rel = ec ? nm : rel_p.generic_string();
        if (!r.is_dir && entry.is_regular_file(ec)) {
            r.bytes = entry.file_size(ec);
            r.editable = (r.bytes <= 262144) && IsEditableTextExtension(entry.path().extension().string());
        }
        r.file_kind = ClassifyFileKind(r.is_dir, r.editable, entry.path().extension().string());
        auto wt = entry.last_write_time(ec);
        if (!ec) r.modified = FormatFileModifiedTime(wt);
        rows.push_back(std::move(r));
    }

    std::sort(rows.begin(), rows.end(), [](const Row& a, const Row& b) {
        if (a.is_dir != b.is_dir) return a.is_dir > b.is_dir;
        return a.name < b.name;
    });

    const std::string snap_ignore = EffectiveSnapshotIgnorePatternsFor(*inst);

    for (const auto& r : rows) {
        QVariantMap m;
        m["name"] = QString::fromStdString(r.name);
        m["relPath"] = QString::fromStdString(r.rel);
        m["isDir"] = r.is_dir;
        m["isEditable"] = r.editable;
        m["fileKind"] = r.file_kind;
        const std::string probe = r.is_dir ? (r.rel + "/__probe__") : r.rel;
        m["snapshotIgnored"] = instances::SnapshotManager::IsPathIgnored(probe, snap_ignore);
        if (r.is_dir) {
            m["sizeLabel"] = QStringLiteral("FOLDER");
        } else if (r.bytes >= 1048576) {
            m["sizeLabel"] = QString::number(r.bytes / 1048576.0, 'f', 2) + " MB";
        } else if (r.bytes >= 1024) {
            m["sizeLabel"] = QString::number(r.bytes / 1024.0, 'f', 0) + " KB";
        } else {
            m["sizeLabel"] = QString::number(r.bytes) + " B";
        }
        m["modifiedLabel"] = r.modified;
        out.append(m);
    }
    return out;
}

void BlazeBackend::navigateFiles(const QString& relativeSubpath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    std::filesystem::path target;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), relativeSubpath, target)) return;
    std::error_code ec;
    if (!std::filesystem::is_directory(target, ec)) return;

    auto base = std::filesystem::weakly_canonical(instances_.InstanceGameDir(*inst), ec);
    auto rel = std::filesystem::relative(target, base, ec);
    QString next = (ec || rel == ".") ? QString() : QString::fromStdString(rel.generic_string());
    current_files_subpath_ = next;
    emit filesChanged();
}

void BlazeBackend::navigateFilesUp() {
    if (current_files_subpath_.isEmpty()) return;
    int slash = current_files_subpath_.lastIndexOf('/');
    current_files_subpath_ = (slash > 0) ? current_files_subpath_.left(slash) : QString();
    emit filesChanged();
}

void BlazeBackend::refreshInstanceFiles() {
    emit filesChanged();
}

void BlazeBackend::createInstanceFolder(const QString& folderName) {
    const auto* inst = instances_.SelectedInstance();
    QString clean = folderName.trimmed();
    if (!inst || clean.isEmpty() || clean.contains('/') || clean.contains('\\') || clean.contains("..")) return;

    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), current_files_subpath_, cur_dir)) return;
    std::error_code ec;
    std::filesystem::create_directories(cur_dir / paths::Utf8ToWide(clean.toStdString()), ec);
    emit filesChanged();
}

void BlazeBackend::renameInstancePath(const QString& oldName, const QString& newName) {
    const auto* inst = instances_.SelectedInstance();
    QString nclean = newName.trimmed();
    if (!inst || oldName.isEmpty() || nclean.isEmpty() || nclean.contains('/') || nclean.contains('\\') || nclean.contains("..")) return;

    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), current_files_subpath_, cur_dir)) return;
    std::error_code ec;
    std::filesystem::rename(cur_dir / paths::Utf8ToWide(oldName.toStdString()),
                            cur_dir / paths::Utf8ToWide(nclean.toStdString()), ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Rename failed: " + ec.message());
        emit stateChanged();
    }
    RebuildContentCache();
    emit filesChanged();
    emit contentChanged();
}

void BlazeBackend::deleteInstancePath(const QString& name) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || name.isEmpty() || name.contains('/') || name.contains('\\') || name.contains("..")) return;

    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), current_files_subpath_, cur_dir)) return;
    std::error_code ec;
    std::filesystem::remove_all(cur_dir / paths::Utf8ToWide(name.toStdString()), ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Delete failed: " + ec.message());
        emit stateChanged();
    }
    LoadTrackedContentFast();
    emit filesChanged();
    emit contentChanged();
    emit modsChanged();
}

bool BlazeBackend::moveInstancePath(const QString& srcRelPath, const QString& destDirRelPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || srcRelPath.trimmed().isEmpty()) return false;

    const auto game_dir = instances_.InstanceGameDir(*inst);
    std::filesystem::path src_path, dest_dir;
    if (!ResolveSafeInstancePath(game_dir, srcRelPath, src_path) ||
        !ResolveSafeInstancePath(game_dir, destDirRelPath, dest_dir)) {
        error_banner_ = QStringLiteral("Invalid source or destination path.");
        emit stateChanged();
        return false;
    }

    std::error_code ec;
    if (!std::filesystem::exists(src_path, ec) || !std::filesystem::is_directory(dest_dir, ec)) {
        error_banner_ = QStringLiteral("Source item or destination folder no longer exists.");
        emit stateChanged();
        return false;
    }
    if (std::filesystem::is_directory(src_path, ec) && IsSubpathOrEqual(dest_dir, src_path)) {
        error_banner_ = QStringLiteral("Cannot move a folder into itself.");
        emit stateChanged();
        return false;
    }

    auto dst_path = dest_dir / src_path.filename();
    if (std::filesystem::exists(dst_path, ec)) {
        if (std::filesystem::equivalent(src_path, dst_path, ec)) {
            notice_banner_ = QStringLiteral("Item is already in this folder.");
            emit stateChanged();
            return true;
        }
        error_banner_ = QString::fromStdString("An item named '" + src_path.filename().string() + "' already exists here.");
        emit stateChanged();
        return false;
    }

    std::filesystem::rename(src_path, dst_path, ec);
    if (ec) {
        ec.clear();
        if (std::filesystem::is_directory(src_path, ec)) {
            std::filesystem::copy(src_path, dst_path, std::filesystem::copy_options::recursive, ec);
        } else {
            std::filesystem::copy_file(src_path, dst_path, ec);
        }
        if (!ec) std::filesystem::remove_all(src_path, ec);
    }
    if (ec) {
        error_banner_ = QString::fromStdString("Move failed: " + ec.message());
        emit stateChanged();
        return false;
    }

    notice_banner_ = QString::fromStdString("Moved '" + src_path.filename().string() + "'.");
    RebuildContentCache();
    emit filesChanged();
    emit contentChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::copyInstancePath(const QString& srcRelPath, const QString& destDirRelPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || srcRelPath.trimmed().isEmpty()) return false;

    const auto game_dir = instances_.InstanceGameDir(*inst);
    std::filesystem::path src_path, dest_dir;
    if (!ResolveSafeInstancePath(game_dir, srcRelPath, src_path) ||
        !ResolveSafeInstancePath(game_dir, destDirRelPath, dest_dir)) {
        error_banner_ = QStringLiteral("Invalid source or destination path.");
        emit stateChanged();
        return false;
    }

    std::error_code ec;
    if (!std::filesystem::exists(src_path, ec) || !std::filesystem::is_directory(dest_dir, ec)) {
        error_banner_ = QStringLiteral("Source item or destination folder no longer exists.");
        emit stateChanged();
        return false;
    }
    const bool is_dir = std::filesystem::is_directory(src_path, ec);
    if (is_dir && IsSubpathOrEqual(dest_dir, src_path)) {
        error_banner_ = QStringLiteral("Cannot copy a folder into itself.");
        emit stateChanged();
        return false;
    }

    auto dst_path = dest_dir / src_path.filename();
    if (std::filesystem::exists(dst_path, ec)) {
        const std::string stem = is_dir ? src_path.filename().string() : src_path.stem().string();
        const std::string ext = is_dir ? std::string() : src_path.extension().string();
        for (int idx = 1; idx < 1000; ++idx) {
            std::string candidate_name = (idx == 1)
                ? (stem + " - Copy" + ext)
                : (stem + " - Copy (" + std::to_string(idx) + ")" + ext);
            auto cand = dest_dir / paths::Utf8ToWide(candidate_name);
            if (!std::filesystem::exists(cand, ec)) {
                dst_path = cand;
                break;
            }
        }
    }

    if (is_dir) {
        std::filesystem::copy(src_path, dst_path, std::filesystem::copy_options::recursive, ec);
    } else {
        std::filesystem::copy_file(src_path, dst_path, ec);
    }
    if (ec) {
        error_banner_ = QString::fromStdString("Copy failed: " + ec.message());
        emit stateChanged();
        return false;
    }

    notice_banner_ = QString::fromStdString("Copied as '" + dst_path.filename().string() + "'.");
    RebuildContentCache();
    emit filesChanged();
    emit contentChanged();
    emit stateChanged();
    return true;
}

void BlazeBackend::importFileToCurrentDir(const QString& fileUrlOrPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileUrlOrPath.trimmed().isEmpty()) return;

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));
    std::error_code ec;
    if (!std::filesystem::exists(src, ec) || !std::filesystem::is_regular_file(src, ec)) return;

    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), current_files_subpath_, cur_dir)) return;
    auto dst = cur_dir / src.filename();
    if (!std::filesystem::exists(dst, ec) || !std::filesystem::equivalent(src, dst, ec)) {
        std::filesystem::remove(dst, ec);
        ec.clear();
        std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
    }
    RebuildContentCache();
    emit filesChanged();
    emit contentChanged();
}

void BlazeBackend::revealInstancePath(const QString& name) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    std::filesystem::path cur_dir;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), current_files_subpath_, cur_dir)) return;
    if (name.isEmpty()) {
        proc::OpenFolderInExplorer(cur_dir);
        return;
    }
    auto target = cur_dir / paths::Utf8ToWide(name.toStdString());
    std::error_code ec;
    if (!std::filesystem::exists(target, ec)) {
        proc::OpenFolderInExplorer(cur_dir);
        return;
    }
#ifdef _WIN32
    std::wstring arg = L"/select,\"" + target.wstring() + L"\"";
    ShellExecuteW(nullptr, L"open", L"explorer.exe", arg.c_str(), nullptr, SW_SHOWNORMAL);
#else
    proc::OpenFolderInExplorer(std::filesystem::is_directory(target, ec) ? target : cur_dir);
#endif
}

QVariantMap BlazeBackend::readInstanceTextFile(const QString& relativePath) {
    QVariantMap res;
    res["ok"] = false;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return res;

    std::filesystem::path target;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), relativePath, target)) {
        res["error"] = QStringLiteral("Invalid relative path.");
        return res;
    }
    std::ifstream ifs(target, std::ios::binary);
    if (!ifs) {
        res["error"] = QStringLiteral("Could not open file for reading.");
        return res;
    }
    std::string content((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    res["ok"] = true;
    res["content"] = QString::fromUtf8(content.data(), static_cast<qsizetype>(content.size()));
    return res;
}

bool BlazeBackend::saveInstanceTextFile(const QString& relativePath, const QString& content) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return false;
    std::filesystem::path target;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), relativePath, target)) return false;

    std::ofstream ofs(target, std::ios::binary | std::ios::trunc);
    if (!ofs) return false;
    QByteArray utf8 = content.toUtf8();
    ofs.write(utf8.constData(), utf8.size());
    notice_banner_ = QString("Saved %1").arg(relativePath);
    emit stateChanged();
    emit filesChanged();
    return ofs.good();
}

// =============================================================================
// Version Pinning & Inline Mod Rollback / Version Switcher
// =============================================================================
void BlazeBackend::togglePinContentItem(const QString& category, const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileName.trimmed().isEmpty()) return;

    const std::string cat_s = ToLowerAscii(category.trimmed().toStdString());
    std::string base_name = fileName.trimmed().toStdString();
    if (base_name.size() > 9 && ToLowerAscii(base_name.substr(base_name.size() - 9)) == ".disabled") {
        base_name.resize(base_name.size() - 9);
    }
    const std::string base_low = ToLowerAscii(base_name);

    bool found = false;
    bool now_pinned = false;
    std::string label = base_name;
    for (auto& tm : tracked_content_) {
        if (ToLowerAscii(tm.category) == cat_s && ToLowerAscii(tm.file_name) == base_low) {
            tm.pinned = !tm.pinned;
            now_pinned = tm.pinned;
            if (!tm.title.empty()) label = tm.title;
            found = true;
            break;
        }
    }
    if (!found) {
        mods::InstalledContentMeta m;
        m.category = cat_s;
        m.file_name = base_name;
        m.pinned = true;
        now_pinned = true;
        tracked_content_.push_back(std::move(m));
    }

    mods::ModPlatform::SaveContentManifest(instances_.InstanceGameDir(*inst), tracked_content_);
    RebuildContentCache();
    notice_banner_ = now_pinned
                         ? QString("Pinned '%1' to top (skipped by Update All).").arg(QString::fromStdString(label))
                         : QString("Unpinned '%1'.").arg(QString::fromStdString(label));
    error_banner_.clear();
    emit contentChanged();
    emit modsChanged();
    emit stateChanged();
}

namespace {

std::string StripDisabledExtLow(std::string fn) {
    fn = ToLowerAscii(fn);
    if (fn.size() > 9 && fn.substr(fn.size() - 9) == ".disabled") {
        fn.resize(fn.size() - 9);
    }
    return fn;
}

std::string StripDisabledExtPreserveCase(std::string fn) {
    if (fn.size() > 9 && ToLowerAscii(fn.substr(fn.size() - 9)) == ".disabled") {
        fn.resize(fn.size() - 9);
    }
    return fn;
}

std::string NormalizeCompactId(const std::string& s) {
    std::string out;
    out.reserve(s.size());
    for (char c : s) {
        if (std::isalnum(static_cast<unsigned char>(c))) {
            out.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
        }
    }
    return out;
}

bool IsGenericConfigToken(const std::string& tok) {
    static const std::unordered_set<std::string> kGeneric = {
        "mod", "mods", "api", "lib", "core", "common", "client", "server",
        "fabric", "forge", "neoforge", "quilt", "mc", "minecraft", "java",
        "util", "utils", "data", "config", "configs", "pack", "plus", "extra"
    };
    return tok.size() < 3 || kGeneric.count(tok) > 0;
}

// Collects candidate config-matching keys for a mod from its metadata + indexed JAR mod IDs
std::vector<std::string> CollectModConfigKeys(const debug::IndexedMod* indexed,
                                              const mods::InstalledContentMeta* meta,
                                              const std::string& file_name) {
    std::vector<std::string> keys;
    std::unordered_set<std::string> seen;
    auto add_key = [&](std::string raw) {
        raw = ToLowerAscii(raw);
        while (!raw.empty() && (raw.front() == '-' || raw.front() == '_' || raw.front() == '.')) raw.erase(raw.begin());
        while (!raw.empty() && (raw.back() == '-' || raw.back() == '_' || raw.back() == '.')) raw.pop_back();
        if (IsGenericConfigToken(raw)) return;
        if (seen.insert(raw).second) keys.push_back(raw);
        // Also strip trailing loader suffixes (-fabric, -forge, -neoforge, -quilt)
        static const char* kSuffixes[] = {"-fabric", "_fabric", "-forge", "_forge", "-neoforge", "_neoforge", "-quilt", "_quilt"};
        for (const char* suf : kSuffixes) {
            std::string s(suf);
            if (raw.size() > s.size() + 2 && raw.substr(raw.size() - s.size()) == s) {
                std::string trimmed = raw.substr(0, raw.size() - s.size());
                if (!IsGenericConfigToken(trimmed) && seen.insert(trimmed).second) {
                    keys.push_back(trimmed);
                }
            }
        }
    };

    if (indexed) {
        add_key(indexed->mod_id);
        for (const auto& aid : indexed->all_mod_ids) add_key(aid);
    }
    if (meta) {
        add_key(meta->slug);
    }
    // Fallback: leading alphabetical stem before version digits in filename (e.g. "sodium-fabric-0.9.3..." -> "sodium")
    std::string stem = StripDisabledExtLow(file_name);
    if (stem.size() > 4 && stem.substr(stem.size() - 4) == ".jar") stem.resize(stem.size() - 4);
    size_t cut = stem.size();
    for (size_t i = 0; i < stem.size(); ++i) {
        if ((stem[i] == '-' || stem[i] == '_') && i + 1 < stem.size() &&
            std::isdigit(static_cast<unsigned char>(stem[i + 1]))) {
            cut = i;
            break;
        }
    }
    if (cut >= 3) add_key(stem.substr(0, cut));
    return keys;
}

bool EntryMatchesModConfigKeys(const std::string& entry_name, const std::vector<std::string>& keys) {
    std::string low = ToLowerAscii(entry_name);
    // Strip file extension for stem comparison
    std::string stem = low;
    auto dot = stem.find('.');
    if (dot != std::string::npos && dot > 0) stem = stem.substr(0, dot);
    std::string stem_compact = NormalizeCompactId(stem);

    for (const auto& k : keys) {
        if (low == k || stem == k) return true;
        if (low.size() > k.size() && low.rfind(k, 0) == 0) {
            char next = low[k.size()];
            if (next == '.' || next == '-' || next == '_') return true;
        }
        std::string kc = NormalizeCompactId(k);
        if (kc.size() >= 5 && (stem_compact == kc ||
                               (stem_compact.size() > kc.size() && stem_compact.rfind(kc, 0) == 0 &&
                                (low.find("client") != std::string::npos || low.find("common") != std::string::npos ||
                                 low.find("server") != std::string::npos || low.find("options") != std::string::npos ||
                                 low.find("config") != std::string::npos)))) {
            return true;
        }
    }
    return false;
}

std::vector<std::string> FindMatchingConfigRelPaths(const std::filesystem::path& game_dir,
                                                    const std::vector<std::string>& keys) {
    std::vector<std::string> rels;
    if (keys.empty()) return rels;
    std::error_code ec;
    static const char* kCfgRoots[] = {"config", "defaultconfigs"};
    for (const char* root_name : kCfgRoots) {
        auto root = game_dir / root_name;
        if (!std::filesystem::exists(root, ec) || !std::filesystem::is_directory(root, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(root, ec)) {
            std::string ename = entry.path().filename().string();
            if (ename.empty() || ename[0] == '.') continue;
            if (EntryMatchesModConfigKeys(ename, keys)) {
                std::string rel = std::string(root_name) + "/" + ename;
                if (entry.is_directory(ec)) rel += "/";
                rels.push_back(std::move(rel));
            }
        }
    }
    std::sort(rels.begin(), rels.end());
    rels.erase(std::unique(rels.begin(), rels.end()), rels.end());
    return rels;
}

struct ModMatchTarget {
    std::string existing_file_name;
    std::string existing_version;
    bool found = false;
};

ModMatchTarget FindMatchingModInTarget(const debug::IndexedMod* src_idx,
                                       const mods::InstalledContentMeta* src_meta,
                                       const std::string& src_file_name,
                                       const std::vector<debug::IndexedMod>& dst_indexed,
                                       const std::vector<mods::InstalledContentMeta>& dst_tracked) {
    ModMatchTarget res;
    const std::string src_base_low = StripDisabledExtLow(src_file_name);

    // 1. Match by tracked platform + project_id or slug
    if (src_meta && (!src_meta->project_id.empty() || !src_meta->slug.empty())) {
        for (const auto& dm : dst_tracked) {
            if (ToLowerAscii(dm.category) != "mods") continue;
            bool id_match = !src_meta->project_id.empty() && !dm.project_id.empty() &&
                            ToLowerAscii(dm.platform) == ToLowerAscii(src_meta->platform) &&
                            dm.project_id == src_meta->project_id;
            bool slug_match = !src_meta->slug.empty() && !dm.slug.empty() &&
                              ToLowerAscii(dm.slug) == ToLowerAscii(src_meta->slug);
            if (id_match || slug_match) {
                const std::string dbase = StripDisabledExtLow(dm.file_name);
                for (const auto& di : dst_indexed) {
                    if (StripDisabledExtLow(di.file_name) == dbase) {
                        res.found = true;
                        res.existing_file_name = di.file_name;
                        res.existing_version = !dm.version_number.empty() ? dm.version_number : di.version;
                        return res;
                    }
                }
            }
        }
    }

    // 2. Match by indexed mod_id (fabric.mod.json / quilt.mod.json / mods.toml)
    if (src_idx && !src_idx->mod_id.empty()) {
        const std::string src_id = ToLowerAscii(src_idx->mod_id);
        for (const auto& di : dst_indexed) {
            if (!di.mod_id.empty() && ToLowerAscii(di.mod_id) == src_id) {
                res.found = true;
                res.existing_file_name = di.file_name;
                res.existing_version = di.version;
                // Prefer tracked version_number if available
                const std::string dbase = StripDisabledExtLow(di.file_name);
                for (const auto& dm : dst_tracked) {
                    if (ToLowerAscii(dm.category) == "mods" && StripDisabledExtLow(dm.file_name) == dbase && !dm.version_number.empty()) {
                        res.existing_version = dm.version_number;
                        break;
                    }
                }
                return res;
            }
        }
    }

    // 3. Match by exact base filename (ignoring .disabled)
    for (const auto& di : dst_indexed) {
        if (StripDisabledExtLow(di.file_name) == src_base_low) {
            res.found = true;
            res.existing_file_name = di.file_name;
            res.existing_version = di.version;
            return res;
        }
    }
    return res;
}

} // namespace

QVariantMap BlazeBackend::previewTransferModsToInstance(const QString& targetInstanceId,
                                                        const QStringList& fileNames) {
    QVariantMap result;
    const auto* src_inst = instances_.SelectedInstance();
    const auto* dst_inst = instances_.FindById(targetInstanceId.trimmed().toStdString());
    if (!src_inst || !dst_inst || src_inst->id == dst_inst->id || fileNames.isEmpty()) {
        result["valid"] = false;
        return result;
    }

    const auto src_game_dir = instances_.InstanceGameDir(*src_inst);
    const auto dst_game_dir = instances_.InstanceGameDir(*dst_inst);
    const auto src_indexed = debug::CrashAnalyzer::IndexInstanceMods(src_game_dir);
    const auto dst_indexed = debug::CrashAnalyzer::IndexInstanceMods(dst_game_dir);
    const auto dst_tracked = mods::ModPlatform::LoadContentManifest(dst_game_dir);

    std::unordered_map<std::string, const debug::IndexedMod*> src_idx_map;
    for (const auto& m : src_indexed) src_idx_map[StripDisabledExtLow(m.file_name)] = &m;

    std::unordered_map<std::string, const mods::InstalledContentMeta*> src_meta_map;
    for (const auto& tm : tracked_content_) {
        if (ToLowerAscii(tm.category) == "mods") src_meta_map[StripDisabledExtLow(tm.file_name)] = &tm;
    }

    QVariantList items_list;
    std::set<std::string> all_configs;
    int replace_count = 0;
    int new_count = 0;

    for (const QString& qfn : fileNames) {
        const std::string fn = qfn.trimmed().toStdString();
        if (fn.empty()) continue;
        const std::string base_low = StripDisabledExtLow(fn);
        const debug::IndexedMod* s_idx = src_idx_map.count(base_low) ? src_idx_map[base_low] : nullptr;
        const mods::InstalledContentMeta* s_meta = src_meta_map.count(base_low) ? src_meta_map[base_low] : nullptr;

        auto match = FindMatchingModInTarget(s_idx, s_meta, fn, dst_indexed, dst_tracked);
        auto keys = CollectModConfigKeys(s_idx, s_meta, fn);
        auto cfgs = FindMatchingConfigRelPaths(src_game_dir, keys);
        QStringList cfg_qlist;
        for (const auto& c : cfgs) {
            all_configs.insert(c);
            cfg_qlist << QString::fromStdString(c);
        }

        QVariantMap row;
        row["fileName"] = QString::fromStdString(s_idx ? s_idx->file_name : fn);
        row["displayName"] = QString::fromStdString(
            (s_meta && !s_meta->title.empty()) ? s_meta->title
            : (s_idx && !s_idx->display_name.empty() ? s_idx->display_name : StripDisabledExtPreserveCase(fn)));
        row["sourceVersion"] = QString::fromStdString(
            (s_meta && !s_meta->version_number.empty()) ? s_meta->version_number
            : (s_idx ? s_idx->version : ""));
        row["action"] = match.found ? QStringLiteral("replace") : QStringLiteral("add");
        row["existingFileName"] = QString::fromStdString(match.existing_file_name);
        row["existingVersion"] = QString::fromStdString(match.existing_version);
        row["configFiles"] = cfg_qlist;
        items_list.append(row);

        if (match.found) ++replace_count;
        else ++new_count;
    }

    QStringList all_cfg_q;
    for (const auto& c : all_configs) all_cfg_q << QString::fromStdString(c);

    result["valid"] = true;
    result["totalMods"] = items_list.size();
    result["newCount"] = new_count;
    result["replaceCount"] = replace_count;
    result["configCount"] = static_cast<int>(all_configs.size());
    result["configPaths"] = all_cfg_q;
    result["items"] = items_list;
    result["targetName"] = QString::fromStdString(dst_inst->name);
    result["targetLoader"] = QString::fromStdString(dst_inst->loader);
    result["targetMcVersion"] = QString::fromStdString(dst_inst->mc_version);
    result["loaderMismatch"] = (ToLowerAscii(src_inst->loader) != ToLowerAscii(dst_inst->loader));
    result["mcMismatch"] = (src_inst->mc_version != dst_inst->mc_version);
    return result;
}

bool BlazeBackend::transferModsToInstance(const QString& targetInstanceId,
                                          const QStringList& fileNames,
                                          bool moveInsteadOfCopy,
                                          bool includeConfigs,
                                          bool replaceExisting) {
    const auto* src_inst = instances_.SelectedInstance();
    const auto* dst_inst = instances_.FindById(targetInstanceId.trimmed().toStdString());
    if (!src_inst || !dst_inst || src_inst->id == dst_inst->id || fileNames.isEmpty()) {
        error_banner_ = QStringLiteral("Select a valid target instance and at least one mod.");
        emit stateChanged();
        return false;
    }

    const auto src_game_dir = instances_.InstanceGameDir(*src_inst);
    const auto dst_game_dir = instances_.InstanceGameDir(*dst_inst);
    const auto src_mods_dir = src_game_dir / "mods";
    const auto dst_mods_dir = dst_game_dir / "mods";

    std::error_code ec;
    std::filesystem::create_directories(dst_mods_dir, ec);
    if (ec) {
        error_banner_ = QString("Could not create target mods folder: %1").arg(QString::fromStdString(ec.message()));
        emit stateChanged();
        return false;
    }

    const auto src_indexed = debug::CrashAnalyzer::IndexInstanceMods(src_game_dir);
    auto dst_indexed = debug::CrashAnalyzer::IndexInstanceMods(dst_game_dir);
    auto dst_tracked = mods::ModPlatform::LoadContentManifest(dst_game_dir);

    std::unordered_map<std::string, const debug::IndexedMod*> src_idx_map;
    for (const auto& m : src_indexed) src_idx_map[StripDisabledExtLow(m.file_name)] = &m;

    std::unordered_map<std::string, const mods::InstalledContentMeta*> src_meta_map;
    for (const auto& tm : tracked_content_) {
        if (ToLowerAscii(tm.category) == "mods") src_meta_map[StripDisabledExtLow(tm.file_name)] = &tm;
    }

    const bool src_mp_locked = !src_inst->modpack_project_id.empty() && !src_inst->modpack_unlocked;

    if (replaceExisting) {
        TryAutoSnapshot(*dst_inst, "Before mod transfer from '" + src_inst->name + "'", "auto_bulk");
    }
    if (moveInsteadOfCopy) {
        TryAutoSnapshot(*src_inst, "Before moving mod(s) to '" + dst_inst->name + "'", "auto_bulk");
    }

    int transferred = 0;
    int replaced = 0;
    int skipped = 0;
    int moved_removed = 0;
    std::set<std::string> copied_configs;
    std::unordered_set<std::string> remove_from_src_tracked;

    for (const QString& qfn : fileNames) {
        const std::string raw_fn = qfn.trimmed().toStdString();
        if (raw_fn.empty()) continue;
        const std::string base_low = StripDisabledExtLow(raw_fn);
        const debug::IndexedMod* s_idx = src_idx_map.count(base_low) ? src_idx_map[base_low] : nullptr;
        const mods::InstalledContentMeta* s_meta = src_meta_map.count(base_low) ? src_meta_map[base_low] : nullptr;

        // Resolve actual file on disk (check raw_fn, indexed file_name, and .disabled variants)
        std::filesystem::path src_path;
        std::string actual_fn;
        std::vector<std::string> candidates = {raw_fn};
        if (s_idx && s_idx->file_name != raw_fn) candidates.push_back(s_idx->file_name);
        candidates.push_back(StripDisabledExtPreserveCase(raw_fn));
        candidates.push_back(StripDisabledExtPreserveCase(raw_fn) + ".disabled");
        for (const auto& cand : candidates) {
            auto p = src_mods_dir / cand;
            if (std::filesystem::exists(p, ec) && std::filesystem::is_regular_file(p, ec)) {
                src_path = p;
                actual_fn = cand;
                break;
            }
        }
        if (src_path.empty()) {
            ++skipped;
            continue;
        }

        // Check if target already has a version of this mod
        auto match = FindMatchingModInTarget(s_idx, s_meta, actual_fn, dst_indexed, dst_tracked);
        if (match.found) {
            if (!replaceExisting) {
                ++skipped;
                continue;
            }
            // Remove existing JAR(s) for that mod in target
            std::filesystem::remove(dst_mods_dir / match.existing_file_name, ec);
            const std::string old_base_low = StripDisabledExtLow(match.existing_file_name);
            dst_tracked.erase(
                std::remove_if(dst_tracked.begin(), dst_tracked.end(), [&](const mods::InstalledContentMeta& dm) {
                    return ToLowerAscii(dm.category) == "mods" && StripDisabledExtLow(dm.file_name) == old_base_low;
                }),
                dst_tracked.end());
            ++replaced;
        }

        // Copy exact JAR file to target instance
        const auto dst_path = dst_mods_dir / actual_fn;
        ec.clear();
        std::filesystem::copy_file(src_path, dst_path, std::filesystem::copy_options::overwrite_existing, ec);
        if (ec) {
            ++skipped;
            continue;
        }

        // Preserve exact tracked metadata (exact version_id, version_number, project_id, slug, pinned, sha1)
        const std::string actual_base = StripDisabledExtPreserveCase(actual_fn);
        const std::string actual_base_low = ToLowerAscii(actual_base);
        dst_tracked.erase(
            std::remove_if(dst_tracked.begin(), dst_tracked.end(), [&](const mods::InstalledContentMeta& dm) {
                return ToLowerAscii(dm.category) == "mods" && StripDisabledExtLow(dm.file_name) == actual_base_low;
            }),
            dst_tracked.end());
        if (s_meta) {
            mods::InstalledContentMeta copy_meta = *s_meta;
            copy_meta.category = "mods";
            copy_meta.file_name = actual_base;
            copy_meta.has_update = false;
            copy_meta.latest_version_id.clear();
            copy_meta.latest_version_number.clear();
            dst_tracked.push_back(std::move(copy_meta));
        }

        // Copy matching config files & folders intact
        if (includeConfigs) {
            auto keys = CollectModConfigKeys(s_idx, s_meta, actual_fn);
            auto cfgs = FindMatchingConfigRelPaths(src_game_dir, keys);
            for (const auto& rel : cfgs) {
                std::string clean_rel = rel;
                bool is_dir = !clean_rel.empty() && clean_rel.back() == '/';
                if (is_dir) clean_rel.pop_back();
                auto c_src = src_game_dir / clean_rel;
                auto c_dst = dst_game_dir / clean_rel;
                ec.clear();
                std::filesystem::create_directories(c_dst.parent_path(), ec);
                ec.clear();
                if (is_dir) {
                    std::filesystem::copy(c_src, c_dst,
                                          std::filesystem::copy_options::recursive |
                                              std::filesystem::copy_options::overwrite_existing,
                                          ec);
                } else {
                    std::filesystem::copy_file(c_src, c_dst,
                                               std::filesystem::copy_options::overwrite_existing, ec);
                }
                if (!ec) copied_configs.insert(rel);
            }
        }

        ++transferred;

        // If moving, remove source JAR (unless source mod is locked by a managed modpack)
        if (moveInsteadOfCopy) {
            bool is_locked_mp_item = src_mp_locked &&
                                     mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, "mods", actual_base);
            if (!is_locked_mp_item) {
                ec.clear();
                std::filesystem::remove(src_path, ec);
                if (!ec) {
                    remove_from_src_tracked.insert(actual_base_low);
                    ++moved_removed;
                }
            }
        }
    }

    mods::ModPlatform::SaveContentManifest(dst_game_dir, dst_tracked);

    if (!remove_from_src_tracked.empty()) {
        tracked_content_.erase(
            std::remove_if(tracked_content_.begin(), tracked_content_.end(), [&](const mods::InstalledContentMeta& tm) {
                return ToLowerAscii(tm.category) == "mods" &&
                       remove_from_src_tracked.count(StripDisabledExtLow(tm.file_name)) > 0;
            }),
            tracked_content_.end());
        mods::ModPlatform::SaveContentManifest(src_game_dir, tracked_content_);
    }

    RebuildContentCache();
    emit contentChanged();
    emit modsChanged();

    if (transferred == 0) {
        error_banner_ = skipped > 0
                            ? QStringLiteral("No mods were transferred (existing versions skipped).")
                            : QStringLiteral("Failed to transfer selected mod(s).");
        emit stateChanged();
        return false;
    }

    QString verb = (moveInsteadOfCopy && moved_removed > 0) ? QStringLiteral("Moved") : QStringLiteral("Copied");
    QString msg = QString("%1 %2 mod%3 to '%4'")
                      .arg(verb)
                      .arg(transferred)
                      .arg(transferred == 1 ? "" : "s")
                      .arg(QString::fromStdString(dst_inst->name));
    if (replaced > 0) {
        msg += QString(" (%1 replaced)").arg(replaced);
    }
    if (!copied_configs.empty()) {
        msg += QString(" + %1 config%2 intact")
                   .arg(static_cast<int>(copied_configs.size()))
                   .arg(copied_configs.size() == 1 ? "" : "s");
    }
    if (skipped > 0) {
        msg += QString(" (%1 skipped)").arg(skipped);
    }
    msg += ".";
    notice_banner_ = msg;
    error_banner_.clear();
    emit stateChanged();
    return true;
}

void BlazeBackend::fetchItemVersions(const QString& platform,
                                     const QString& projectId,
                                     const QString& projectType,
                                     const QString& currentVersionId) {
    if (projectId.trimmed().isEmpty()) return;
    ++item_versions_gen_;

    PendingItemVersionsReq req{
        platform.trimmed().isEmpty() ? QStringLiteral("modrinth") : platform.trimmed().toLower(),
        projectId.trimmed(),
        projectType.trimmed().isEmpty() ? QStringLiteral("mod") : projectType.trimmed().toLower(),
        currentVersionId.trimmed()
    };

    item_versions_.clear();
    item_versions_error_.clear();
    item_versions_busy_ = true;
    emit itemVersionsChanged();

    if (item_versions_in_flight_) {
        has_pending_item_versions_ = true;
        pending_item_versions_ = std::move(req);
        return;
    }

    StartFetchItemVersions(req);
}

void BlazeBackend::StartFetchItemVersions(const PendingItemVersionsReq& req) {
    if (item_versions_thread_.joinable()) item_versions_thread_.join();
    item_versions_in_flight_ = true;
    item_versions_busy_ = true;
    emit itemVersionsChanged();

    const uint64_t gen = item_versions_gen_;
    const std::string plat = req.platform.toStdString();
    const std::string pid = req.project_id.toStdString();
    const std::string pt = req.project_type.toStdString();
    const QString cur_vid = req.current_version_id;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const auto* sel = instances_.SelectedInstance();
    const QString sel_mc = sel ? QString::fromStdString(sel->mc_version) : QString();
    const QString sel_ldr = sel ? QString::fromStdString(ToLowerAscii(sel->loader)) : QStringLiteral("vanilla");

    item_versions_thread_ = std::thread([this, gen, plat, pid, pt, cur_vid, cf_key, sel_mc, sel_ldr]() {
        std::vector<mods::ProjectVersionInfo> vers;
        std::string err;
        bool ok = mods::ModPlatform::FetchProjectVersions(plat, pid, cf_key, vers, err);

        QVariantList out;
        if (ok) {
            out.reserve(static_cast<qsizetype>(vers.size()));
            for (const auto& vi : vers) {
                QVariantMap vm;
                const QString vid = QString::fromStdString(vi.version_id);
                vm["versionId"] = vid;
                vm["name"] = QString::fromStdString(vi.name.empty() ? vi.version_number : vi.name);
                vm["versionNumber"] = QString::fromStdString(vi.version_number.empty() ? vi.name : vi.version_number);
                vm["versionType"] = QString::fromStdString(ToLowerAscii(vi.version_type));
                vm["datePublished"] = QString::fromStdString(vi.date_published);
                vm["fileName"] = QString::fromStdString(vi.file_name);
                vm["fileSizeLabel"] = FormatBytesCompact(vi.file_size);

                QStringList vgvs;
                for (const auto& g : vi.game_versions) vgvs.append(QString::fromStdString(g));
                vm["gameVersionsLabel"] = (vgvs.size() <= 3)
                                              ? vgvs.join(QStringLiteral(", "))
                                              : (vgvs.first() + QStringLiteral(" .. ") + vgvs.last() + QString(" (+%1)").arg(vgvs.size() - 2));

                QStringList vldrs;
                QStringList vldrs_raw;
                for (const auto& l : vi.loaders) {
                    vldrs.append(PrettyLoaderLabel(l));
                    vldrs_raw.append(QString::fromStdString(ToLowerAscii(l)));
                }
                vm["loadersLabel"] = vldrs.join(QStringLiteral(", "));

                const bool ver_match = sel_mc.isEmpty() || vgvs.isEmpty() || vgvs.contains(sel_mc);
                bool ldr_match = true;
                if (pt == "mod" && sel_ldr != QStringLiteral("vanilla") && !vldrs_raw.isEmpty()) {
                    ldr_match = vldrs_raw.contains(sel_ldr);
                }
                vm["isCurrent"] = (!cur_vid.isEmpty() && vid == cur_vid);
                vm["matchesInstance"] = (ver_match && ldr_match);
                out.append(std::move(vm));
            }
        }

        QMetaObject::invokeMethod(this, [this, gen, ok, out = std::move(out), err]() mutable {
            item_versions_in_flight_ = false;
            if (has_pending_item_versions_) {
                auto next = std::move(pending_item_versions_);
                has_pending_item_versions_ = false;
                StartFetchItemVersions(next);
                return;
            }
            if (gen != item_versions_gen_) return;

            item_versions_busy_ = false;
            if (ok) {
                item_versions_ = std::move(out);
                item_versions_error_.clear();
            } else {
                item_versions_.clear();
                item_versions_error_ = QString::fromStdString(err);
            }
            emit itemVersionsChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::switchContentItemVersion(const QString& category,
                                            const QString& platform,
                                            const QString& projectId,
                                            const QString& versionId,
                                            const QString& title,
                                            const QString& slug,
                                            const QString& oldFileName,
                                            const QString& iconUrl,
                                            bool pinAfterSwitch) {
    if (mods_busy_ || projectId.trimmed().isEmpty() || versionId.trimmed().isEmpty()) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    const std::string cat_s = ToLowerAscii(category.trimmed().toStdString());
    const std::string old_fn = oldFileName.trimmed().toStdString();
    if (!inst->modpack_project_id.empty() && !inst->modpack_unlocked &&
        mods::ModPlatform::IsModpackManagedFile(modpack_managed_files_, cat_s, old_fn)) {
        error_banner_ = QStringLiteral("This item is managed by the modpack. Enable 'Edit modpack as instance' in Settings -> Installation to switch its version.");
        emit stateChanged();
        return;
    }

    PendingInstallJob job;
    job.valid = true;
    job.instance_id = inst->id;
    job.instance_name = inst->name;
    job.mc_version = inst->mc_version;
    job.loader = inst->loader;
    job.game_dir = instances_.InstanceGameDir(*inst);
    job.platform = ToLowerAscii(platform.trimmed().isEmpty() ? "modrinth" : platform.trimmed().toStdString());
    job.project_id = projectId.trimmed().toStdString();
    job.project_type = mods::ModPlatform::ProjectTypeForCategory(cat_s);
    job.version_id = versionId.trimmed().toStdString();
    job.title = title.trimmed().isEmpty() ? job.project_id : title.trimmed().toStdString();
    job.slug = slug.trimmed().toStdString();
    job.old_file_name = old_fn;
    job.icon_url = iconUrl.trimmed().toStdString();
    job.override_pin = true;
    job.pin_after_install = pinAfterSwitch;

    ExecuteInstallJob(job, false);
}

// =============================================================================
// Per-World Data Packs Management
// =============================================================================
QVariantList BlazeBackend::getWorldsForInstance(const QString& instanceId) const {
    QVariantList out;
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst) return out;

    auto worlds = mojang::WorldScanner::ScanInstanceWorlds(*inst, instances_.InstanceGameDir(*inst));
    out.reserve(static_cast<qsizetype>(worlds.size()));
    for (const auto& w : worlds) {
        QVariantMap wm;
        wm["instanceId"] = QString::fromStdString(w.instance_id);
        wm["folderName"] = QString::fromStdString(w.folder_name);
        wm["displayName"] = QString::fromStdString(w.display_name);
        wm["gameMode"] = QString::fromStdString(w.game_mode);
        wm["mcVersion"] = QString::fromStdString(w.mc_version);
        wm["playTime"] = QString::fromStdString(w.play_time_label);
        wm["lastPlayed"] = QString::fromStdString(w.last_played_label);
        wm["hasIcon"] = w.has_icon;
        wm["iconUrl"] = QString::fromStdString(w.icon_file_url);
        out.append(std::move(wm));
    }
    return out;
}

QVariantList BlazeBackend::listWorldDatapacks(const QString& instanceId, const QString& worldFolder) const {
    QVariantList out;
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst || worldFolder.trimmed().isEmpty()) return out;

    const std::string wf = worldFolder.trimmed().toStdString();
    if (wf.find("..") != std::string::npos || wf.find('/') != std::string::npos || wf.find('\\') != std::string::npos) {
        return out;
    }

    auto dp_dir = instances_.InstanceGameDir(*inst) / "saves" / wf / "datapacks";
    std::error_code ec;
    if (!std::filesystem::exists(dp_dir, ec) || !std::filesystem::is_directory(dp_dir, ec)) {
        return out;
    }

    struct DpRow {
        std::string file_name;
        std::string display_name;
        bool enabled = true;
        bool is_dir = false;
        uint64_t bytes = 0;
    };
    std::vector<DpRow> rows;

    for (const auto& entry : std::filesystem::directory_iterator(dp_dir, ec)) {
        std::string fn = entry.path().filename().string();
        if (fn.empty() || fn.front() == '.') continue;
        const bool is_dir = entry.is_directory(ec);
        const std::string low = ToLowerAscii(fn);
        const bool is_disabled = (low.size() > 9 && low.compare(low.size() - 9, 9, ".disabled") == 0);
        const std::string base = is_disabled ? fn.substr(0, fn.size() - 9) : fn;
        const std::string base_low = ToLowerAscii(base);

        if (!is_dir) {
            if (base_low.size() < 4 || base_low.compare(base_low.size() - 4, 4, ".zip") != 0) {
                continue;
            }
        }
        DpRow r;
        r.file_name = fn;
        r.display_name = base;
        r.enabled = !is_disabled;
        r.is_dir = is_dir;
        if (!is_dir && entry.is_regular_file(ec)) {
            r.bytes = entry.file_size(ec);
        }
        rows.push_back(std::move(r));
    }

    std::sort(rows.begin(), rows.end(), [](const DpRow& a, const DpRow& b) {
        return ToLowerAscii(a.display_name) < ToLowerAscii(b.display_name);
    });

    for (const auto& r : rows) {
        QVariantMap m;
        m["fileName"] = QString::fromStdString(r.file_name);
        m["displayName"] = QString::fromStdString(r.display_name);
        m["enabled"] = r.enabled;
        m["isDir"] = r.is_dir;
        m["sizeLabel"] = r.is_dir ? QStringLiteral("FOLDER") : FormatBytesCompact(r.bytes);
        out.append(std::move(m));
    }
    return out;
}

void BlazeBackend::toggleWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileName) {
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst || worldFolder.trimmed().isEmpty() || fileName.trimmed().isEmpty()) return;

    const std::string wf = worldFolder.trimmed().toStdString();
    const std::string fn = fileName.trimmed().toStdString();
    if (wf.find("..") != std::string::npos || fn.find("..") != std::string::npos ||
        fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos) {
        return;
    }

    auto dp_dir = instances_.InstanceGameDir(*inst) / "saves" / wf / "datapacks";
    auto src = dp_dir / fn;
    std::error_code ec;
    if (!std::filesystem::exists(src, ec)) return;

    const std::string low = ToLowerAscii(fn);
    const bool is_disabled = (low.size() > 9 && low.compare(low.size() - 9, 9, ".disabled") == 0);
    std::string new_name = is_disabled ? fn.substr(0, fn.size() - 9) : (fn + ".disabled");
    std::filesystem::rename(src, dp_dir / new_name, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Could not toggle datapack: " + ec.message());
        emit stateChanged();
    } else {
        emit datapacksChanged();
    }
}

void BlazeBackend::deleteWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileName) {
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst || worldFolder.trimmed().isEmpty() || fileName.trimmed().isEmpty()) return;

    const std::string wf = worldFolder.trimmed().toStdString();
    const std::string fn = fileName.trimmed().toStdString();
    if (wf.find("..") != std::string::npos || fn.find("..") != std::string::npos ||
        fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos) {
        return;
    }

    auto target = instances_.InstanceGameDir(*inst) / "saves" / wf / "datapacks" / fn;
    std::error_code ec;
    std::filesystem::remove_all(target, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to remove datapack: " + ec.message());
        emit stateChanged();
    } else {
        AppendLog("[DATAPACKS] Removed '" + fn + "' from world '" + wf + "'.");
        emit datapacksChanged();
    }
}

void BlazeBackend::importWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileUrlOrPath) {
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst || worldFolder.trimmed().isEmpty() || fileUrlOrPath.trimmed().isEmpty()) return;

    const std::string wf = worldFolder.trimmed().toStdString();
    if (wf.find("..") != std::string::npos || wf.find('/') != std::string::npos || wf.find('\\') != std::string::npos) {
        return;
    }

    QUrl qurl(fileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : fileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));
    std::error_code ec;
    if (!std::filesystem::exists(src, ec)) return;

    auto dp_dir = instances_.InstanceGameDir(*inst) / "saves" / wf / "datapacks";
    std::filesystem::create_directories(dp_dir, ec);
    auto dst = dp_dir / src.filename();
    if (std::filesystem::is_directory(src, ec)) {
        std::filesystem::copy(src, dst, std::filesystem::copy_options::recursive | std::filesystem::copy_options::overwrite_existing, ec);
    } else {
        std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
    }
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to add datapack: " + ec.message());
    } else {
        notice_banner_ = QString::fromStdString("Added datapack '" + src.filename().string() + "' to world '" + wf + "'.");
        AppendLog("[DATAPACKS] Imported '" + src.filename().string() + "' into " + wf);
        emit datapacksChanged();
    }
    emit stateChanged();
}

void BlazeBackend::openWorldDatapacksFolder(const QString& instanceId, const QString& worldFolder) {
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst || worldFolder.trimmed().isEmpty()) return;
    auto dp_dir = instances_.InstanceGameDir(*inst) / "saves" / worldFolder.trimmed().toStdString() / "datapacks";
    proc::OpenFolderInExplorer(dp_dir);
}

void BlazeBackend::installDatapackToWorld(const QString& instanceId,
                                          const QString& worldFolder,
                                          const QString& platform,
                                          const QString& projectId,
                                          const QString& versionId,
                                          const QString& title) {
    if (mods_busy_ || projectId.trimmed().isEmpty()) return;
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    const auto* inst = instances_.FindById(target_id);
    if (!inst) {
        error_banner_ = QStringLiteral("Select an instance first.");
        emit stateChanged();
        return;
    }
    const std::string wf = worldFolder.trimmed().toStdString();
    if (wf.empty() || wf.find("..") != std::string::npos || wf.find('/') != std::string::npos || wf.find('\\') != std::string::npos) {
        error_banner_ = QStringLiteral("Select a singleplayer world first to install this data pack.");
        emit stateChanged();
        return;
    }

    if (mods_thread_.joinable()) mods_thread_.join();
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 15;
    busy_project_id_ = projectId;
    busy_version_id_ = versionId;
    mods_activity_title_ = QStringLiteral("Installing Data Pack");
    mods_status_ = QString("Installing '%1' into world '%2'...").arg(title.isEmpty() ? projectId : title, worldFolder);
    mods_error_.clear();
    emit modsChanged();

    const std::string plat = ToLowerAscii(platform.trimmed().isEmpty() ? "modrinth" : platform.trimmed().toStdString());
    const std::string pid = projectId.trimmed().toStdString();
    const std::string vid = versionId.trimmed().toStdString();
    const std::string disp_title = title.trimmed().isEmpty() ? pid : title.trimmed().toStdString();
    const std::string mc_ver = inst->mc_version;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const auto dp_dir = instances_.InstanceGameDir(*inst) / "saves" / wf / "datapacks";

    mods_thread_ = std::thread([this, plat, pid, vid, disp_title, mc_ver, cf_key, dp_dir, wf]() {
        std::string installed_fn;
        std::string err;
        bool ok = mods::ModPlatform::InstallDatapackToWorld(
            plat, pid, dp_dir, mc_ver, cf_key, installed_fn, err, vid);

        QMetaObject::invokeMethod(this, [this, ok, installed_fn, disp_title, wf, err]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            busy_project_id_.clear();
            busy_version_id_.clear();
            if (ok) {
                mods_status_.clear();
                notice_banner_ = QString("Installed data pack '%1' (%2) into world '%3'.")
                                     .arg(QString::fromStdString(disp_title),
                                          QString::fromStdString(installed_fn),
                                          QString::fromStdString(wf));
                error_banner_.clear();
                AppendLog("[DATAPACKS] " + notice_banner_.toStdString());
                emit datapacksChanged();
            } else {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[DATAPACKS ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

// =============================================================================
// Built-In Screenshots Gallery (<instance>/.minecraft/screenshots)
// =============================================================================
void BlazeBackend::refreshInstanceScreenshots() {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) {
        ++screenshots_gen_;
        cached_screenshots_list_.clear();
        emit screenshotsChanged();
        return;
    }

    if (screenshots_in_flight_) {
        pending_screenshots_rescan_ = true;
        return;
    }
    if (screenshots_thread_.joinable()) {
        screenshots_thread_.join();
    }

    const uint64_t gen = ++screenshots_gen_;
    const std::string target_id = inst->id;
    const auto dir = instances_.InstanceGameDir(*inst) / "screenshots";
    screenshots_in_flight_ = true;
    pending_screenshots_rescan_ = false;

    screenshots_thread_ = std::thread([this, gen, target_id, dir]() {
        QVariantList built;
        std::error_code ec;
        if (std::filesystem::exists(dir, ec) && std::filesystem::is_directory(dir, ec)) {
            struct ShotRow {
                std::string name;
                std::filesystem::path full_path;
                uint64_t bytes = 0;
                std::filesystem::file_time_type mtime{};
            };
            std::vector<ShotRow> rows;

            for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
                if (!entry.is_regular_file(ec)) continue;
                std::string ext = ToLowerAscii(entry.path().extension().string());
                if (ext != ".png" && ext != ".jpg" && ext != ".jpeg" && ext != ".webp") continue;
                ShotRow r;
                r.name = entry.path().filename().string();
                r.full_path = entry.path();
                r.bytes = entry.file_size(ec);
                r.mtime = entry.last_write_time(ec);
                rows.push_back(std::move(r));
            }

            std::sort(rows.begin(), rows.end(), [](const ShotRow& a, const ShotRow& b) {
                return a.mtime > b.mtime;
            });

            built.reserve(static_cast<qsizetype>(rows.size()));
            for (const auto& r : rows) {
                QString qpath = QString::fromStdString(r.full_path.string());
                QImageReader reader(qpath);
                const QSize dims = reader.size();
                QVariantMap m;
                m["fileName"] = QString::fromStdString(r.name);
                m["filePath"] = qpath;
                m["fileUrl"] = QUrl::fromLocalFile(qpath).toString();
                m["sizeLabel"] = FormatBytesCompact(r.bytes);
                m["dateLabel"] = FormatFileModifiedTime(r.mtime);
                m["width"] = dims.isValid() ? dims.width() : 0;
                m["height"] = dims.isValid() ? dims.height() : 0;
                m["resolutionLabel"] = (dims.isValid() && dims.width() > 0 && dims.height() > 0)
                                           ? QString("%1x%2").arg(dims.width()).arg(dims.height())
                                           : QString();
                built.append(std::move(m));
            }
        }

        QMetaObject::invokeMethod(this, [this, gen, target_id, built = std::move(built)]() mutable {
            screenshots_in_flight_ = false;
            if (gen == screenshots_gen_ && selectedId().toStdString() == target_id) {
                cached_screenshots_list_ = std::move(built);
                emit screenshotsChanged();
            }
            if (pending_screenshots_rescan_) {
                pending_screenshots_rescan_ = false;
                refreshInstanceScreenshots();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::copyScreenshotToClipboard(const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileName.trimmed().isEmpty()) return;
    const std::string fn = fileName.trimmed().toStdString();
    if (fn.find("..") != std::string::npos || fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos) return;

    auto full_path = instances_.InstanceGameDir(*inst) / "screenshots" / paths::Utf8ToWide(fn);
    QImage img = LoadImageAnyFormat(full_path);
    if (img.isNull()) {
        error_banner_ = QStringLiteral("Could not load screenshot image for clipboard.");
        emit stateChanged();
        return;
    }
    if (auto* cb = QGuiApplication::clipboard()) {
        cb->setImage(img);
        notice_banner_ = QString("Copied '%1' to clipboard.").arg(fileName);
        error_banner_.clear();
        emit stateChanged();
    }
}

void BlazeBackend::renameScreenshot(const QString& oldName, const QString& newName) {
    const auto* inst = instances_.SelectedInstance();
    QString clean_new = newName.trimmed();
    if (!inst || oldName.isEmpty() || clean_new.isEmpty() ||
        clean_new.contains('/') || clean_new.contains('\\') || clean_new.contains("..")) {
        return;
    }
    auto dir = instances_.InstanceGameDir(*inst) / "screenshots";
    auto src = dir / paths::Utf8ToWide(oldName.toStdString());
    if (!clean_new.contains('.')) {
        std::string orig_ext = src.extension().string();
        if (!orig_ext.empty()) clean_new += QString::fromStdString(orig_ext);
    }
    auto dst = dir / paths::Utf8ToWide(clean_new.toStdString());
    std::error_code ec;
    std::filesystem::rename(src, dst, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Rename failed: " + ec.message());
    } else {
        notice_banner_ = QString("Renamed screenshot to '%1'.").arg(clean_new);
        error_banner_.clear();
        refreshInstanceScreenshots();
    }
    emit stateChanged();
}

void BlazeBackend::deleteScreenshot(const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileName.trimmed().isEmpty()) return;
    const std::string fn = fileName.trimmed().toStdString();
    if (fn.find("..") != std::string::npos || fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos) return;

    auto target = instances_.InstanceGameDir(*inst) / "screenshots" / paths::Utf8ToWide(fn);
    std::error_code ec;
    std::filesystem::remove(target, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to delete screenshot: " + ec.message());
    } else {
        notice_banner_ = QString("Deleted screenshot '%1'.").arg(fileName);
        error_banner_.clear();
        refreshInstanceScreenshots();
    }
    emit stateChanged();
}

void BlazeBackend::revealScreenshot(const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    auto dir = instances_.InstanceGameDir(*inst) / "screenshots";
    if (fileName.trimmed().isEmpty()) {
        proc::OpenFolderInExplorer(dir);
        return;
    }
    auto target = dir / paths::Utf8ToWide(fileName.trimmed().toStdString());
    std::error_code ec;
    if (!std::filesystem::exists(target, ec)) {
        proc::OpenFolderInExplorer(dir);
        return;
    }
#ifdef _WIN32
    std::wstring arg = L"/select,\"" + target.wstring() + L"\"";
    ShellExecuteW(nullptr, L"open", L"explorer.exe", arg.c_str(), nullptr, SW_SHOWNORMAL);
#else
    proc::OpenFolderInExplorer(dir);
#endif
}

// =============================================================================
// Built-In 3D Schematics Browser (<instance>/.minecraft/schematics & WorldEdit)
// =============================================================================
void BlazeBackend::refreshInstanceSchematics() {
    cached_schematics_list_.clear();
    const auto* inst = instances_.SelectedInstance();
    if (!inst) {
        emit schematicsChanged();
        return;
    }

    const auto game_dir = instances_.InstanceGameDir(*inst);
    std::error_code ec;

    struct SchemRow {
        std::string file_name;
        std::string rel_path;
        std::filesystem::path full_path;
        std::string format;
        std::string source_label;
        uint64_t bytes = 0;
        std::filesystem::file_time_type mtime{};
    };
    std::vector<SchemRow> rows;
    std::unordered_set<std::string> seen;

    auto scan_root = [&](const std::filesystem::path& root_dir, const std::string& source_lbl) {
        if (!std::filesystem::exists(root_dir, ec) || !std::filesystem::is_directory(root_dir, ec)) return;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(
                 root_dir, std::filesystem::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            const std::string ext = ToLowerAscii(entry.path().extension().string());
            if (ext != ".litematic" && ext != ".schem" && ext != ".nbt" && ext != ".schematic") continue;
            const std::string key = ToLowerAscii(entry.path().string());
            if (!seen.insert(key).second) continue;

            SchemRow r;
            r.file_name = entry.path().filename().string();
            const auto rel = std::filesystem::relative(entry.path(), root_dir, ec);
            r.rel_path = ec ? r.file_name : rel.generic_string();
            r.full_path = entry.path();
            r.format = ext.substr(1);
            for (char& c : r.format) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
            r.source_label = source_lbl;
            r.bytes = entry.file_size(ec);
            r.mtime = entry.last_write_time(ec);
            rows.push_back(std::move(r));
        }
    };

    scan_root(game_dir / "schematics", "schematics");
    scan_root(game_dir / "config" / "worldedit" / "schematics", "worldedit");

    std::sort(rows.begin(), rows.end(), [](const SchemRow& a, const SchemRow& b) {
        if (a.mtime != b.mtime) return a.mtime > b.mtime;
        return a.file_name < b.file_name;
    });

    cached_schematics_list_.reserve(static_cast<qsizetype>(rows.size()));
    for (const auto& r : rows) {
        QVariantMap m;
        m["fileName"] = QString::fromStdString(r.file_name);
        m["displayName"] = QString::fromStdString(r.full_path.stem().string());
        m["relPath"] = QString::fromStdString(r.rel_path);
        m["fullPath"] = QString::fromStdString(r.full_path.string());
        m["format"] = QString::fromStdString(r.format);
        m["sourceLabel"] = QString::fromStdString(r.source_label);
        m["sizeLabel"] = FormatBytesCompact(r.bytes);
        m["dateLabel"] = FormatFileModifiedTime(r.mtime);
        cached_schematics_list_.append(std::move(m));
    }
    emit schematicsChanged();
}

void BlazeBackend::importSchematicFile(const QString& fileUrlOrPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileUrlOrPath.trimmed().isEmpty()) return;

    QString local = fileUrlOrPath.trimmed();
    if (local.startsWith(QStringLiteral("file://"), Qt::CaseInsensitive)) {
        local = QUrl(local).toLocalFile();
    }
    const std::filesystem::path src(paths::Utf8ToWide(local.toStdString()));
    std::error_code ec;
    if (!std::filesystem::exists(src, ec) || !std::filesystem::is_regular_file(src, ec)) {
        error_banner_ = QStringLiteral("Schematic file not found.");
        emit stateChanged();
        return;
    }
    const std::string ext = ToLowerAscii(src.extension().string());
    if (ext != ".litematic" && ext != ".schem" && ext != ".nbt" && ext != ".schematic") {
        error_banner_ = QStringLiteral("Unsupported schematic format. Use .litematic, .schem, .nbt, or .schematic.");
        emit stateChanged();
        return;
    }

    const auto dst_dir = instances_.InstanceGameDir(*inst) / "schematics";
    std::filesystem::create_directories(dst_dir, ec);
    const auto dst = dst_dir / src.filename();
    std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to import schematic: " + ec.message());
    } else {
        notice_banner_ = QString("Imported schematic '%1'.").arg(QString::fromStdString(src.filename().string()));
        error_banner_.clear();
        refreshInstanceSchematics();
    }
    emit stateChanged();
}

void BlazeBackend::deleteSchematicFile(const QString& fullPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fullPath.trimmed().isEmpty()) return;

    std::error_code ec;
    const auto game_dir = std::filesystem::weakly_canonical(instances_.InstanceGameDir(*inst), ec);
    const auto target = std::filesystem::weakly_canonical(paths::Utf8ToWide(fullPath.trimmed().toStdString()), ec);
    // Safety check: only allow deleting files inside this instance's game directory
    const std::string g_low = ToLowerAscii(game_dir.string());
    const std::string t_low = ToLowerAscii(target.string());
    if (g_low.empty() || t_low.rfind(g_low, 0) != 0) return;

    const std::string fname = target.filename().string();
    std::filesystem::remove(target, ec);
    if (ec) {
        error_banner_ = QString::fromStdString("Failed to delete schematic: " + ec.message());
    } else {
        notice_banner_ = QString("Deleted schematic '%1'.").arg(QString::fromStdString(fname));
        error_banner_.clear();
        refreshInstanceSchematics();
    }
    emit stateChanged();
}

void BlazeBackend::revealSchematicFile(const QString& fullPath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    const auto schem_dir = instances_.InstanceGameDir(*inst) / "schematics";
    std::error_code ec;
    if (fullPath.trimmed().isEmpty()) {
        std::filesystem::create_directories(schem_dir, ec);
        proc::OpenFolderInExplorer(schem_dir);
        return;
    }
    const std::filesystem::path target(paths::Utf8ToWide(fullPath.trimmed().toStdString()));
    if (!std::filesystem::exists(target, ec)) {
        std::filesystem::create_directories(schem_dir, ec);
        proc::OpenFolderInExplorer(schem_dir);
        return;
    }
#ifdef _WIN32
    std::wstring arg = L"/select,\"" + target.wstring() + L"\"";
    ShellExecuteW(nullptr, L"open", L"explorer.exe", arg.c_str(), nullptr, SW_SHOWNORMAL);
#else
    proc::OpenFolderInExplorer(target.parent_path());
#endif
}

// =============================================================================
// Per-Instance Logs Viewer (<instance>/.minecraft/logs & crash-reports)
// =============================================================================
void BlazeBackend::refreshInstanceLogs() {
    instance_log_files_.clear();
    instance_log_lines_.clear();

    const auto* inst = instances_.SelectedInstance();
    if (!inst) {
        selected_instance_log_file_.clear();
        emit instanceLogsChanged();
        return;
    }

    const bool running_this = IsInstanceRunning(inst->id);
    if (running_this) {
        instance_log_files_.append(QStringLiteral("Live Session Output"));
    }

    auto game_dir = instances_.InstanceGameDir(*inst);
    std::error_code ec;
    struct LogEntry {
        QString rel;
        std::filesystem::file_time_type mtime{};
        bool is_latest = false;
    };
    std::vector<LogEntry> found;

    for (const char* sub : {"logs", "crash-reports"}) {
        auto dir = game_dir / sub;
        if (!std::filesystem::exists(dir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            QString qfn = QString::fromStdString(fn);
            if (!qfn.endsWith(".log", Qt::CaseInsensitive) &&
                !qfn.endsWith(".log.gz", Qt::CaseInsensitive) &&
                !qfn.endsWith(".txt", Qt::CaseInsensitive)) {
                continue;
            }
            LogEntry le;
            le.rel = QString::fromLatin1(sub) + QStringLiteral("/") + qfn;
            le.mtime = entry.last_write_time(ec);
            le.is_latest = (qfn.compare(QStringLiteral("latest.log"), Qt::CaseInsensitive) == 0);
            found.push_back(std::move(le));
        }
    }

    // Also surface JVM native crash logs (hs_err_pid*.log) sitting in the instance root
    if (std::filesystem::exists(game_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(game_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            QString qfn = QString::fromStdString(entry.path().filename().string());
            if (qfn.startsWith(QStringLiteral("hs_err_pid"), Qt::CaseInsensitive) &&
                qfn.endsWith(QStringLiteral(".log"), Qt::CaseInsensitive)) {
                LogEntry le;
                le.rel = qfn;
                le.mtime = entry.last_write_time(ec);
                le.is_latest = false;
                found.push_back(std::move(le));
            }
        }
    }

    std::sort(found.begin(), found.end(), [](const LogEntry& a, const LogEntry& b) {
        if (a.is_latest != b.is_latest) return a.is_latest > b.is_latest;
        return a.mtime > b.mtime;
    });

    for (const auto& f : found) {
        instance_log_files_.append(f.rel);
    }

    if (instance_log_files_.isEmpty()) {
        selected_instance_log_file_.clear();
        emit instanceLogsChanged();
        return;
    }

    if (!instance_log_files_.contains(selected_instance_log_file_)) {
        selected_instance_log_file_ = instance_log_files_.first();
    }
    LoadSelectedInstanceLogContent();
    emit instanceLogsChanged();
}

void BlazeBackend::selectInstanceLogFile(const QString& relName) {
    if (!instance_log_files_.contains(relName)) return;
    selected_instance_log_file_ = relName;
    LoadSelectedInstanceLogContent();
    emit instanceLogsChanged();
}

void BlazeBackend::LoadSelectedInstanceLogContent() {
    instance_log_lines_.clear();
    if (selected_instance_log_file_.isEmpty()) return;

    if (selected_instance_log_file_ == QStringLiteral("Live Session Output")) {
        const std::string sel_id = selectedId().toStdString();
        auto it = live_instance_logs_.find(sel_id);
        instance_log_lines_ = (it != live_instance_logs_.end() && !it->second.isEmpty()) ? it->second : logs_;
        return;
    }

    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    std::filesystem::path target;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), selected_instance_log_file_, target)) return;

    std::ifstream ifs(target, std::ios::binary);
    if (!ifs) return;
    std::string raw((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    std::string text;
    if (selected_instance_log_file_.endsWith(QStringLiteral(".gz"), Qt::CaseInsensitive)) {
        if (!DecompressGzipBytes(raw, text)) {
            instance_log_lines_.append(QStringLiteral("[Could not decompress .log.gz archive]"));
            return;
        }
    } else {
        text = std::move(raw);
    }

    QString qtext = QString::fromUtf8(text.data(), static_cast<qsizetype>(text.size()));
    QStringList all_lines = qtext.split('\n');
    for (QString& l : all_lines) {
        if (l.endsWith('\r')) l.chop(1);
    }
    while (!all_lines.isEmpty() && all_lines.last().trimmed().isEmpty()) {
        all_lines.removeLast();
    }
    if (all_lines.size() > 1000) {
        all_lines = all_lines.mid(all_lines.size() - 1000);
    }
    instance_log_lines_ = std::move(all_lines);
}

void BlazeBackend::RunCrashAnalysisAsync(const std::string& instance_id,
                                         const QString& source_label,
                                         const std::string& log_text,
                                         int exit_code,
                                         bool open_modal_on_crash) {
    const auto* inst = instances_.FindById(instance_id);
    if (!inst) return;

    debug::CrashAnalysisContext ctx;
    ctx.game_dir = instances_.InstanceGameDir(*inst);
    ctx.instance_name = inst->name;
    ctx.loader = inst->loader;
    ctx.mc_version = inst->mc_version;
    ctx.ram_mb = inst->ram_mb;
    ctx.exit_code = exit_code;
    ctx.source_label = source_label.toStdString();

    const auto tracked_copy = (tracked_content_instance_id_ == inst->id)
                                  ? tracked_content_
                                  : mods::ModPlatform::LoadContentManifest(ctx.game_dir);

    if (crash_analysis_thread_.joinable()) crash_analysis_thread_.join();
    const uint64_t gen = ++crash_analysis_gen_;
    crash_analysis_busy_ = true;
    emit crashAnalysisChanged();

    crash_analysis_thread_ = std::thread([this, gen, instance_id, log_text, ctx, tracked_copy, open_modal_on_crash]() {
        auto diag = debug::CrashAnalyzer::Analyze(log_text, ctx);

        auto strip_disabled_low = [](std::string fn) {
            for (char& c : fn) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (fn.size() > 9 && fn.substr(fn.size() - 9) == ".disabled") {
                fn.resize(fn.size() - 9);
            }
            return fn;
        };

        QVariantMap map;
        map["hasCrash"] = diag.has_crash;
        map["analyzedSource"] = QString::fromStdString(diag.analyzed_source);
        map["category"] = QString::fromStdString(diag.category);
        map["categoryLabel"] = QString::fromStdString(diag.category_label);
        map["severity"] = QString::fromStdString(diag.severity);
        map["confidence"] = QString::fromStdString(diag.confidence);
        map["title"] = QString::fromStdString(diag.title);
        map["summary"] = QString::fromStdString(diag.summary);
        map["configFileRel"] = QString::fromStdString(diag.config_file_rel);
        map["recommendedRamMb"] = diag.recommended_ram_mb;
        map["simplifiedReport"] = QString::fromStdString(diag.simplified_report);

        QStringList recs;
        for (const auto& r : diag.recommendations) recs << QString::fromStdString(r);
        map["recommendations"] = recs;

        QStringList ev;
        for (const auto& e : diag.evidence_lines) ev << QString::fromStdString(e);
        map["evidenceLines"] = ev;

        QVariantList suspects;
        for (const auto& s : diag.suspects) {
            QVariantMap sm;
            sm["modId"] = QString::fromStdString(s.mod_id);
            sm["displayName"] = QString::fromStdString(s.display_name);
            sm["version"] = QString::fromStdString(s.version);
            sm["fileName"] = QString::fromStdString(s.file_name);
            sm["installed"] = s.installed;
            sm["enabled"] = s.enabled;
            sm["role"] = QString::fromStdString(s.role);
            sm["confidence"] = QString::fromStdString(s.confidence);
            sm["reason"] = QString::fromStdString(s.reason);
            sm["suggestedAction"] = QString::fromStdString(s.suggested_action);
            sm["targetVersionHint"] = QString::fromStdString(s.target_version_hint);
            sm["targetSearchHint"] = QString::fromStdString(s.target_search_hint);
            sm["exactSolution"] = QString::fromStdString(s.exact_solution);
            sm["canSwitchVersion"] = false;
            sm["hasUpdate"] = false;

            if (s.installed && !s.file_name.empty()) {
                const std::string base_low = strip_disabled_low(s.file_name);
                std::string mid_low = s.mod_id;
                for (char& c : mid_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
                const mods::InstalledContentMeta* matched = nullptr;
                for (const auto& tm : tracked_copy) {
                    if (tm.category == "mods" && !tm.project_id.empty() &&
                        strip_disabled_low(tm.file_name) == base_low) {
                        matched = &tm;
                        break;
                    }
                }
                if (!matched && !mid_low.empty()) {
                    for (const auto& tm : tracked_copy) {
                        if (tm.category == "mods" && !tm.project_id.empty()) {
                            std::string slug_low = tm.slug;
                            for (char& c : slug_low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
                            if (slug_low == mid_low) {
                                matched = &tm;
                                break;
                            }
                        }
                    }
                }
                if (matched) {
                    sm["platform"] = QString::fromStdString(matched->platform);
                    sm["projectId"] = QString::fromStdString(matched->project_id);
                    sm["projectTitle"] = QString::fromStdString(matched->title.empty() ? s.display_name : matched->title);
                    sm["slug"] = QString::fromStdString(matched->slug);
                    sm["iconUrl"] = QString::fromStdString(matched->icon_url);
                    sm["versionId"] = QString::fromStdString(matched->version_id);
                    sm["installedVersion"] = QString::fromStdString(matched->version_number.empty() ? s.version : matched->version_number);
                    sm["hasUpdate"] = matched->has_update;
                    sm["latestVersion"] = QString::fromStdString(matched->latest_version_number);
                    sm["canSwitchVersion"] = true;
                }
            }
            suspects.append(sm);
        }
        map["suspects"] = suspects;

        QMetaObject::invokeMethod(this, [this, gen, instance_id, map, open_modal_on_crash]() {
            if (gen != crash_analysis_gen_ || selectedId().toStdString() != instance_id) return;
            crash_analysis_busy_ = false;
            crash_diagnosis_ = map;
            emit crashAnalysisChanged();
            if (open_modal_on_crash && map.value("hasCrash").toBool()) {
                emit requestOpenCrashDiagnosisModal();
            }
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::analyzeSelectedInstanceLog() {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    if (selected_instance_log_file_.isEmpty()) {
        analyzeLatestInstanceCrash(-1);
        return;
    }

    std::string full_text;
    if (selected_instance_log_file_ == QStringLiteral("Live Session Output")) {
        const std::string sel_id = inst->id;
        auto it = live_instance_logs_.find(sel_id);
        const QStringList& src = (it != live_instance_logs_.end() && !it->second.isEmpty()) ? it->second : logs_;
        full_text = src.join(QStringLiteral("\n")).toStdString();
    } else {
        std::filesystem::path target;
        if (ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), selected_instance_log_file_, target)) {
            std::ifstream ifs(target, std::ios::binary);
            if (ifs) {
                std::string raw((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
                if (selected_instance_log_file_.endsWith(QStringLiteral(".gz"), Qt::CaseInsensitive)) {
                    DecompressGzipBytes(raw, full_text);
                } else {
                    full_text = std::move(raw);
                }
            }
        }
    }

    RunCrashAnalysisAsync(inst->id, selected_instance_log_file_, full_text, -1);
}

void BlazeBackend::analyzeLatestInstanceCrash(int exitCode) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    auto game_dir = instances_.InstanceGameDir(*inst);
    std::error_code ec;
    std::filesystem::path best_crash_file;
    std::filesystem::file_time_type best_mtime{};
    QString best_label;

    // Prefer newest crash-reports/*.txt or root hs_err_pid*.log
    auto check_file = [&](const std::filesystem::path& p, const QString& label) {
        auto mt = std::filesystem::last_write_time(p, ec);
        if (ec) return;
        if (best_crash_file.empty() || mt > best_mtime) {
            best_crash_file = p;
            best_mtime = mt;
            best_label = label;
        }
    };

    auto cr_dir = game_dir / "crash-reports";
    if (std::filesystem::exists(cr_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(cr_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            QString fn = QString::fromStdString(entry.path().filename().string());
            if (fn.endsWith(QStringLiteral(".txt"), Qt::CaseInsensitive) ||
                fn.endsWith(QStringLiteral(".log"), Qt::CaseInsensitive)) {
                check_file(entry.path(), QStringLiteral("crash-reports/") + fn);
            }
        }
    }
    if (std::filesystem::exists(game_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(game_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            QString fn = QString::fromStdString(entry.path().filename().string());
            if (fn.startsWith(QStringLiteral("hs_err_pid"), Qt::CaseInsensitive) &&
                fn.endsWith(QStringLiteral(".log"), Qt::CaseInsensitive)) {
                check_file(entry.path(), fn);
            }
        }
    }

    auto read_file_text = [](const std::filesystem::path& p) {
        std::ifstream ifs(p, std::ios::binary);
        if (!ifs) return std::string();
        return std::string((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    };

    std::string combined;
    QString label = best_label;

    // If a crash report exists and is recent (or when manually invoked), combine with latest.log / live output
    if (!best_crash_file.empty()) {
        combined = read_file_text(best_crash_file);
    }
    auto latest_log = game_dir / "logs" / "latest.log";
    if (std::filesystem::exists(latest_log, ec)) {
        std::string latest_txt = read_file_text(latest_log);
        if (combined.empty()) {
            combined = std::move(latest_txt);
            label = QStringLiteral("logs/latest.log");
        } else if (latest_txt.size() < 400000) {
            combined += "\n\n--- logs/latest.log ---\n" + latest_txt;
        }
    }
    auto live_it = live_instance_logs_.find(inst->id);
    if (live_it != live_instance_logs_.end() && !live_it->second.isEmpty()) {
        std::string live_txt = live_it->second.join(QStringLiteral("\n")).toStdString();
        if (combined.empty()) {
            combined = std::move(live_txt);
            label = QStringLiteral("Live Session Output");
        } else {
            combined += "\n\n--- Live Session Output ---\n" + live_txt;
        }
    }

    if (label.isEmpty()) label = QStringLiteral("Instance Logs");
    RunCrashAnalysisAsync(inst->id, label, combined, exitCode, exitCode != 0 && exitCode != -1);
}

void BlazeBackend::clearCrashDiagnosis() {
    ++crash_analysis_gen_;
    crash_analysis_busy_ = false;
    crash_diagnosis_.clear();
    emit crashAnalysisChanged();
}

void BlazeBackend::disableModByFileName(const QString& fileName) {
    if (fileName.trimmed().endsWith(QStringLiteral(".disabled"), Qt::CaseInsensitive)) return;
    toggleModByFileName(fileName);
}

void BlazeBackend::toggleModByFileName(const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileName.trimmed().isEmpty()) return;
    const QString clean = fileName.trimmed();
    const bool was_disabled = clean.endsWith(QStringLiteral(".disabled"), Qt::CaseInsensitive);
    const QString base_name = was_disabled ? clean.left(clean.size() - 9) : clean;

    std::string err;
    if (instances::InstanceContent::ToggleItem(
            instances_.InstanceGameDir(*inst), "mods", clean.toStdString(), err)) {
        RebuildContentCache();
        emit contentChanged();
        notice_banner_ = was_disabled
                             ? QString("Re-enabled mod '%1'.").arg(base_name)
                             : QString("Disabled mod '%1'.").arg(base_name);
        emit stateChanged();

        if (!crash_diagnosis_.isEmpty() && crash_diagnosis_.contains("suspects")) {
            QVariantList list = crash_diagnosis_.value("suspects").toList();
            for (int i = 0; i < list.size(); ++i) {
                QVariantMap sm = list[i].toMap();
                if (sm.value("fileName").toString().compare(clean, Qt::CaseInsensitive) == 0) {
                    sm["enabled"] = was_disabled;
                    sm["fileName"] = was_disabled ? base_name : (base_name + QStringLiteral(".disabled"));
                    list[i] = sm;
                }
            }
            crash_diagnosis_["suspects"] = list;
            emit crashAnalysisChanged();
        }
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::removeModByFileName(const QString& fileName) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || fileName.trimmed().isEmpty()) return;
    const QString clean = fileName.trimmed();

    std::string err;
    if (instances::InstanceContent::DeleteItem(
            instances_.InstanceGameDir(*inst), "mods", clean.toStdString(), err)) {
        RebuildContentCache();
        emit contentChanged();
        notice_banner_ = QString("Removed mod '%1'.").arg(clean);
        emit stateChanged();

        if (!crash_diagnosis_.isEmpty() && crash_diagnosis_.contains("suspects")) {
            QVariantList list = crash_diagnosis_.value("suspects").toList();
            for (int i = 0; i < list.size(); ++i) {
                QVariantMap sm = list[i].toMap();
                if (sm.value("fileName").toString().compare(clean, Qt::CaseInsensitive) == 0) {
                    sm["installed"] = false;
                    sm["enabled"] = false;
                    sm["canSwitchVersion"] = false;
                    list[i] = sm;
                }
            }
            crash_diagnosis_["suspects"] = list;
            emit crashAnalysisChanged();
        }
    } else {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
    }
}

void BlazeBackend::quickInstallDependencyMod(const QString& modQueryOrId) {
    if (mods_busy_) {
        notice_banner_ = QStringLiteral("Another mod download is already in progress.");
        emit stateChanged();
        return;
    }
    const auto* inst = instances_.SelectedInstance();
    if (!inst || modQueryOrId.trimmed().isEmpty()) return;

    const std::string inst_id = inst->id;
    const std::string mc_ver = inst->mc_version;
    const std::string loader = inst->loader;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const std::string query = modQueryOrId.trimmed().toStdString();

    notice_banner_ = QString("Searching Modrinth for '%1' (%2 %3)...")
                         .arg(modQueryOrId.trimmed(), QString::fromStdString(loader), QString::fromStdString(mc_ver));
    emit stateChanged();

    if (quick_dep_thread_.joinable()) quick_dep_thread_.join();
    quick_dep_thread_ = std::thread([this, inst_id, mc_ver, loader, cf_key, query]() {
        std::vector<mods::ModSearchHit> hits;
        std::string err;
        std::string chosen_platform = "modrinth";
        bool ok = mods::ModPlatform::SearchProjects(
            "modrinth", query, "mod", mc_ver, loader, cf_key, hits, err, "relevance", 1, 8);
        if ((!ok || hits.empty()) && !cf_key.empty()) {
            chosen_platform = "curseforge";
            ok = mods::ModPlatform::SearchProjects(
                "curseforge", query, "mod", mc_ver, loader, cf_key, hits, err, "relevance", 1, 8);
        }

        if (!ok || hits.empty()) {
            QMetaObject::invokeMethod(this, [this, query, loader, mc_ver]() {
                error_banner_ = QString("Could not auto-find a compatible '%1' mod for %2 %3. Try Browse Hub instead.")
                                    .arg(QString::fromStdString(query), QString::fromStdString(loader), QString::fromStdString(mc_ver));
                emit stateChanged();
            }, Qt::QueuedConnection);
            return;
        }

        auto norm = [](std::string s) {
            std::string out;
            for (char c : s) {
                if (std::isalnum(static_cast<unsigned char>(c))) {
                    out.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
                }
            }
            return out;
        };
        const std::string qnorm = norm(query);
        const mods::ModSearchHit* best = &hits.front();
        for (const auto& h : hits) {
            if (norm(h.slug) == qnorm || norm(h.title) == qnorm) {
                best = &h;
                break;
            }
        }

        mods::ModSearchHit pick = *best;
        QMetaObject::invokeMethod(this, [this, inst_id, chosen_platform, pick]() {
            installProjectToInstance(
                QString::fromStdString(inst_id),
                QString::fromStdString(chosen_platform),
                QString::fromStdString(pick.project_id),
                QStringLiteral("mod"),
                QString(),
                QString::fromStdString(pick.title),
                QString::fromStdString(pick.slug),
                QString(),
                QString::fromStdString(pick.icon_url));
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::increaseSelectedInstanceRam(int newRamMb) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    inst->ram_mb = std::clamp(newRamMb, 1024, 32768);
    if (inst->min_ram_mb > inst->ram_mb) inst->min_ram_mb = inst->ram_mb;
    instances_.Save();
    notice_banner_ = QString("Increased '%1' RAM allocation to %2 MB.")
                         .arg(QString::fromStdString(inst->name))
                         .arg(inst->ram_mb);
    emit stateChanged();
}

void BlazeBackend::revealInstanceRelativePath(const QString& relativePath) {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || relativePath.trimmed().isEmpty()) return;
    std::filesystem::path target;
    if (!ResolveSafeInstancePath(instances_.InstanceGameDir(*inst), relativePath.trimmed(), target)) return;
    std::error_code ec;
    if (std::filesystem::exists(target, ec)) {
        proc::OpenFolderInExplorer(target.parent_path());
    } else {
        proc::OpenFolderInExplorer(instances_.InstanceGameDir(*inst));
    }
}

// =============================================================================
// World Backups, Restore & Portable Import/Export
// =============================================================================
QVariantList BlazeBackend::listWorldBackups(const QString& instanceId, const QString& worldFolder) const {
    QVariantList out;
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty()) return out;

    auto list = mojang::WorldScanner::ListWorldBackups(instances_.InstanceGameDir(*inst), worldFolder.toStdString());
    for (const auto& b : list) {
        QVariantMap m;
        m["fileName"] = QString::fromStdString(b.file_name);
        m["filePath"] = QString::fromStdString(b.file_path.string());
        m["sizeLabel"] = QString::fromStdString(b.size_label);
        m["createdLabel"] = QString::fromStdString(b.created_label);
        out.append(m);
    }
    return out;
}

void BlazeBackend::createWorldBackup(const QString& instanceId, const QString& worldFolder) {
    if (worlds_busy_) return;
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty()) return;

    auto game_dir = instances_.InstanceGameDir(*inst);
    std::string wf = worldFolder.toStdString();
    auto world_dir = game_dir / "saves" / wf;

    if (worlds_thread_.joinable()) worlds_thread_.join();
    worlds_busy_ = true;
    worlds_status_ = QString("Backing up '%1'...").arg(worldFolder);
    emit worldsChanged();

    worlds_thread_ = std::thread([this, world_dir, game_dir, wf]() {
        std::filesystem::path backup_path;
        std::string err;
        bool ok = mojang::WorldScanner::CreateWorldBackup(world_dir, game_dir, wf, backup_path, err);
        QMetaObject::invokeMethod(this, [this, ok, backup_path, wf, err]() {
            worlds_busy_ = false;
            worlds_status_.clear();
            if (ok) {
                notice_banner_ = QString("Created backup: %1").arg(QString::fromStdString(backup_path.filename().string()));
                AppendLog("[WORLDS] Created backup for '" + wf + "': " + backup_path.string());
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[WORLDS ERROR] " + err);
            }
            emit worldsChanged();
            emit worldBackupsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::restoreWorldBackup(const QString& instanceId,
                                      const QString& worldFolder,
                                      const QString& backupFileName) {
    if (worlds_busy_) return;
    if (IsInstanceRunning(instanceId.toStdString())) {
        error_banner_ = QStringLiteral("Stop the running instance before restoring one of its worlds.");
        emit stateChanged();
        return;
    }
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty() || backupFileName.trimmed().isEmpty()) return;
    if (backupFileName.contains("..") || backupFileName.contains('/') || backupFileName.contains('\\')) return;

    auto game_dir = instances_.InstanceGameDir(*inst);
    std::string wf = worldFolder.toStdString();
    auto backup_zip = mojang::WorldScanner::WorldBackupsDir(game_dir, wf) / backupFileName.toStdString();

    if (worlds_thread_.joinable()) worlds_thread_.join();
    worlds_busy_ = true;
    worlds_status_ = QString("Restoring '%1'...").arg(backupFileName);
    emit worldsChanged();

    worlds_thread_ = std::thread([this, backup_zip, game_dir, wf, bname = backupFileName.toStdString()]() {
        std::string err;
        bool ok = mojang::WorldScanner::RestoreWorldBackup(backup_zip, game_dir, wf, err);
        QMetaObject::invokeMethod(this, [this, ok, wf, bname, err]() {
            worlds_busy_ = false;
            worlds_status_.clear();
            if (ok) {
                notice_banner_ = QString("Restored '%1' from %2 (a pre-restore safety backup was saved).")
                                     .arg(QString::fromStdString(wf), QString::fromStdString(bname));
                AppendLog("[WORLDS] Restored world '" + wf + "' from " + bname);
                refreshWorlds();
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[WORLDS ERROR] " + err);
            }
            emit worldsChanged();
            emit worldBackupsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::deleteWorldBackup(const QString& instanceId,
                                     const QString& worldFolder,
                                     const QString& backupFileName) {
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty() || backupFileName.trimmed().isEmpty()) return;
    if (backupFileName.contains("..") || backupFileName.contains('/') || backupFileName.contains('\\')) return;

    auto backup_zip = mojang::WorldScanner::WorldBackupsDir(instances_.InstanceGameDir(*inst), worldFolder.toStdString()) /
                      backupFileName.toStdString();
    std::string err;
    if (mojang::WorldScanner::DeleteWorldBackup(backup_zip, err)) {
        notice_banner_ = QString("Deleted backup %1.").arg(backupFileName);
        emit worldBackupsChanged();
    } else {
        error_banner_ = QString::fromStdString(err);
    }
    emit stateChanged();
}

void BlazeBackend::openWorldBackupsFolder(const QString& instanceId, const QString& worldFolder) {
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty()) return;
    auto bdir = mojang::WorldScanner::WorldBackupsDir(instances_.InstanceGameDir(*inst), worldFolder.toStdString());
    std::error_code ec;
    std::filesystem::create_directories(bdir, ec);
    proc::OpenFolderInExplorer(bdir);
}

void BlazeBackend::exportWorldToFile(const QString& instanceId,
                                     const QString& worldFolder,
                                     const QString& destFileUrlOrPath) {
    if (worlds_busy_ || destFileUrlOrPath.trimmed().isEmpty()) return;
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst || worldFolder.trimmed().isEmpty()) return;

    QUrl qurl(destFileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : destFileUrlOrPath;
    if (!local_str.endsWith(".zip", Qt::CaseInsensitive)) local_str += ".zip";
    std::filesystem::path dst(paths::Utf8ToWide(local_str.toStdString()));
    auto world_dir = instances_.InstanceGameDir(*inst) / "saves" / worldFolder.toStdString();

    if (worlds_thread_.joinable()) worlds_thread_.join();
    worlds_busy_ = true;
    worlds_status_ = QString("Exporting '%1'...").arg(worldFolder);
    emit worldsChanged();

    worlds_thread_ = std::thread([this, world_dir, dst, wf = worldFolder.toStdString()]() {
        std::string err;
        bool ok = mojang::WorldScanner::ExportWorldZip(world_dir, dst, err);
        QMetaObject::invokeMethod(this, [this, ok, dst, wf, err]() {
            worlds_busy_ = false;
            worlds_status_.clear();
            if (ok) {
                notice_banner_ = QString("Exported world '%1' to %2")
                                     .arg(QString::fromStdString(wf), QString::fromStdString(dst.filename().string()));
                AppendLog("[WORLDS] Exported '" + wf + "' -> " + dst.string());
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[WORLDS ERROR] " + err);
            }
            emit worldsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::importWorldFromFile(const QString& instanceId, const QString& sourceFileUrlOrPath) {
    if (worlds_busy_ || sourceFileUrlOrPath.trimmed().isEmpty()) return;
    const auto* inst = instances_.FindById(instanceId.toStdString());
    if (!inst) return;

    QUrl qurl(sourceFileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : sourceFileUrlOrPath;
    std::filesystem::path src(paths::Utf8ToWide(local_str.toStdString()));
    auto saves_dir = instances_.InstanceGameDir(*inst) / "saves";

    if (worlds_thread_.joinable()) worlds_thread_.join();
    worlds_busy_ = true;
    worlds_status_ = QString("Importing world from %1...").arg(QString::fromStdString(src.filename().string()));
    emit worldsChanged();

    worlds_thread_ = std::thread([this, src, saves_dir, inst_name = inst->name]() {
        std::string imported_name;
        std::string err;
        bool ok = mojang::WorldScanner::ImportWorldZip(src, saves_dir, imported_name, err);
        QMetaObject::invokeMethod(this, [this, ok, imported_name, inst_name, err]() {
            worlds_busy_ = false;
            worlds_status_.clear();
            if (ok) {
                notice_banner_ = QString("Imported world '%1' into %2.")
                                     .arg(QString::fromStdString(imported_name), QString::fromStdString(inst_name));
                AppendLog("[WORLDS] Imported world '" + imported_name + "' into " + inst_name);
                refreshWorlds();
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[WORLDS ERROR] " + err);
            }
            emit worldsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

// =============================================================================
// Export Instance as Standard Modrinth .mrpack
// =============================================================================
void BlazeBackend::exportInstanceAsMrpack(const QString& destFileUrlOrPath,
                                          const QString& packName,
                                          const QString& packVersion,
                                          const QString& summary,
                                          bool includeConfigs,
                                          bool includeSaves) {
    if (mods_busy_ || destFileUrlOrPath.trimmed().isEmpty()) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;

    QUrl qurl(destFileUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : destFileUrlOrPath;
    if (!local_str.endsWith(".mrpack", Qt::CaseInsensitive)) {
        local_str += ".mrpack";
    }
    std::filesystem::path dst(paths::Utf8ToWide(local_str.toStdString()));
    auto game_dir = instances_.InstanceGameDir(*inst);

    mods::MrpackExportOptions opts;
    opts.pack_name = packName.trimmed().isEmpty() ? inst->name : packName.trimmed().toStdString();
    opts.version_id = packVersion.trimmed().isEmpty() ? "1.0.0" : packVersion.trimmed().toStdString();
    opts.summary = summary.trimmed().toStdString();
    opts.mc_version = inst->mc_version;
    opts.loader = inst->loader;
    opts.loader_version = inst->loader_version;
    opts.include_configs = includeConfigs;
    opts.include_saves = includeSaves;

    if (mods_thread_.joinable()) mods_thread_.join();
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 4;
    mods_activity_title_ = QStringLiteral("Exporting .mrpack");
    mods_status_ = QString("Exporting '%1'...").arg(QString::fromStdString(opts.pack_name));
    mods_error_.clear();
    emit modsChanged();

    mods_thread_ = std::thread([this, game_dir, dst, opts]() {
        mods::MrpackExportResult res;
        std::string err;
        bool ok = mods::ModPlatform::ExportModrinthMrpack(
            game_dir,
            dst,
            opts,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    mods_status_ = qst;
                    mods_progress_ = std::clamp(pct, 0, 100);
                    emit modsChanged();
                }, Qt::QueuedConnection);
            },
            res,
            err);

        QMetaObject::invokeMethod(this, [this, ok, dst, res, err]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            if (ok) {
                mods_status_.clear();
                notice_banner_ = QString("Exported %1 (%2 Modrinth indexed, %3 override file(s)).")
                                     .arg(QString::fromStdString(dst.filename().string()))
                                     .arg(res.indexed_files)
                                     .arg(res.override_files);
                AppendLog("[EXPORT] Exported .mrpack -> " + dst.string() +
                          " (" + std::to_string(res.indexed_files) + " indexed, " +
                          std::to_string(res.override_files) + " overrides)");
            } else {
                mods_status_.clear();
                error_banner_ = QString::fromStdString(err);
                AppendLog("[EXPORT ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

// =============================================================================
// Import Existing Instances from External Launchers
// =============================================================================
QVariantList BlazeBackend::detectedLaunchers() const {
    QVariantList out;
    for (const auto& l : detected_launchers_) {
        QVariantMap m;
        m["id"] = QString::fromStdString(l.id);
        m["name"] = QString::fromStdString(l.display_name);
        m["rootDir"] = QString::fromStdString(l.root_dir.string());
        m["instanceCount"] = l.instance_count;
        out.append(m);
    }
    return out;
}

QVariantList BlazeBackend::externalInstances() const {
    QVariantList out;
    for (const auto& e : external_instances_) {
        QVariantMap m;
        m["id"] = QString::fromStdString(e.id);
        m["launcherId"] = QString::fromStdString(e.launcher_id);
        m["launcherName"] = QString::fromStdString(e.launcher_name);
        m["name"] = QString::fromStdString(e.name);
        m["mcVersion"] = QString::fromStdString(e.mc_version);
        m["loader"] = QString::fromStdString(e.loader);
        m["loaderVersion"] = QString::fromStdString(e.loader_version);
        m["sourceDir"] = QString::fromStdString(e.source_dir.string());
        m["gameDir"] = QString::fromStdString(e.game_dir.string());
        m["modCount"] = e.mod_count;
        m["worldCount"] = e.world_count;
        m["ramMb"] = e.ram_mb;
        m["iconUrl"] = e.icon_path.empty()
                           ? DefaultMcIconQmlUrl()
                           : QUrl::fromLocalFile(QString::fromStdString(e.icon_path.string())).toString();
        out.append(m);
    }
    return out;
}

void BlazeBackend::scanDetectedLaunchers() {
    if (external_import_busy_) return;
    if (external_import_thread_.joinable()) external_import_thread_.join();
    external_import_busy_ = true;
    external_import_status_ = QStringLiteral("Scanning PC for installed Minecraft launchers...");
    emit externalImportChanged();

    external_import_thread_ = std::thread([this]() {
        auto launchers = instances::LauncherImporter::DetectExternalLaunchers();
        std::vector<instances::ExternalInstanceInfo> first_list;
        if (!launchers.empty()) {
            first_list = instances::LauncherImporter::ScanLauncherDirectory(launchers.front().id, launchers.front().root_dir);
        }
        QMetaObject::invokeMethod(this, [this, launchers = std::move(launchers), first_list = std::move(first_list)]() mutable {
            detected_launchers_ = std::move(launchers);
            external_instances_ = std::move(first_list);
            external_import_busy_ = false;
            external_import_status_ = detected_launchers_.empty()
                                          ? QStringLiteral("No external launchers auto-detected. Use Browse Folder to select any launcher or instance folder.")
                                          : QString("Found %1 launcher(s).").arg(detected_launchers_.size());
            emit externalImportChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::scanExternalLauncherFolder(const QString& launcherId, const QString& folderUrlOrPath) {
    if (external_import_busy_ || folderUrlOrPath.trimmed().isEmpty()) return;
    QUrl qurl(folderUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : folderUrlOrPath;
    std::filesystem::path root(paths::Utf8ToWide(local_str.toStdString()));
    std::string lid = launcherId.trimmed().isEmpty() ? "custom" : launcherId.trimmed().toStdString();

    if (external_import_thread_.joinable()) external_import_thread_.join();
    external_import_busy_ = true;
    external_import_status_ = QStringLiteral("Scanning instances...");
    emit externalImportChanged();

    external_import_thread_ = std::thread([this, lid, root]() {
        auto list = instances::LauncherImporter::ScanLauncherDirectory(lid, root);
        QMetaObject::invokeMethod(this, [this, list = std::move(list)]() mutable {
            external_instances_ = std::move(list);
            external_import_busy_ = false;
            external_import_status_ = external_instances_.empty()
                                          ? QStringLiteral("No Minecraft instances found in the selected folder.")
                                          : QString("Found %1 importable instance(s).").arg(external_instances_.size());
            emit externalImportChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::importExternalInstanceById(const QString& extId, bool copySaves, bool copyScreenshots) {
    if (mods_busy_ || external_import_busy_) return;
    instances::ExternalInstanceInfo found;
    bool ok_find = false;
    for (const auto& e : external_instances_) {
        if (e.id == extId.toStdString()) {
            found = e;
            ok_find = true;
            break;
        }
    }
    if (!ok_find) return;

    if (mods_thread_.joinable()) mods_thread_.join();
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 5;
    mods_activity_title_ = QStringLiteral("Importing Instance");
    mods_status_ = QString("Importing '%1'...").arg(QString::fromStdString(found.name));
    cancel_download_.store(false);
    emit modsChanged();

    int def_ram = instances_.Config().default_ram_mb;
    auto& created = instances_.CreateInstance(
        found.name,
        found.mc_version.empty() ? (manifest_.latest_release.empty() ? "1.21.4" : manifest_.latest_release) : found.mc_version,
        found.ram_mb >= 1024 ? found.ram_mb : def_ram,
        found.loader.empty() ? "Vanilla" : found.loader,
        found.loader_version);
    if (!found.extra_jvm_args.empty()) {
        created.extra_jvm_args = found.extra_jvm_args;
    }
    std::filesystem::path target_game_dir = instances_.InstanceGameDir(created);
    std::string created_id = created.id;

    // Copy custom icon if available
    if (!found.icon_path.empty()) {
        std::error_code ec;
        auto icon_dst = target_game_dir.parent_path() / ("icon" + found.icon_path.extension().string());
        std::filesystem::copy_file(found.icon_path, icon_dst, std::filesystem::copy_options::overwrite_existing, ec);
        if (!ec) {
            created.icon_path = icon_dst.string();
        }
    }
    instances_.Save();
    emit stateChanged();

    mods_thread_ = std::thread([this, found, target_game_dir, created_id, copySaves, copyScreenshots]() {
        std::string err;
        bool ok = instances::LauncherImporter::ImportExternalInstance(
            found,
            target_game_dir,
            copySaves,
            copyScreenshots,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    mods_status_ = qst;
                    mods_progress_ = std::clamp(pct, 0, 100);
                    emit modsChanged();
                }, Qt::QueuedConnection);
            },
            cancel_download_,
            err);

        QMetaObject::invokeMethod(this, [this, ok, found, created_id, err]() {
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            mods_status_.clear();
            if (ok) {
                notice_banner_ = QString("Imported '%1' from %2.")
                                     .arg(QString::fromStdString(found.name), QString::fromStdString(found.launcher_name));
                AppendLog("[IMPORT] Imported instance '" + found.name + "' from " + found.launcher_name);
                instances_.SetSelectedInstanceId(created_id);
                LoadTrackedContentFast();
                SyncInstalledContentAsync();
                refreshWorlds();
                refreshInstanceFiles();
                refreshInstanceLogs();
                refreshInstanceScreenshots();
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[IMPORT ERROR] " + err);
            }
            emit modsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

// =============================================================================
// Custom Storage / Data Directory Relocation
// =============================================================================
QString BlazeBackend::dataDirPath() const {
    return QString::fromStdString(paths::WideToUtf8(paths::DataDir().wstring()));
}

QString BlazeBackend::defaultDataDirPath() const {
    return QString::fromStdString(paths::WideToUtf8(paths::DefaultDataDir().wstring()));
}

bool BlazeBackend::isCustomDataDir() const {
    return paths::IsCustomDataDir();
}

QString BlazeBackend::storageSpaceInfo() const {
    std::error_code ec;
    auto sp = std::filesystem::space(paths::DataDir(), ec);
    if (ec || sp.capacity == 0) return QStringLiteral("Disk space unavailable");
    double free_gb = static_cast<double>(sp.available) / (1024.0 * 1024.0 * 1024.0);
    double total_gb = static_cast<double>(sp.capacity) / (1024.0 * 1024.0 * 1024.0);
    return QString("%1 GB free of %2 GB").arg(free_gb, 0, 'f', 1).arg(total_gb, 0, 'f', 1);
}

void BlazeBackend::relocateDataDir(const QString& targetFolderUrlOrPath, bool copyExisting, bool removeOldAfterCopy) {
    if (storage_relocating_) return;
    if (!running_processes_.empty() || server_running_ || is_busy_ || mods_busy_) {
        error_banner_ = QStringLiteral("Stop all running Minecraft instances, servers, and active downloads before relocating the data directory.");
        emit stateChanged();
        return;
    }

    QUrl qurl(targetFolderUrlOrPath);
    QString local_str = qurl.isLocalFile() ? qurl.toLocalFile() : targetFolderUrlOrPath.trimmed();
    if (local_str.isEmpty()) return;

    std::filesystem::path target(paths::Utf8ToWide(local_str.toStdString()));

    if (storage_thread_.joinable()) storage_thread_.join();
    storage_relocating_ = true;
    storage_relocate_progress_ = 2;
    storage_relocate_status_ = QStringLiteral("Preparing storage relocation...");
    error_banner_.clear();
    settings_notice_.clear();
    emit storageChanged();
    emit settingsChanged();
    emit stateChanged();

    storage_thread_ = std::thread([this, target, copyExisting, removeOldAfterCopy]() {
        std::string err;
        bool ok = paths::RelocateDataDir(
            target,
            copyExisting,
            removeOldAfterCopy,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    storage_relocate_status_ = qst;
                    storage_relocate_progress_ = std::clamp(pct, 0, 100);
                    emit storageChanged();
                }, Qt::QueuedConnection);
            },
            err);

        QMetaObject::invokeMethod(this, [this, ok, err]() {
            storage_relocating_ = false;
            storage_relocate_progress_ = 0;
            storage_relocate_status_.clear();
            if (ok) {
                accounts_.Load();
                instances_.Load();
                settings_profiles_.Load();
                servers_.Load();
                RefreshSkinPreview(true);
                refreshWorlds();
                LoadTrackedContentFast();
                refreshInstanceFiles();
                refreshInstanceLogs();
                refreshInstanceScreenshots();
                settings_notice_ = QString("Storage relocated to: %1").arg(dataDirPath());
                notice_banner_ = settings_notice_;
                AppendLog("[STORAGE] Data directory relocated to: " + paths::DataDir().string());
            } else {
                error_banner_ = QString::fromStdString(err);
                AppendLog("[STORAGE ERROR] " + err);
            }
            emit storageChanged();
            emit settingsChanged();
            emit settingsProfilesChanged();
            emit skinsChanged();
            emit serversChanged();
            emit contentChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::resetDataDirToDefault(bool copyExisting, bool removeOldAfterCopy) {
    relocateDataDir(defaultDataDirPath(), copyExisting, removeOldAfterCopy);
}

QVariantList BlazeBackend::settingsProfiles() const {
    QVariantList list;
    const std::string& def_id = instances_.Config().default_settings_profile_id;
    for (const auto& p : settings_profiles_.Profiles()) {
        QVariantMap m;
        m["id"] = QString::fromStdString(p.id);
        m["name"] = QString::fromStdString(p.name);
        m["description"] = QString::fromStdString(p.description);
        m["sourceInstanceName"] = QString::fromStdString(p.source_instance_name);
        m["createdAt"] = QString::fromStdString(p.created_at);
        m["updatedAt"] = QString::fromStdString(p.updated_at);
        m["isDefault"] = (!def_id.empty() && p.id == def_id);

        m["keybinds"] = p.scope.keybinds;
        m["controls"] = p.scope.controls;
        m["video"] = p.scope.video;
        m["audio"] = p.scope.audio;
        m["serversDat"] = p.scope.servers_dat;
        m["launcherSettings"] = p.scope.launcher_settings;

        m["hasOptionsTxt"] = p.has_options_txt;
        m["hasServersDat"] = p.has_servers_dat;
        m["optionKeyCount"] = p.option_key_count;
        m["ramMb"] = p.ram_mb;
        m["minRamMb"] = p.min_ram_mb;

        QStringList tags;
        if (p.scope.keybinds && p.has_options_txt) tags << QStringLiteral("KEYBINDS");
        if (p.scope.controls && p.has_options_txt) tags << QStringLiteral("CONTROLS");
        if (p.scope.video && p.has_options_txt) tags << QStringLiteral("VIDEO");
        if (p.scope.audio && p.has_options_txt) tags << QStringLiteral("AUDIO");
        if (p.scope.servers_dat && p.has_servers_dat) tags << QStringLiteral("SERVERS");
        if (p.scope.launcher_settings) tags << QString("%1G JVM").arg(p.ram_mb / 1024.0, 0, 'f', 1);
        m["tags"] = tags;
        list.push_back(m);
    }
    return list;
}

QString BlazeBackend::defaultSettingsProfileId() const {
    return QString::fromStdString(instances_.Config().default_settings_profile_id);
}

bool BlazeBackend::saveSettingsProfileFromInstance(const QString& instanceId,
                                                   const QString& profileName,
                                                   const QString& description,
                                                   bool keybinds,
                                                   bool controls,
                                                   bool video,
                                                   bool audio,
                                                   bool serversDat,
                                                   bool launcherSettings,
                                                   const QString& overwriteId) {
    const std::string iid = instanceId.trimmed().isEmpty()
                                ? instances_.SelectedInstanceId()
                                : instanceId.trimmed().toStdString();
    const auto* src = instances_.FindById(iid);
    if (!src) {
        error_banner_ = QStringLiteral("Select a valid source instance first.");
        emit stateChanged();
        return false;
    }

    instances::SettingsSyncScope scope;
    scope.keybinds = keybinds;
    scope.controls = controls;
    scope.video = video;
    scope.audio = audio;
    scope.servers_dat = serversDat;
    scope.launcher_settings = launcherSettings;

    instances::SettingsProfile saved;
    std::string err;
    const std::string ov = overwriteId.trimmed().toStdString();
    if (!settings_profiles_.SaveProfileFromInstance(
            profileName.toStdString(),
            description.toStdString(),
            *src,
            instances_.InstanceGameDir(*src),
            scope,
            ov,
            saved,
            err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }

    error_banner_.clear();
    const QString action = ov.empty() ? QStringLiteral("Saved settings profile") : QStringLiteral("Updated settings profile");
    const QString msg = QString("%1 '%2' from '%3' (%4 option keys%5%6).")
                            .arg(action,
                                 QString::fromStdString(saved.name),
                                 QString::fromStdString(src->name))
                            .arg(saved.option_key_count)
                            .arg(saved.has_servers_dat ? QStringLiteral(", servers.dat") : QString())
                            .arg(saved.scope.launcher_settings ? QStringLiteral(", RAM/JVM") : QString());
    notice_banner_ = msg;
    settings_notice_ = msg;
    AppendLog("[PROFILES] " + msg.toStdString());
    emit settingsProfilesChanged();
    emit settingsChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::renameSettingsProfile(const QString& profileId, const QString& newName) {
    std::string err;
    if (!settings_profiles_.RenameProfile(profileId.toStdString(), newName.toStdString(), err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }
    error_banner_.clear();
    notice_banner_ = QString("Renamed settings profile to '%1'.").arg(newName.trimmed());
    settings_notice_ = notice_banner_;
    AppendLog("[PROFILES] " + notice_banner_.toStdString());
    emit settingsProfilesChanged();
    emit settingsChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::deleteSettingsProfile(const QString& profileId) {
    const std::string pid = profileId.toStdString();
    QString old_name = profileId;
    if (const auto* p = settings_profiles_.FindById(pid)) {
        old_name = QString::fromStdString(p->name);
    }

    std::string err;
    if (!settings_profiles_.DeleteProfile(pid, err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }

    if (instances_.Config().default_settings_profile_id == pid) {
        instances_.Config().default_settings_profile_id.clear();
        instances_.SaveConfig();
    }

    error_banner_.clear();
    notice_banner_ = QString("Deleted settings profile '%1'.").arg(old_name);
    settings_notice_ = notice_banner_;
    AppendLog("[PROFILES] " + notice_banner_.toStdString());
    emit settingsProfilesChanged();
    emit settingsChanged();
    emit stateChanged();
    return true;
}

void BlazeBackend::setDefaultSettingsProfile(const QString& profileId) {
    const std::string pid = profileId.trimmed().toStdString();
    if (!pid.empty() && settings_profiles_.FindById(pid) == nullptr) {
        error_banner_ = QStringLiteral("Settings profile not found.");
        emit stateChanged();
        return;
    }

    instances_.Config().default_settings_profile_id = pid;
    instances_.SaveConfig();

    error_banner_.clear();
    if (pid.empty()) {
        notice_banner_ = QStringLiteral("Cleared default settings profile for new instances.");
    } else {
        const auto* p = settings_profiles_.FindById(pid);
        notice_banner_ = QString("Set '%1' as default settings profile for new instances.")
                             .arg(QString::fromStdString(p ? p->name : pid));
    }
    settings_notice_ = notice_banner_;
    AppendLog("[PROFILES] " + notice_banner_.toStdString());
    emit settingsProfilesChanged();
    emit settingsChanged();
    emit stateChanged();
}

bool BlazeBackend::applySettingsProfileToInstance(const QString& profileId, const QString& instanceId) {
    const std::string pid = profileId.toStdString();
    const std::string iid = instanceId.trimmed().isEmpty()
                                ? instances_.SelectedInstanceId()
                                : instanceId.trimmed().toStdString();

    const auto* prof = settings_profiles_.FindById(pid);
    auto* target = instances_.FindById(iid);
    if (!prof || !target) {
        error_banner_ = QStringLiteral("Invalid settings profile or target instance.");
        emit stateChanged();
        return false;
    }

    if (IsInstanceRunning(target->id)) {
        error_banner_ = QString("Cannot apply profile to '%1' while it is running. Stop the instance first.")
                            .arg(QString::fromStdString(target->name));
        emit stateChanged();
        return false;
    }

    bool cfg_changed = false;
    std::string err;
    if (!settings_profiles_.ApplyProfileToInstance(pid, *target, instances_.InstanceGameDir(*target), cfg_changed, err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }

    if (cfg_changed) {
        instances_.Save();
    }

    error_banner_.clear();
    notice_banner_ = QString("Applied settings profile '%1' to '%2'.")
                         .arg(QString::fromStdString(prof->name),
                              QString::fromStdString(target->name));
    settings_notice_ = notice_banner_;
    AppendLog("[PROFILES] " + notice_banner_.toStdString());
    emit settingsChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::applySettingsProfileToAllInstances(const QString& profileId) {
    const std::string pid = profileId.toStdString();
    const auto* prof = settings_profiles_.FindById(pid);
    if (!prof) {
        error_banner_ = QStringLiteral("Settings profile not found.");
        emit stateChanged();
        return false;
    }

    std::set<std::string> running_ids;
    for (const auto& [rid, runner] : running_processes_) {
        if (runner) running_ids.insert(rid);
    }

    instances::SettingsSyncResult res;
    if (!settings_profiles_.ApplyProfileToAllInstances(pid, instances_, running_ids, res)) {
        error_banner_ = QString::fromStdString(res.error);
        emit stateChanged();
        return false;
    }

    error_banner_.clear();
    QString msg = QString("Applied profile '%1' to %2 %3.")
                      .arg(QString::fromStdString(prof->name))
                      .arg(res.updated_count)
                      .arg(res.updated_count == 1 ? QStringLiteral("instance") : QStringLiteral("instances"));
    if (res.skipped_running_count > 0) {
        msg += QString(" Skipped %1 running.").arg(res.skipped_running_count);
    }
    notice_banner_ = msg;
    settings_notice_ = msg;
    AppendLog("[PROFILES] " + msg.toStdString());
    emit settingsChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::syncSettingsFromInstanceToAll(const QString& sourceInstanceId,
                                                 bool keybinds,
                                                 bool controls,
                                                 bool video,
                                                 bool audio,
                                                 bool serversDat,
                                                 bool launcherSettings) {
    const std::string sid = sourceInstanceId.trimmed().isEmpty()
                                ? instances_.SelectedInstanceId()
                                : sourceInstanceId.trimmed().toStdString();
    const auto* src = instances_.FindById(sid);
    if (!src) {
        error_banner_ = QStringLiteral("Select a valid source instance to sync from.");
        emit stateChanged();
        return false;
    }

    if (instances_.Instances().size() <= 1) {
        error_banner_ = QStringLiteral("Create at least one other instance to sync settings across instances.");
        emit stateChanged();
        return false;
    }

    instances::SettingsSyncScope scope;
    scope.keybinds = keybinds;
    scope.controls = controls;
    scope.video = video;
    scope.audio = audio;
    scope.servers_dat = serversDat;
    scope.launcher_settings = launcherSettings;

    std::set<std::string> running_ids;
    for (const auto& [rid, runner] : running_processes_) {
        if (runner) running_ids.insert(rid);
    }

    const std::string src_name = src->name;
    instances::SettingsSyncResult res;
    if (!settings_profiles_.SyncFromInstanceToAll(*src, instances_, running_ids, scope, res)) {
        error_banner_ = QString::fromStdString(res.error);
        emit stateChanged();
        return false;
    }

    error_banner_.clear();
    QString msg = QString("Synced settings from '%1' to %2 other %3.")
                      .arg(QString::fromStdString(src_name))
                      .arg(res.updated_count)
                      .arg(res.updated_count == 1 ? QStringLiteral("instance") : QStringLiteral("instances"));
    if (res.skipped_running_count > 0) {
        msg += QString(" Skipped %1 running.").arg(res.skipped_running_count);
    }
    notice_banner_ = msg;
    settings_notice_ = msg;
    AppendLog("[SYNC] " + msg.toStdString());
    emit settingsChanged();
    emit stateChanged();
    return true;
}

// =============================================================================
// Git-Style Instance Snapshots & Config Diffing
// =============================================================================
void BlazeBackend::EffectiveSnapshotSettingsFor(const instances::Instance& inst,
                                                bool& out_auto,
                                                int& out_max_auto,
                                                bool& out_backup_jars) const {
    const auto& cfg = instances_.Config();
    if (inst.snapshot_auto_mode == "always") out_auto = true;
    else if (inst.snapshot_auto_mode == "never") out_auto = false;
    else out_auto = cfg.auto_snapshot_before_updates;

    out_max_auto = (inst.snapshot_max_auto_override > 0) ? inst.snapshot_max_auto_override : cfg.max_auto_snapshots;

    if (inst.snapshot_backup_jars_mode == "always") out_backup_jars = true;
    else if (inst.snapshot_backup_jars_mode == "never") out_backup_jars = false;
    else out_backup_jars = cfg.snapshot_backup_jars;
}

std::string BlazeBackend::EffectiveSnapshotIgnorePatternsFor(const instances::Instance& inst) const {
    const auto& cfg = instances_.Config();
    const std::string global_pat = cfg.snapshot_ignore_customized
                                       ? cfg.snapshot_ignore_patterns
                                       : instances::SnapshotManager::DefaultIgnorePatterns();
    if (inst.snapshot_ignore_mode == "custom") {
        return inst.snapshot_ignore_patterns;
    }
    if (inst.snapshot_ignore_mode == "extend" && !inst.snapshot_ignore_patterns.empty()) {
        return global_pat + "\n# Instance-specific ignore rules\n" + inst.snapshot_ignore_patterns;
    }
    return global_pat;
}

QString BlazeBackend::snapshotIgnorePatterns() const {
    const auto& cfg = instances_.Config();
    if (cfg.snapshot_ignore_customized) {
        return QString::fromStdString(cfg.snapshot_ignore_patterns);
    }
    return QString::fromStdString(instances::SnapshotManager::DefaultIgnorePatterns());
}

QString BlazeBackend::defaultSnapshotIgnorePatterns() const {
    return QString::fromStdString(instances::SnapshotManager::DefaultIgnorePatterns());
}

void BlazeBackend::setGlobalSnapshotIgnorePatterns(const QString& patterns) {
    auto& cfg = instances_.Config();
    cfg.snapshot_ignore_customized = true;
    cfg.snapshot_ignore_patterns = patterns.toStdString();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Saved global snapshot ignore list.");
    emit settingsChanged();
    emit snapshotsChanged();
}

void BlazeBackend::resetGlobalSnapshotIgnorePatterns() {
    auto& cfg = instances_.Config();
    cfg.snapshot_ignore_customized = false;
    cfg.snapshot_ignore_patterns = instances::SnapshotManager::DefaultIgnorePatterns();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Reset snapshot ignore list to defaults.");
    emit settingsChanged();
    emit snapshotsChanged();
}

void BlazeBackend::TryAutoSnapshot(const instances::Instance& inst,
                                   const std::string& label,
                                   const std::string& trigger) {
    bool do_auto = false;
    int max_auto = 15;
    bool backup_jars = true;
    EffectiveSnapshotSettingsFor(inst, do_auto, max_auto, backup_jars);
    if (!do_auto) return;

    const instances::SnapshotRuntimeState rt{
        inst.mc_version, inst.loader, inst.loader_version, inst.extra_jvm_args};
    const std::string ignore_pat = EffectiveSnapshotIgnorePatternsFor(inst);
    const std::string storage_mode = instances_.Config().snapshot_storage_mode;
    instances::SnapshotMeta meta;
    std::string err;
    if (instances::SnapshotManager::CreateSnapshot(
            instances_.InstanceGameDir(inst), rt,
            label, trigger, true, backup_jars, storage_mode, max_auto, ignore_pat, meta, err)) {
        AppendLog("[SNAPSHOT] Auto-created '" + meta.label + "' (" +
                      std::to_string(meta.mod_count) + " mods, " +
                      std::to_string(meta.config_file_count) + " configs)",
                  inst.id);
    }
}

void BlazeBackend::EffectiveSnapshotSettingsForServer(const servers::ServerInstance& srv,
                                                      bool& out_auto,
                                                      int& out_max_auto,
                                                      bool& out_backup_jars) const {
    const auto& cfg = instances_.Config();
    if (srv.snapshot_auto_mode == "always") out_auto = true;
    else if (srv.snapshot_auto_mode == "never") out_auto = false;
    else out_auto = cfg.server_auto_snapshot_before_updates;

    out_max_auto = (srv.snapshot_max_auto > 0) ? srv.snapshot_max_auto : cfg.server_max_auto_snapshots;
    out_max_auto = std::clamp(out_max_auto, 1, 100);

    if (srv.snapshot_backup_jars_mode == "always") out_backup_jars = true;
    else if (srv.snapshot_backup_jars_mode == "never") out_backup_jars = false;
    else out_backup_jars = cfg.server_snapshot_backup_jars;
}

std::string BlazeBackend::EffectiveSnapshotIgnorePatternsForServer(const servers::ServerInstance& srv) const {
    const auto& cfg = instances_.Config();
    const std::string global_pat = cfg.server_snapshot_ignore_customized
                                       ? cfg.server_snapshot_ignore_patterns
                                       : instances::SnapshotManager::DefaultServerIgnorePatterns();
    if (srv.snapshot_ignore_mode == "custom") {
        return srv.snapshot_ignore_patterns;
    }
    if (srv.snapshot_ignore_mode == "extend" && !srv.snapshot_ignore_patterns.empty()) {
        return global_pat + "\n# Server-specific ignore rules\n" + srv.snapshot_ignore_patterns;
    }
    return global_pat;
}

QString BlazeBackend::serverSnapshotIgnorePatterns() const {
    const auto& cfg = instances_.Config();
    if (cfg.server_snapshot_ignore_customized) {
        return QString::fromStdString(cfg.server_snapshot_ignore_patterns);
    }
    return QString::fromStdString(instances::SnapshotManager::DefaultServerIgnorePatterns());
}

QString BlazeBackend::defaultServerSnapshotIgnorePatterns() const {
    return QString::fromStdString(instances::SnapshotManager::DefaultServerIgnorePatterns());
}

void BlazeBackend::setGlobalServerSnapshotSettings(bool autoBeforeUpdates,
                                                   int maxAutoSnapshots,
                                                   bool backupJars,
                                                   const QString& storageMode) {
    auto& cfg = instances_.Config();
    cfg.server_auto_snapshot_before_updates = autoBeforeUpdates;
    cfg.server_max_auto_snapshots = std::clamp(maxAutoSnapshots, 1, 100);
    cfg.server_snapshot_backup_jars = backupJars;
    if (!storageMode.trimmed().isEmpty()) {
        std::string sm = ToLowerAscii(storageMode.trimmed().toStdString());
        cfg.server_snapshot_storage_mode = (sm == "redownload" || sm == "copy") ? sm : "hardlink";
    }
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Saved global server snapshot settings.");
    emit settingsChanged();
}

void BlazeBackend::setGlobalServerSnapshotIgnorePatterns(const QString& patterns) {
    auto& cfg = instances_.Config();
    cfg.server_snapshot_ignore_customized = true;
    cfg.server_snapshot_ignore_patterns = patterns.toStdString();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Saved global server snapshot ignore list.");
    emit settingsChanged();
    emit serversChanged();
    emit snapshotsChanged();
}

void BlazeBackend::resetGlobalServerSnapshotIgnorePatterns() {
    auto& cfg = instances_.Config();
    cfg.server_snapshot_ignore_customized = false;
    cfg.server_snapshot_ignore_patterns = instances::SnapshotManager::DefaultServerIgnorePatterns();
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Reset server snapshot ignore list to defaults.");
    emit settingsChanged();
    emit serversChanged();
    emit snapshotsChanged();
}

void BlazeBackend::TryAutoSnapshotServer(const servers::ServerInstance& srv,
                                         const std::string& label,
                                         const std::string& trigger) {
    bool do_auto = false;
    int max_auto = 15;
    bool backup_jars = true;
    EffectiveSnapshotSettingsForServer(srv, do_auto, max_auto, backup_jars);
    if (!do_auto) return;

    const instances::SnapshotRuntimeState rt{
        srv.mc_version, srv.platform, srv.loader_version, srv.custom_jvm_args};
    const std::string ignore_pat = EffectiveSnapshotIgnorePatternsForServer(srv);
    const std::string storage_mode = instances_.Config().server_snapshot_storage_mode;
    instances::SnapshotMeta meta;
    std::string err;
    if (instances::SnapshotManager::CreateSnapshot(
            servers_.ServerDir(srv), rt,
            label, trigger, true, backup_jars, storage_mode, max_auto, ignore_pat, meta, err)) {
        AppendServerLog("[SNAPSHOT] Auto-created '" + meta.label + "' (" +
                        std::to_string(meta.mod_count) + " mods/plugins, " +
                        std::to_string(meta.config_file_count) + " configs)", srv.id);
        refreshServerSnapshots();
        if (snapshot_target_is_server_) {
            refreshInstanceSnapshots();
        }
    }
}

void BlazeBackend::saveSelectedServerSnapshotSettings(const QVariantMap& cfg) {
    auto* srv = servers_.SelectedServer();
    if (!srv) return;

    if (cfg.contains("snapshotAutoMode")) {
        std::string v = ToLowerAscii(cfg.value("snapshotAutoMode").toString().trimmed().toStdString());
        srv->snapshot_auto_mode = (v == "always" || v == "never") ? v : "inherit";
    }
    if (cfg.contains("snapshotMaxAuto")) {
        srv->snapshot_max_auto = std::clamp(cfg.value("snapshotMaxAuto").toInt(), 0, 100);
    }
    if (cfg.contains("snapshotBackupJarsMode")) {
        std::string v = ToLowerAscii(cfg.value("snapshotBackupJarsMode").toString().trimmed().toStdString());
        srv->snapshot_backup_jars_mode = (v == "always" || v == "never") ? v : "inherit";
    }
    if (cfg.contains("snapshotIgnoreMode")) {
        std::string v = ToLowerAscii(cfg.value("snapshotIgnoreMode").toString().trimmed().toStdString());
        srv->snapshot_ignore_mode = (v == "extend" || v == "custom") ? v : "inherit";
    }
    if (cfg.contains("snapshotIgnorePatterns")) {
        srv->snapshot_ignore_patterns = cfg.value("snapshotIgnorePatterns").toString().toStdString();
    }
    servers_.Save();
    notice_banner_ = QStringLiteral("Saved server snapshot settings.");
    error_banner_.clear();
    emit serversChanged();
    emit snapshotsChanged();
    emit stateChanged();
}

void BlazeBackend::setGlobalSnapshotSettings(bool autoBeforeUpdates,
                                             int maxAutoSnapshots,
                                             bool backupJars,
                                             const QString& storageMode) {
    auto& cfg = instances_.Config();
    cfg.auto_snapshot_before_updates = autoBeforeUpdates;
    cfg.max_auto_snapshots = std::clamp(maxAutoSnapshots, 1, 100);
    cfg.snapshot_backup_jars = backupJars;
    if (!storageMode.trimmed().isEmpty()) {
        std::string sm = ToLowerAscii(storageMode.trimmed().toStdString());
        cfg.snapshot_storage_mode = (sm == "redownload" || sm == "copy") ? sm : "hardlink";
    }
    instances_.SaveConfig();
    settings_notice_ = QStringLiteral("Saved global snapshot settings.");
    emit settingsChanged();
}

namespace {

QVariantMap CheckoutJournalToVariantMap(const instances::CheckoutJournalInfo& j) {
    QVariantMap m;
    m["active"] = j.active;
    m["targetSnapshotId"] = QString::fromStdString(j.target_snapshot_id);
    m["targetLabel"] = QString::fromStdString(j.target_label);
    m["safetySnapshotId"] = QString::fromStdString(j.safety_snapshot_id);
    m["restoreMods"] = j.restore_mods;
    m["restoreConfigs"] = j.restore_configs;
    m["startedAt"] = QString::fromStdString(j.started_at);
    return m;
}

QVariantList SnapshotsToVariantList(const std::vector<instances::SnapshotMeta>& list) {
    std::unordered_map<std::string, std::string> label_by_id;
    for (const auto& s : list) label_by_id[s.id] = s.label;

    QVariantList out;
    out.reserve(static_cast<qsizetype>(list.size()));
    for (size_t i = 0; i < list.size(); ++i) {
        const auto& s = list[i];
        QVariantMap m;
        m["id"] = QString::fromStdString(s.id);
        m["parentId"] = QString::fromStdString(s.parent_id);
        std::string plabel;
        if (!s.parent_id.empty()) {
            if (auto it = label_by_id.find(s.parent_id); it != label_by_id.end()) plabel = it->second;
        }
        bool divergent = !s.parent_id.empty() && (i + 1 < list.size()) && (list[i + 1].id != s.parent_id);
        m["parentLabel"] = QString::fromStdString(plabel);
        m["isDivergent"] = divergent;
        m["label"] = QString::fromStdString(s.label);
        m["trigger"] = QString::fromStdString(s.trigger);
        m["isAuto"] = s.is_auto;
        m["isHead"] = s.is_head;
        m["createdAt"] = QString::fromStdString(s.created_at);
        m["mcVersion"] = QString::fromStdString(s.mc_version);
        m["loader"] = QString::fromStdString(s.loader);
        m["loaderVersion"] = QString::fromStdString(s.loader_version);
        m["extraJvmArgs"] = QString::fromStdString(s.extra_jvm_args);
        m["modCount"] = s.mod_count;
        m["resourcepackCount"] = s.resourcepack_count;
        m["shaderCount"] = s.shader_count;
        m["datapackCount"] = s.datapack_count;
        m["configFileCount"] = s.config_file_count;
        m["jarBackupCount"] = s.jar_backup_count;
        m["hasJarBackups"] = s.has_jar_backups;
        out.append(std::move(m));
    }
    return out;
}

QVariantMap SnapshotDiffToVariantMap(const instances::SnapshotDiffResult& diff) {
    QVariantMap out;
    QVariantList runtime_diffs;
    for (const auto& rd : diff.runtime_diffs) {
        QVariantMap row;
        row["field"] = QString::fromStdString(rd.field);
        row["label"] = QString::fromStdString(rd.label);
        row["oldValue"] = QString::fromStdString(rd.old_value);
        row["newValue"] = QString::fromStdString(rd.new_value);
        runtime_diffs.append(std::move(row));
    }
    QVariantList mod_diffs;
    for (const auto& md : diff.mod_diffs) {
        QVariantMap row;
        row["category"] = QString::fromStdString(md.category);
        row["worldName"] = QString::fromStdString(md.world_name);
        row["status"] = QString::fromStdString(md.status);
        row["modId"] = QString::fromStdString(md.mod_id);
        row["displayName"] = QString::fromStdString(md.display_name);
        row["oldVersion"] = QString::fromStdString(md.old_version);
        row["newVersion"] = QString::fromStdString(md.new_version);
        row["oldFile"] = QString::fromStdString(md.old_file);
        row["newFile"] = QString::fromStdString(md.new_file);
        row["oldEnabled"] = md.old_enabled;
        row["newEnabled"] = md.new_enabled;
        mod_diffs.append(std::move(row));
    }
    QVariantList file_diffs;
    for (const auto& fd : diff.file_diffs) {
        QVariantMap row;
        row["relPath"] = QString::fromStdString(fd.rel_path);
        row["status"] = QString::fromStdString(fd.status);
        row["oldSize"] = static_cast<qint64>(fd.old_size);
        row["newSize"] = static_cast<qint64>(fd.new_size);
        row["isBinary"] = fd.is_binary;
        file_diffs.append(std::move(row));
    }
    out["valid"] = true;
    out["baseSnapshotId"] = QString::fromStdString(diff.base_snapshot_id);
    out["baseLabel"] = QString::fromStdString(diff.base_label);
    out["targetSnapshotId"] = QString::fromStdString(diff.target_snapshot_id);
    out["targetLabel"] = QString::fromStdString(diff.target_label);
    out["modsAdded"] = diff.mods_added;
    out["modsRemoved"] = diff.mods_removed;
    out["modsUpdated"] = diff.mods_updated;
    out["modsToggled"] = diff.mods_toggled;
    out["filesAdded"] = diff.files_added;
    out["filesRemoved"] = diff.files_removed;
    out["filesModified"] = diff.files_modified;
    out["runtimeDiffs"] = runtime_diffs;
    out["modDiffs"] = mod_diffs;
    out["fileDiffs"] = file_diffs;
    return out;
}

} // namespace

BlazeBackend::SnapshotTargetInfo BlazeBackend::ResolveSnapshotTarget() const {
    SnapshotTargetInfo t;
    if (snapshot_target_is_server_) {
        const auto* srv = servers_.SelectedServer();
        if (!srv) return t;
        t.valid = true;
        t.is_server = true;
        t.id = srv->id;
        t.name = srv->name;
        t.game_dir = servers_.ServerDir(*srv);
        t.runtime = instances::SnapshotRuntimeState{
            srv->mc_version, srv->platform, srv->loader_version, srv->custom_jvm_args};
        t.is_running = (server_running_ && running_server_id_ == srv->id) || server_busy_;
        t.ignore_patterns = EffectiveSnapshotIgnorePatternsForServer(*srv);
        bool do_auto = false;
        EffectiveSnapshotSettingsForServer(*srv, do_auto, t.max_auto, t.backup_jars);
        return t;
    }
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return t;
    t.valid = true;
    t.is_server = false;
    t.id = inst->id;
    t.name = inst->name;
    t.game_dir = instances_.InstanceGameDir(*inst);
    t.runtime = instances::SnapshotRuntimeState{
        inst->mc_version, inst->loader, inst->loader_version, inst->extra_jvm_args};
    t.is_running = IsInstanceRunning(inst->id);
    t.ignore_patterns = EffectiveSnapshotIgnorePatternsFor(*inst);
    bool do_auto = false;
    EffectiveSnapshotSettingsFor(*inst, do_auto, t.max_auto, t.backup_jars);
    return t;
}

void BlazeBackend::setSnapshotTargetMode(bool isServer) {
    if (snapshot_target_is_server_ != isServer) {
        snapshot_target_is_server_ = isServer;
    }
    refreshInstanceSnapshots();
}

void BlazeBackend::refreshInstanceSnapshots() {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) {
        instance_snapshots_.clear();
        head_snapshot_id_.clear();
        instance_snapshots_storage_label_.clear();
        pending_checkout_journal_.clear();
        if (snapshot_target_is_server_) {
            server_snapshots_.clear();
            server_snapshots_storage_label_.clear();
            emit serverSnapshotsChanged();
        }
        emit snapshotsChanged();
        return;
    }
    auto list = instances::SnapshotManager::ListSnapshots(target.game_dir);
    std::string head_id = instances::SnapshotManager::GetHeadSnapshotId(target.game_dir);
    uint64_t bytes = instances::SnapshotManager::GetTotalStorageBytes(target.game_dir);
    auto journal = instances::SnapshotManager::GetPendingCheckoutJournal(target.game_dir);
    instance_snapshots_ = SnapshotsToVariantList(list);
    head_snapshot_id_ = QString::fromStdString(head_id);
    instance_snapshots_storage_label_ = bytes > 0 ? FormatBytesCompact(bytes) : QString();
    pending_checkout_journal_ = CheckoutJournalToVariantMap(journal);
    if (target.is_server) {
        server_snapshots_ = instance_snapshots_;
        server_snapshots_storage_label_ = instance_snapshots_storage_label_;
        emit serverSnapshotsChanged();
    }
    emit snapshotsChanged();
}

void BlazeBackend::createInstanceSnapshot(const QString& label) {
    createInstanceSnapshotWithOptions(label, QString(), false);
}

void BlazeBackend::createInstanceSnapshotWithOptions(const QString& label,
                                                     const QString& instanceIgnoreRules,
                                                     bool saveIgnoreToInstance) {
    if (snapshots_busy_) return;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return;

    const std::string extra_rules = instanceIgnoreRules.toStdString();
    std::string effective_ignore = target.ignore_patterns;
    if (!target.is_server) {
        if (auto* inst = instances_.SelectedInstance()) {
            if (saveIgnoreToInstance) {
                std::string trimmed_extra = extra_rules;
                while (!trimmed_extra.empty() && (trimmed_extra.back() == '\r' || trimmed_extra.back() == '\n' || trimmed_extra.back() == ' ')) {
                    trimmed_extra.pop_back();
                }
                if (inst->snapshot_ignore_mode == "custom") {
                    inst->snapshot_ignore_patterns = extra_rules;
                } else if (!trimmed_extra.empty()) {
                    inst->snapshot_ignore_mode = "extend";
                    inst->snapshot_ignore_patterns = extra_rules;
                } else {
                    inst->snapshot_ignore_mode = "inherit";
                    inst->snapshot_ignore_patterns.clear();
                }
                instances_.Save();
                effective_ignore = EffectiveSnapshotIgnorePatternsFor(*inst);
                emit filesChanged();
                emit stateChanged();
            } else if (!extra_rules.empty()) {
                effective_ignore += "\n# Snapshot one-off ignore rules\n" + extra_rules;
            }
        }
    } else if (auto* srv = servers_.SelectedServer()) {
        if (saveIgnoreToInstance) {
            std::string trimmed_extra = extra_rules;
            while (!trimmed_extra.empty() && (trimmed_extra.back() == '\r' || trimmed_extra.back() == '\n' || trimmed_extra.back() == ' ')) {
                trimmed_extra.pop_back();
            }
            if (srv->snapshot_ignore_mode == "custom") {
                srv->snapshot_ignore_patterns = extra_rules;
            } else if (!trimmed_extra.empty()) {
                srv->snapshot_ignore_mode = "extend";
                srv->snapshot_ignore_patterns = extra_rules;
            } else {
                srv->snapshot_ignore_mode = "inherit";
                srv->snapshot_ignore_patterns.clear();
            }
            servers_.Save();
            effective_ignore = EffectiveSnapshotIgnorePatternsForServer(*srv);
            emit serversChanged();
            emit stateChanged();
        } else if (!extra_rules.empty()) {
            effective_ignore += "\n# Snapshot one-off ignore rules\n" + extra_rules;
        }
    }

    const bool is_server = target.is_server;
    const std::string target_id = target.id;
    const instances::SnapshotRuntimeState snap_rt = target.runtime;
    const std::string snap_ignore = effective_ignore;
    const std::string snap_storage = is_server
                                         ? instances_.Config().server_snapshot_storage_mode
                                         : instances_.Config().snapshot_storage_mode;
    const auto game_dir = target.game_dir;
    const std::string lbl = label.trimmed().toStdString();
    const bool backup_jars = target.backup_jars;
    const int max_auto = target.max_auto;

    if (snapshot_thread_.joinable()) snapshot_thread_.join();
    snapshots_busy_ = true;
    emit snapshotsChanged();

    snapshot_thread_ = std::thread([this, is_server, target_id, snap_rt, snap_ignore, snap_storage, game_dir, lbl, backup_jars, max_auto]() {
        instances::SnapshotMeta meta;
        std::string err;
        bool ok = instances::SnapshotManager::CreateSnapshot(
            game_dir, snap_rt, lbl, "manual", false, backup_jars, snap_storage, max_auto, snap_ignore, meta, err);

        auto list = instances::SnapshotManager::ListSnapshots(game_dir);
        std::string head_id = instances::SnapshotManager::GetHeadSnapshotId(game_dir);
        uint64_t bytes = instances::SnapshotManager::GetTotalStorageBytes(game_dir);
        QVariantList qlist = SnapshotsToVariantList(list);
        QString qhead = QString::fromStdString(head_id);
        QString qbytes = bytes > 0 ? FormatBytesCompact(bytes) : QString();

        QMetaObject::invokeMethod(this, [this, is_server, target_id, ok, meta, err, qlist, qhead, qbytes]() {
            snapshots_busy_ = false;
            const auto cur = ResolveSnapshotTarget();
            if (cur.valid && cur.is_server == is_server && cur.id == target_id) {
                instance_snapshots_ = qlist;
                head_snapshot_id_ = qhead;
                instance_snapshots_storage_label_ = qbytes;
            }
            if (is_server) {
                if (const auto* srv = servers_.SelectedServer(); srv && srv->id == target_id) {
                    server_snapshots_ = qlist;
                    server_snapshots_storage_label_ = qbytes;
                }
                emit serverSnapshotsChanged();
            }
            if (ok) {
                notice_banner_ = QString("Created snapshot '%1' (%2 %3, %4 configs).")
                                     .arg(QString::fromStdString(meta.label))
                                     .arg(meta.mod_count)
                                     .arg(is_server ? "mods/plugins" : "mods")
                                     .arg(meta.config_file_count);
                error_banner_.clear();
                if (is_server) AppendServerLog("[SNAPSHOT] Created '" + meta.label + "'", target_id);
                else AppendLog("[SNAPSHOT] Created '" + meta.label + "'", target_id);
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit snapshotsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

bool BlazeBackend::isSnapshotPathIgnored(const QString& relPath, bool isDir) const {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return false;
    std::string rel = relPath.trimmed().toStdString();
    for (char& c : rel) if (c == '\\') c = '/';
    while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
    while (!rel.empty() && rel.back() == '/') rel.pop_back();
    if (rel.empty()) return false;
    std::string probe = isDir ? (rel + "/__probe__") : rel;
    return instances::SnapshotManager::IsPathIgnored(probe, target.ignore_patterns);
}

bool BlazeBackend::toggleServerSnapshotIgnorePath(const QString& relPath, bool isDir) {
    auto* srv = servers_.SelectedServer();
    if (!srv) return false;
    std::string rel = relPath.trimmed().toStdString();
    for (char& c : rel) if (c == '\\') c = '/';
    while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
    while (!rel.empty() && rel.back() == '/') rel.pop_back();
    if (rel.empty()) return false;

    const std::string pat = isDir ? (rel + "/**") : rel;
    const std::string alt_dir_pat = isDir ? (rel + "/") : rel;
    const std::string neg_pat = "!" + pat;
    const std::string alt_neg_pat = "!" + alt_dir_pat;
    const std::string probe = isDir ? (rel + "/__probe__") : rel;
    const bool currently_ignored =
        instances::SnapshotManager::IsPathIgnored(probe, EffectiveSnapshotIgnorePatternsForServer(*srv));

    auto split_lines = [](const std::string& text) {
        std::vector<std::string> out;
        std::istringstream iss(text);
        std::string line;
        while (std::getline(iss, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            out.push_back(line);
        }
        return out;
    };
    auto join_lines = [](const std::vector<std::string>& lines) {
        std::ostringstream oss;
        for (size_t i = 0; i < lines.size(); ++i) {
            if (i > 0) oss << "\n";
            oss << lines[i];
        }
        return oss.str();
    };
    auto trim_low = [](std::string s) {
        size_t b = 0;
        while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
        size_t e = s.size();
        while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
        s = s.substr(b, e - b);
        for (char& c : s) {
            if (c == '\\') c = '/';
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        return s;
    };

    const std::string pat_low = trim_low(pat);
    const std::string alt_low = trim_low(alt_dir_pat);
    const std::string neg_low = trim_low(neg_pat);
    const std::string alt_neg_low = trim_low(alt_neg_pat);

    auto lines = split_lines(srv->snapshot_ignore_patterns);
    if (!currently_ignored) {
        lines.erase(std::remove_if(lines.begin(), lines.end(), [&](const std::string& l) {
            std::string tl = trim_low(l);
            return tl == neg_low || tl == alt_neg_low || tl == pat_low || tl == alt_low;
        }), lines.end());
        lines.push_back(pat);
        if (srv->snapshot_ignore_mode == "inherit") srv->snapshot_ignore_mode = "extend";
        srv->snapshot_ignore_patterns = join_lines(lines);
        servers_.Save();
        notice_banner_ = QString("Added '%1' to server snapshot ignore list.").arg(QString::fromStdString(pat));
    } else {
        lines.erase(std::remove_if(lines.begin(), lines.end(), [&](const std::string& l) {
            std::string tl = trim_low(l);
            return tl == pat_low || tl == alt_low || tl == neg_low || tl == alt_neg_low;
        }), lines.end());
        srv->snapshot_ignore_patterns = join_lines(lines);

        if (instances::SnapshotManager::IsPathIgnored(probe, EffectiveSnapshotIgnorePatternsForServer(*srv))) {
            lines.push_back(neg_pat);
            if (srv->snapshot_ignore_mode == "inherit") srv->snapshot_ignore_mode = "extend";
            srv->snapshot_ignore_patterns = join_lines(lines);
        } else if (srv->snapshot_ignore_mode == "extend" && trim_low(srv->snapshot_ignore_patterns).empty()) {
            srv->snapshot_ignore_mode = "inherit";
            srv->snapshot_ignore_patterns.clear();
        }
        servers_.Save();
        notice_banner_ = QString("Removed '%1' from server snapshot ignore list.").arg(QString::fromStdString(pat));
    }

    error_banner_.clear();
    emit serversChanged();
    emit snapshotsChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::toggleSnapshotIgnorePath(const QString& relPath, bool isDir) {
    if (snapshot_target_is_server_) {
        return toggleServerSnapshotIgnorePath(relPath, isDir);
    }
    auto* inst = instances_.SelectedInstance();
    if (!inst) return false;
    std::string rel = relPath.trimmed().toStdString();
    for (char& c : rel) if (c == '\\') c = '/';
    while (!rel.empty() && rel.front() == '/') rel.erase(rel.begin());
    while (!rel.empty() && rel.back() == '/') rel.pop_back();
    if (rel.empty()) return false;

    const std::string pat = isDir ? (rel + "/**") : rel;
    const std::string alt_dir_pat = isDir ? (rel + "/") : rel;
    const std::string neg_pat = "!" + pat;
    const std::string alt_neg_pat = "!" + alt_dir_pat;
    const std::string probe = isDir ? (rel + "/__probe__") : rel;
    const bool currently_ignored =
        instances::SnapshotManager::IsPathIgnored(probe, EffectiveSnapshotIgnorePatternsFor(*inst));

    auto split_lines = [](const std::string& text) {
        std::vector<std::string> out;
        std::istringstream iss(text);
        std::string line;
        while (std::getline(iss, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            out.push_back(line);
        }
        return out;
    };
    auto join_lines = [](const std::vector<std::string>& lines) {
        std::ostringstream oss;
        for (size_t i = 0; i < lines.size(); ++i) {
            if (i > 0) oss << "\n";
            oss << lines[i];
        }
        return oss.str();
    };
    auto trim_low = [](std::string s) {
        size_t b = 0;
        while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
        size_t e = s.size();
        while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
        s = s.substr(b, e - b);
        for (char& c : s) {
            if (c == '\\') c = '/';
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        return s;
    };

    const std::string pat_low = trim_low(pat);
    const std::string alt_low = trim_low(alt_dir_pat);
    const std::string neg_low = trim_low(neg_pat);
    const std::string alt_neg_low = trim_low(alt_neg_pat);

    auto lines = split_lines(inst->snapshot_ignore_patterns);

    if (!currently_ignored) {
        // Remove any previous negation for this path, then add the ignore rule
        lines.erase(std::remove_if(lines.begin(), lines.end(), [&](const std::string& l) {
            std::string tl = trim_low(l);
            return tl == neg_low || tl == alt_neg_low || tl == pat_low || tl == alt_low;
        }), lines.end());
        lines.push_back(pat);
        if (inst->snapshot_ignore_mode == "inherit") inst->snapshot_ignore_mode = "extend";
        inst->snapshot_ignore_patterns = join_lines(lines);
        instances_.Save();
        notice_banner_ = QString("Added '%1' to snapshot ignore list.").arg(QString::fromStdString(pat));
    } else {
        // Remove exact matching ignore rule from instance rules first
        lines.erase(std::remove_if(lines.begin(), lines.end(), [&](const std::string& l) {
            std::string tl = trim_low(l);
            return tl == pat_low || tl == alt_low || tl == neg_low || tl == alt_neg_low;
        }), lines.end());
        inst->snapshot_ignore_patterns = join_lines(lines);

        // If still ignored (e.g. matched a global default or wildcard rule), append a negation rule
        if (instances::SnapshotManager::IsPathIgnored(probe, EffectiveSnapshotIgnorePatternsFor(*inst))) {
            lines.push_back(neg_pat);
            if (inst->snapshot_ignore_mode == "inherit") inst->snapshot_ignore_mode = "extend";
            inst->snapshot_ignore_patterns = join_lines(lines);
        } else if (inst->snapshot_ignore_mode == "extend" && trim_low(inst->snapshot_ignore_patterns).empty()) {
            inst->snapshot_ignore_mode = "inherit";
            inst->snapshot_ignore_patterns.clear();
        }
        instances_.Save();
        notice_banner_ = QString("Removed '%1' from snapshot ignore list.").arg(QString::fromStdString(pat));
    }

    error_banner_.clear();
    emit filesChanged();
    emit snapshotsChanged();
    emit stateChanged();
    return true;
}

QVariantList BlazeBackend::listSnapshotIgnorableItems() const {
    QVariantList out;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return out;

    const auto game_dir = target.game_dir;
    const std::string ignore_pat = target.ignore_patterns;
    const auto tracked = mods::ModPlatform::LoadContentManifest(game_dir);
    std::unordered_map<std::string, std::string> title_by_cat_base;
    for (const auto& tm : tracked) {
        std::string bn = tm.file_name;
        if (bn.size() > 9 && ToLowerAscii(bn.substr(bn.size() - 9)) == ".disabled") bn.resize(bn.size() - 9);
        if (!tm.title.empty()) {
            title_by_cat_base[ToLowerAscii(tm.category) + "|" + ToLowerAscii(bn)] = tm.title;
        }
    }

    std::error_code ec;
    auto push_entry = [&](const std::string& cat, const std::string& rel, const std::string& fn,
                          const std::string& world_name, bool is_dir, const std::string& display_override) {
        std::string base = fn;
        if (base.size() > 9 && ToLowerAscii(base.substr(base.size() - 9)) == ".disabled") base.resize(base.size() - 9);
        std::string label = display_override;
        if (label.empty()) {
            auto it = title_by_cat_base.find(ToLowerAscii(cat) + "|" + ToLowerAscii(base));
            if (it != title_by_cat_base.end()) label = it->second;
            if (label.empty() && target.is_server && cat == "mods") {
                auto it2 = title_by_cat_base.find("plugins|" + ToLowerAscii(base));
                if (it2 != title_by_cat_base.end()) label = it2->second;
            }
        }
        if (label.empty()) {
            label = base;
            if (label.size() > 4 && (ToLowerAscii(label.substr(label.size() - 4)) == ".zip" ||
                                     ToLowerAscii(label.substr(label.size() - 4)) == ".jar")) {
                label.resize(label.size() - 4);
            }
        }
        const std::string pat = is_dir ? (rel + "/**") : rel;
        const std::string probe = is_dir ? (rel + "/__probe__") : rel;
        QVariantMap m;
        m["category"] = QString::fromStdString(cat);
        m["label"] = QString::fromStdString(label);
        m["fileName"] = QString::fromStdString(fn);
        m["relPath"] = QString::fromStdString(rel);
        m["pattern"] = QString::fromStdString(pat);
        m["worldName"] = QString::fromStdString(world_name);
        m["isDir"] = is_dir;
        m["ignored"] = instances::SnapshotManager::IsPathIgnored(probe, ignore_pat);
        out.append(std::move(m));
    };

    // 1. Mods (and Plugins for servers)
    const auto indexed = debug::CrashAnalyzer::IndexInstanceMods(game_dir);
    for (const auto& im : indexed) {
        push_entry("mods", "mods/" + im.file_name, im.file_name, "", false, im.display_name);
    }
    if (target.is_server) {
        auto plugins_dir = game_dir / "plugins";
        if (std::filesystem::exists(plugins_dir, ec) && std::filesystem::is_directory(plugins_dir, ec)) {
            for (const auto& entry : std::filesystem::directory_iterator(plugins_dir, ec)) {
                if (!entry.is_regular_file(ec)) continue;
                std::string fn = entry.path().filename().string();
                std::string low = ToLowerAscii(fn);
                if (low.size() < 4) continue;
                if (low.substr(low.size() - 4) == ".jar" ||
                    (low.size() > 13 && low.substr(low.size() - 13) == ".jar.disabled")) {
                    push_entry("mods", "plugins/" + fn, fn, "", false, "");
                }
            }
        }
    }

    // 2. Resource Packs, Shaders, Global Data Packs
    auto scan_dir = [&](const std::filesystem::path& dir, const std::string& cat, const std::string& world_name) {
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) return;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            std::string fn = entry.path().filename().string();
            if (fn.empty() || fn[0] == '.') continue;
            std::string low = ToLowerAscii(fn);
            if (low.size() > 4 && low.substr(low.size() - 4) == ".txt") continue;
            if (low.size() > 5 && low.substr(low.size() - 5) == ".part") continue;
            bool is_dir = entry.is_directory(ec);
            bool is_file = entry.is_regular_file(ec);
            if (!is_dir && !is_file) continue;
            std::string rel;
            if (world_name.empty()) {
                rel = cat + "/" + fn;
            } else if (world_name.rfind("server:", 0) == 0) {
                rel = world_name.substr(7) + "/datapacks/" + fn;
            } else {
                rel = "saves/" + world_name + "/datapacks/" + fn;
            }
            push_entry(cat, rel, fn, world_name, is_dir, "");
        }
    };
    if (!target.is_server) {
        scan_dir(game_dir / "resourcepacks", "resourcepacks", "");
        scan_dir(game_dir / "shaderpacks", "shaderpacks", "");
    }
    scan_dir(game_dir / "datapacks", "datapacks", "");

    // 3. Per-world Data Packs
    if (!target.is_server) {
        auto saves_dir = game_dir / "saves";
        if (std::filesystem::exists(saves_dir, ec) && std::filesystem::is_directory(saves_dir, ec)) {
            for (const auto& we : std::filesystem::directory_iterator(saves_dir, ec)) {
                if (!we.is_directory(ec)) continue;
                std::string wn = we.path().filename().string();
                if (wn.empty() || wn[0] == '.') continue;
                scan_dir(we.path() / "datapacks", "datapacks", wn);
            }
        }
    } else {
        std::string level_name = "world";
        if (std::filesystem::exists(game_dir / "server.properties", ec)) {
            std::ifstream sp_ifs(game_dir / "server.properties");
            std::string line;
            while (std::getline(sp_ifs, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (line.rfind("level-name=", 0) == 0) {
                    std::string lv = line.substr(11);
                    while (!lv.empty() && std::isspace(static_cast<unsigned char>(lv.front()))) lv.erase(lv.begin());
                    while (!lv.empty() && std::isspace(static_cast<unsigned char>(lv.back()))) lv.pop_back();
                    if (!lv.empty() && lv.find("..") == std::string::npos) level_name = lv;
                    break;
                }
            }
        }
        scan_dir(game_dir / level_name / "datapacks", "datapacks", "server:" + level_name);
    }

    return out;
}

bool BlazeBackend::renameInstanceSnapshot(const QString& snapshotId, const QString& newLabel) {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return false;
    std::string err;
    if (!instances::SnapshotManager::RenameSnapshot(
            target.game_dir,
            snapshotId.trimmed().toStdString(),
            newLabel.trimmed().toStdString(),
            err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }
    refreshInstanceSnapshots();
    notice_banner_ = QString("Renamed snapshot to '%1'.").arg(newLabel.trimmed());
    error_banner_.clear();
    emit stateChanged();
    return true;
}

bool BlazeBackend::deleteInstanceSnapshot(const QString& snapshotId) {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return false;
    std::string err;
    if (!instances::SnapshotManager::DeleteSnapshot(
            target.game_dir,
            snapshotId.trimmed().toStdString(),
            err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }
    refreshInstanceSnapshots();
    notice_banner_ = QStringLiteral("Deleted snapshot and reclaimed unused blobs.");
    error_banner_.clear();
    emit stateChanged();
    return true;
}

QVariantMap BlazeBackend::computeSnapshotDiff(const QString& baseSnapshotId,
                                              const QString& targetSnapshotId) {
    QVariantMap out;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid || baseSnapshotId.trimmed().isEmpty()) {
        out["valid"] = false;
        return out;
    }

    instances::SnapshotDiffResult diff;
    std::string err;
    if (!instances::SnapshotManager::ComputeDiff(
            target.game_dir,
            baseSnapshotId.trimmed().toStdString(),
            targetSnapshotId.trimmed().toStdString(),
            target.runtime, target.ignore_patterns,
            diff, err)) {
        out["valid"] = false;
        out["error"] = QString::fromStdString(err);
        return out;
    }
    return SnapshotDiffToVariantMap(diff);
}

QVariantMap BlazeBackend::computeSnapshotCommitDiff(const QString& snapshotId) {
    QVariantMap out;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid || snapshotId.trimmed().isEmpty()) {
        out["valid"] = false;
        return out;
    }

    instances::SnapshotDiffResult diff;
    std::string err;
    if (!instances::SnapshotManager::ComputeCommitDiff(
            target.game_dir,
            snapshotId.trimmed().toStdString(),
            diff, err)) {
        out["valid"] = false;
        out["error"] = QString::fromStdString(err);
        return out;
    }
    return SnapshotDiffToVariantMap(diff);
}

QVariantMap BlazeBackend::computeSnapshotFileDiff(const QString& baseSnapshotId,
                                                  const QString& targetSnapshotId,
                                                  const QString& relPath) {
    QVariantMap out;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid || baseSnapshotId.trimmed().isEmpty() || relPath.trimmed().isEmpty()) {
        out["valid"] = false;
        return out;
    }

    instances::SideBySideFileDiff fdiff;
    std::string err;
    if (!instances::SnapshotManager::ComputeFileSideBySideDiff(
            target.game_dir,
            baseSnapshotId.trimmed().toStdString(),
            targetSnapshotId.trimmed().toStdString(),
            relPath.trimmed().toStdString(),
            fdiff, err)) {
        out["valid"] = false;
        out["error"] = QString::fromStdString(err);
        return out;
    }

    QVariantList rows;
    rows.reserve(static_cast<qsizetype>(fdiff.rows.size()));
    for (const auto& r : fdiff.rows) {
        QVariantMap rm;
        rm["changeId"] = r.change_id;
        rm["isChangeHead"] = r.is_change_head;
        rm["leftLine"] = r.left_line;
        rm["leftText"] = QString::fromStdString(r.left_text);
        rm["leftKind"] = QString::fromStdString(r.left_kind);
        rm["rightLine"] = r.right_line;
        rm["rightText"] = QString::fromStdString(r.right_text);
        rm["rightKind"] = QString::fromStdString(r.right_kind);
        rows.append(std::move(rm));
    }

    out["valid"] = true;
    out["relPath"] = QString::fromStdString(fdiff.rel_path);
    out["status"] = QString::fromStdString(fdiff.status);
    out["isBinary"] = fdiff.is_binary;
    out["truncated"] = fdiff.truncated;
    out["linesAdded"] = fdiff.lines_added;
    out["linesRemoved"] = fdiff.lines_removed;
    out["changeCount"] = fdiff.change_count;
    out["rows"] = rows;
    return out;
}

bool BlazeBackend::restoreSnapshotFile(const QString& snapshotId, const QString& relPath) {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return false;
    if (target.is_running) {
        error_banner_ = target.is_server
                            ? QStringLiteral("Stop this server before restoring config files.")
                            : QStringLiteral("Stop this instance before restoring config files.");
        emit stateChanged();
        return false;
    }
    std::string err;
    if (!instances::SnapshotManager::RestoreSingleFile(
            target.game_dir,
            snapshotId.trimmed().toStdString(),
            relPath.trimmed().toStdString(),
            err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }
    notice_banner_ = QString("Restored '%1' from snapshot.").arg(relPath.trimmed());
    error_banner_.clear();
    if (target.is_server) {
        refreshSelectedServerPlayers();
        emit serversChanged();
    }
    emit filesChanged();
    emit stateChanged();
    return true;
}

bool BlazeBackend::restoreSnapshotFileChanges(const QString& snapshotId,
                                              const QString& relPath,
                                              const QVariantList& changeIds) {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return false;
    if (target.is_running) {
        error_banner_ = target.is_server
                            ? QStringLiteral("Stop this server before restoring config options.")
                            : QStringLiteral("Stop this instance before restoring config options.");
        emit stateChanged();
        return false;
    }
    std::vector<int> ids;
    ids.reserve(static_cast<size_t>(changeIds.size()));
    for (const QVariant& v : changeIds) {
        bool ok = false;
        int id = v.toInt(&ok);
        if (ok && id >= 0) ids.push_back(id);
    }
    int applied = 0;
    std::string err;
    if (!instances::SnapshotManager::RestoreFileSelectedChanges(
            target.game_dir,
            snapshotId.trimmed().toStdString(),
            relPath.trimmed().toStdString(),
            ids, applied, err)) {
        error_banner_ = QString::fromStdString(err);
        emit stateChanged();
        return false;
    }
    notice_banner_ = QString("Reverted %1 selected config option%2 in '%3'.")
                         .arg(applied)
                         .arg(applied == 1 ? "" : "s")
                         .arg(relPath.trimmed());
    error_banner_.clear();
    if (target.is_server) {
        refreshSelectedServerPlayers();
        emit serversChanged();
    }
    emit filesChanged();
    emit stateChanged();
    return true;
}

void BlazeBackend::rollbackInstanceSnapshot(const QString& snapshotId,
                                            bool restoreMods,
                                            bool restoreConfigs,
                                            bool createRevertCommit) {
    if (snapshots_busy_) return;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return;
    if (target.is_running) {
        error_banner_ = target.is_server
                            ? QStringLiteral("Stop this server before rolling back a snapshot.")
                            : QStringLiteral("Stop this instance before rolling back a snapshot.");
        emit stateChanged();
        return;
    }
    if (!restoreMods && !restoreConfigs) return;

    const bool is_server = target.is_server;
    const std::string target_id = target.id;
    const instances::SnapshotRuntimeState cur_rt = target.runtime;
    const std::string ignore_pat = target.ignore_patterns;
    const std::string storage_mode = is_server
                                         ? instances_.Config().server_snapshot_storage_mode
                                         : instances_.Config().snapshot_storage_mode;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const auto game_dir = target.game_dir;
    const std::string sid = snapshotId.trimmed().toStdString();
    const bool backup_jars = target.backup_jars;
    const int max_auto = target.max_auto;

    if (snapshot_thread_.joinable()) snapshot_thread_.join();
    snapshots_busy_ = true;
    emit snapshotsChanged();

    snapshot_thread_ = std::thread([this, is_server, target_id, cur_rt, ignore_pat, storage_mode, cf_key, game_dir, sid,
                                    restoreMods, restoreConfigs, createRevertCommit, backup_jars, max_auto]() {
        instances::SnapshotRollbackResult res;
        std::string err;
        bool ok = instances::SnapshotManager::RollbackSnapshot(
            game_dir, cur_rt, sid, restoreMods, restoreConfigs,
            true, backup_jars, storage_mode, cf_key, max_auto, ignore_pat, res, err, createRevertCommit);

        auto list = instances::SnapshotManager::ListSnapshots(game_dir);
        std::string head_id = instances::SnapshotManager::GetHeadSnapshotId(game_dir);
        uint64_t bytes = instances::SnapshotManager::GetTotalStorageBytes(game_dir);
        auto journal = instances::SnapshotManager::GetPendingCheckoutJournal(game_dir);
        QVariantList qlist = SnapshotsToVariantList(list);
        QString qhead = QString::fromStdString(head_id);
        QString qbytes = bytes > 0 ? FormatBytesCompact(bytes) : QString();
        QVariantMap qjournal = CheckoutJournalToVariantMap(journal);

        QMetaObject::invokeMethod(this, [this, is_server, target_id, ok, res, err, qlist, qhead, qbytes, qjournal, restoreMods, restoreConfigs]() {
            snapshots_busy_ = false;
            bool runtime_updated = false;
            if (ok && restoreMods && res.has_restored_runtime) {
                if (!is_server) {
                    if (auto* target_inst = instances_.FindById(target_id)) {
                        if (!res.restored_runtime.mc_version.empty() && target_inst->mc_version != res.restored_runtime.mc_version) {
                            target_inst->mc_version = res.restored_runtime.mc_version;
                            runtime_updated = true;
                        }
                        if (!res.restored_runtime.loader.empty() && target_inst->loader != res.restored_runtime.loader) {
                            target_inst->loader = res.restored_runtime.loader;
                            runtime_updated = true;
                        }
                        if (target_inst->loader_version != res.restored_runtime.loader_version) {
                            target_inst->loader_version = res.restored_runtime.loader_version;
                            runtime_updated = true;
                        }
                        if (target_inst->extra_jvm_args != res.restored_runtime.extra_jvm_args) {
                            target_inst->extra_jvm_args = res.restored_runtime.extra_jvm_args;
                            runtime_updated = true;
                        }
                        if (runtime_updated) {
                            instances_.Save();
                        }
                    }
                } else {
                    if (auto* target_srv = servers_.FindById(target_id)) {
                        if (!res.restored_runtime.mc_version.empty() && target_srv->mc_version != res.restored_runtime.mc_version) {
                            target_srv->mc_version = res.restored_runtime.mc_version;
                            runtime_updated = true;
                        }
                        if (!res.restored_runtime.loader.empty() && target_srv->platform != res.restored_runtime.loader) {
                            target_srv->platform = res.restored_runtime.loader;
                            runtime_updated = true;
                        }
                        if (target_srv->loader_version != res.restored_runtime.loader_version) {
                            target_srv->loader_version = res.restored_runtime.loader_version;
                            runtime_updated = true;
                        }
                        if (target_srv->custom_jvm_args != res.restored_runtime.extra_jvm_args) {
                            target_srv->custom_jvm_args = res.restored_runtime.extra_jvm_args;
                            runtime_updated = true;
                        }
                        if (runtime_updated) {
                            servers_.Save();
                        }
                    }
                }
            }
            const auto cur = ResolveSnapshotTarget();
            if (cur.valid && cur.is_server == is_server && cur.id == target_id) {
                instance_snapshots_ = qlist;
                head_snapshot_id_ = qhead;
                instance_snapshots_storage_label_ = qbytes;
                pending_checkout_journal_ = qjournal;
                if (ok && !is_server) {
                    LoadTrackedContentFast();
                    emit contentChanged();
                    emit modsChanged();
                    emit filesChanged();
                }
            }
            if (is_server) {
                if (const auto* srv = servers_.SelectedServer(); srv && srv->id == target_id) {
                    server_snapshots_ = qlist;
                    server_snapshots_storage_label_ = qbytes;
                    if (ok) {
                        refreshSelectedServerContent();
                        refreshSelectedServerPlayers();
                    }
                }
                emit serverSnapshotsChanged();
                emit serversChanged();
            }
            if (ok) {
                QStringList parts;
                if (runtime_updated) {
                    parts << QString("runtime restored (%1 %2)")
                                 .arg(QString::fromStdString(res.restored_runtime.loader))
                                 .arg(QString::fromStdString(res.restored_runtime.mc_version));
                }
                if (restoreMods) {
                    parts << QString("%1 %2 restored")
                                 .arg(res.mods_restored)
                                 .arg(is_server ? "mod(s)/plugin(s)" : "mod(s)/pack(s)");
                    if (res.mods_redownloaded > 0) {
                        parts << QString("%1 re-downloaded").arg(res.mods_redownloaded);
                    }
                    if (res.mods_missing_jar > 0) {
                        parts << QString("%1 file(s) not backed up").arg(res.mods_missing_jar);
                    }
                }
                if (restoreConfigs) {
                    parts << QString("%1 config file(s) restored").arg(res.files_restored);
                }
                if (!res.revert_commit_id.empty()) {
                    parts << QStringLiteral("recorded as new commit");
                }
                notice_banner_ = QString("Rollback complete: %1.%2")
                                     .arg(parts.join(", "))
                                     .arg(res.safety_snapshot_id.empty() ? "" : " Uncommitted changes saved to a safety backup.");
                error_banner_.clear();
                if (is_server) AppendServerLog("[SNAPSHOT] " + notice_banner_.toStdString(), target_id);
                else AppendLog("[SNAPSHOT] " + notice_banner_.toStdString(), target_id);
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit snapshotsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::recoverPendingCheckout(bool resumeTarget) {
    if (snapshots_busy_) return;
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return;
    if (target.is_running) {
        error_banner_ = target.is_server
                            ? QStringLiteral("Stop this server before recovering an interrupted rollback.")
                            : QStringLiteral("Stop this instance before recovering an interrupted rollback.");
        emit stateChanged();
        return;
    }
    const auto game_dir = target.game_dir;
    const auto journal = instances::SnapshotManager::GetPendingCheckoutJournal(game_dir);
    if (!journal.active) {
        refreshInstanceSnapshots();
        return;
    }

    const std::string target_snap_id = resumeTarget ? journal.target_snapshot_id : journal.safety_snapshot_id;
    if (target_snap_id.empty()) {
        instances::SnapshotManager::ClearCheckoutJournal(game_dir);
        refreshInstanceSnapshots();
        return;
    }

    const bool restore_mods = resumeTarget ? journal.restore_mods : true;
    const bool restore_configs = resumeTarget ? journal.restore_configs : true;

    const bool is_server = target.is_server;
    const std::string target_id = target.id;
    const instances::SnapshotRuntimeState cur_rt = target.runtime;
    const std::string ignore_pat = target.ignore_patterns;
    const std::string storage_mode = is_server
                                         ? instances_.Config().server_snapshot_storage_mode
                                         : instances_.Config().snapshot_storage_mode;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();
    const bool backup_jars = target.backup_jars;
    const int max_auto = target.max_auto;

    if (snapshot_thread_.joinable()) snapshot_thread_.join();
    snapshots_busy_ = true;
    emit snapshotsChanged();

    snapshot_thread_ = std::thread([this, is_server, target_id, cur_rt, ignore_pat, storage_mode, cf_key, game_dir, target_snap_id,
                                    restore_mods, restore_configs, backup_jars, max_auto, resumeTarget]() {
        instances::SnapshotRollbackResult res;
        std::string err;
        // Never take another safety backup during crash recovery
        bool ok = instances::SnapshotManager::RollbackSnapshot(
            game_dir, cur_rt, target_snap_id, restore_mods, restore_configs,
            false, backup_jars, storage_mode, cf_key, max_auto, ignore_pat, res, err, false);

        auto list = instances::SnapshotManager::ListSnapshots(game_dir);
        std::string head_id = instances::SnapshotManager::GetHeadSnapshotId(game_dir);
        uint64_t bytes = instances::SnapshotManager::GetTotalStorageBytes(game_dir);
        auto j = instances::SnapshotManager::GetPendingCheckoutJournal(game_dir);
        QVariantList qlist = SnapshotsToVariantList(list);
        QString qhead = QString::fromStdString(head_id);
        QString qbytes = bytes > 0 ? FormatBytesCompact(bytes) : QString();
        QVariantMap qjournal = CheckoutJournalToVariantMap(j);

        QMetaObject::invokeMethod(this, [this, is_server, target_id, ok, res, err, qlist, qhead, qbytes, qjournal, restore_mods, resumeTarget]() {
            snapshots_busy_ = false;
            if (ok && restore_mods && res.has_restored_runtime) {
                if (!is_server) {
                    if (auto* target_inst = instances_.FindById(target_id)) {
                        if (!res.restored_runtime.mc_version.empty()) target_inst->mc_version = res.restored_runtime.mc_version;
                        if (!res.restored_runtime.loader.empty()) target_inst->loader = res.restored_runtime.loader;
                        target_inst->loader_version = res.restored_runtime.loader_version;
                        target_inst->extra_jvm_args = res.restored_runtime.extra_jvm_args;
                        instances_.Save();
                    }
                } else {
                    if (auto* target_srv = servers_.FindById(target_id)) {
                        if (!res.restored_runtime.mc_version.empty()) target_srv->mc_version = res.restored_runtime.mc_version;
                        if (!res.restored_runtime.loader.empty()) target_srv->platform = res.restored_runtime.loader;
                        target_srv->loader_version = res.restored_runtime.loader_version;
                        target_srv->custom_jvm_args = res.restored_runtime.extra_jvm_args;
                        servers_.Save();
                    }
                }
            }
            const auto cur = ResolveSnapshotTarget();
            if (cur.valid && cur.is_server == is_server && cur.id == target_id) {
                instance_snapshots_ = qlist;
                head_snapshot_id_ = qhead;
                instance_snapshots_storage_label_ = qbytes;
                pending_checkout_journal_ = qjournal;
                if (ok && !is_server) {
                    LoadTrackedContentFast();
                    emit contentChanged();
                    emit modsChanged();
                    emit filesChanged();
                }
            }
            if (is_server) {
                if (const auto* srv = servers_.SelectedServer(); srv && srv->id == target_id) {
                    server_snapshots_ = qlist;
                    server_snapshots_storage_label_ = qbytes;
                    if (ok) {
                        refreshSelectedServerContent();
                        refreshSelectedServerPlayers();
                    }
                }
                emit serverSnapshotsChanged();
                emit serversChanged();
            }
            if (ok) {
                notice_banner_ = resumeTarget
                                     ? QStringLiteral("Resumed and completed the interrupted rollback cleanly.")
                                     : QStringLiteral("Restored pre-rollback safety backup cleanly.");
                error_banner_.clear();
            } else {
                error_banner_ = QString::fromStdString(err);
            }
            emit snapshotsChanged();
            emit stateChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::dismissPendingCheckoutJournal() {
    const auto target = ResolveSnapshotTarget();
    if (!target.valid) return;
    instances::SnapshotManager::ClearCheckoutJournal(target.game_dir);
    refreshInstanceSnapshots();
}

// =============================================================================
// GitHub Remote Instance Sync (Device Flow Auth, Repo Creation, Push & Pull)
// =============================================================================
void BlazeBackend::startGithubDeviceLogin() {
    if (github_auth_busy_) return;
    if (github_auth_thread_.joinable()) github_auth_thread_.join();

    cancel_github_auth_.store(false);
    github_auth_busy_ = true;
    github_user_code_.clear();
    github_verification_url_ = QStringLiteral("https://github.com/login/device");
    github_auth_status_ = QStringLiteral("Requesting GitHub login code...");
    github_auth_error_.clear();
    emit githubSyncChanged();

    const std::string client_id = blaze::build_config::kDefaultGithubClientId;
    github_auth_thread_ = std::thread([this, client_id]() {
        instances::GitHubDeviceCode dc;
        std::string err;
        if (!instances::GitHubSyncManager::RequestDeviceCode(client_id, dc, err)) {
            QMetaObject::invokeMethod(this, [this, err]() {
                github_auth_busy_ = false;
                github_auth_status_.clear();
                github_auth_error_ = QString::fromStdString(err);
                emit githubSyncChanged();
            }, Qt::QueuedConnection);
            return;
        }

        proc::OpenUrlInBrowser(dc.verification_uri);
        QMetaObject::invokeMethod(this, [this, code = QString::fromStdString(dc.user_code), uri = QString::fromStdString(dc.verification_uri)]() {
            github_user_code_ = code;
            github_verification_url_ = uri;
            github_auth_status_ = QStringLiteral("Enter the code in your browser to authorize Blaze Launcher...");
            emit githubSyncChanged();
        }, Qt::QueuedConnection);

        int interval_sec = std::max(5, dc.interval);
        const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(std::min(900, dc.expires_in));
        std::string token;
        while (!cancel_github_auth_.load() && std::chrono::steady_clock::now() < deadline) {
            for (int i = 0; i < interval_sec * 10 && !cancel_github_auth_.load(); ++i) {
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            }
            if (cancel_github_auth_.load()) break;

            bool pending = false;
            bool slow_down = false;
            std::string poll_err;
            if (instances::GitHubSyncManager::PollDeviceToken(client_id, dc.device_code, token, pending, slow_down, poll_err)) {
                break;
            }
            if (pending) {
                if (slow_down) interval_sec += 5;
                continue;
            }
            QMetaObject::invokeMethod(this, [this, poll_err]() {
                github_auth_busy_ = false;
                github_auth_status_.clear();
                github_auth_error_ = QString::fromStdString(poll_err);
                emit githubSyncChanged();
            }, Qt::QueuedConnection);
            return;
        }

        if (cancel_github_auth_.load() || token.empty()) {
            QMetaObject::invokeMethod(this, [this]() {
                github_auth_busy_ = false;
                github_auth_status_.clear();
                github_user_code_.clear();
                if (!cancel_github_auth_.load()) {
                    github_auth_error_ = QStringLiteral("GitHub login timed out. Please try again.");
                }
                emit githubSyncChanged();
            }, Qt::QueuedConnection);
            return;
        }

        std::string uname, avatar, uerr;
        if (!instances::GitHubSyncManager::FetchAuthenticatedUser(token, uname, avatar, uerr)) {
            QMetaObject::invokeMethod(this, [this, uerr]() {
                github_auth_busy_ = false;
                github_auth_status_.clear();
                github_auth_error_ = QString::fromStdString(uerr);
                emit githubSyncChanged();
            }, Qt::QueuedConnection);
            return;
        }

        instances::GitHubAccount acc;
        acc.access_token = token;
        acc.username = uname;
        acc.avatar_url = avatar;
        instances::GitHubSyncManager::SaveAccount(acc);

        QMetaObject::invokeMethod(this, [this, acc]() {
            github_account_ = acc;
            github_auth_busy_ = false;
            github_user_code_.clear();
            github_auth_status_.clear();
            github_auth_error_.clear();
            notice_banner_ = QString("Signed in to GitHub as @%1.").arg(QString::fromStdString(acc.username));
            emit githubSyncChanged();
            emit stateChanged();
            CheckAllSyncOriginUpdatesAsync();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::cancelGithubDeviceLogin() {
    cancel_github_auth_.store(true);
    github_auth_busy_ = false;
    github_user_code_.clear();
    github_auth_status_.clear();
    github_auth_error_.clear();
    emit githubSyncChanged();
}

void BlazeBackend::signOutGithub() {
    cancel_github_auth_.store(true);
    instances::GitHubSyncManager::ClearAccount();
    github_account_ = {};
    github_user_code_.clear();
    github_auth_status_.clear();
    github_auth_error_.clear();
    notice_banner_ = QStringLiteral("Signed out of GitHub.");
    emit githubSyncChanged();
    emit stateChanged();
}

void BlazeBackend::createGithubSyncRepoAndSetOrigin(const QString& repoName, bool isPrivate) {
    if (sync_busy_) return;
    if (!github_account_.IsSignedIn()) {
        sync_error_ = QStringLiteral("Sign in with GitHub first to create a repository.");
        emit githubSyncChanged();
        return;
    }
    const auto* sel = instances_.SelectedInstance();
    if (!sel) return;
    if (sync_thread_.joinable()) sync_thread_.join();

    const std::string inst_id = sel->id;
    const std::string inst_name = sel->name;
    const std::string token = github_account_.access_token;
    const std::string rname = repoName.trimmed().toStdString();

    sync_busy_ = true;
    sync_error_.clear();
    sync_status_ = QStringLiteral("Creating GitHub repository...");
    emit githubSyncChanged();

    sync_thread_ = std::thread([this, inst_id, inst_name, token, rname, isPrivate]() {
        std::string html_url, def_branch, err;
        bool ok = instances::GitHubSyncManager::CreateRepository(
            token, rname, "Blaze Launcher sync origin for " + inst_name, isPrivate,
            html_url, def_branch, err);
        QMetaObject::invokeMethod(this, [this, inst_id, ok, html_url, def_branch, err]() {
            sync_busy_ = false;
            sync_status_.clear();
            if (ok) {
                if (auto* inst = instances_.FindById(inst_id)) {
                    inst->sync_origin_url = html_url;
                    inst->sync_origin_branch = def_branch.empty() ? "main" : def_branch;
                    inst->sync_mode = "full";
                    inst->sync_is_owner = true;
                    inst->sync_last_manifest_hash.clear();
                    instances_.Save();
                }
                local_sync_changes_by_id_[inst_id] = true;
                sync_error_.clear();
                notice_banner_ = QString("Created GitHub repo and set as origin: %1").arg(QString::fromStdString(html_url));
                emit stateChanged();
            } else {
                sync_error_ = QString::fromStdString(err);
            }
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::setSelectedInstanceSyncOrigin(const QString& originUrl, bool autoSync) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    std::string owner, repo, branch;
    if (!instances::GitHubSyncManager::ParseOriginUrl(originUrl.toStdString(), owner, repo, branch)) {
        sync_error_ = QStringLiteral("Enter a valid GitHub URL (e.g. https://github.com/user/repo or user/repo).");
        emit githubSyncChanged();
        return;
    }
    const std::string norm = instances::GitHubSyncManager::NormalizeOriginUrl(owner, repo);
    const bool url_changed = (inst->sync_origin_url != norm || inst->sync_origin_branch != branch);
    inst->sync_origin_url = norm;
    inst->sync_origin_branch = branch;
    inst->sync_auto_enabled = autoSync;
    if (url_changed) {
        inst->sync_last_manifest_hash.clear();
        sync_updates_.erase(inst->id);
        local_sync_changes_by_id_[inst->id] = true;
    }
    instances_.Save();
    sync_error_.clear();
    notice_banner_ = QString("Set sync origin for '%1' to %2.")
                         .arg(QString::fromStdString(inst->name))
                         .arg(QString::fromStdString(norm));
    emit stateChanged();
    emit githubSyncChanged();
    CheckAllSyncOriginUpdatesAsync();
}

void BlazeBackend::setSelectedInstanceSyncAuto(bool autoSync) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    inst->sync_auto_enabled = autoSync;
    instances_.Save();
    emit stateChanged();
    emit githubSyncChanged();
    if (autoSync && !inst->sync_origin_url.empty()) {
        CheckAllSyncOriginUpdatesAsync();
    }
}

void BlazeBackend::setSelectedInstanceSyncMode(const QString& syncMode) {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    const std::string mode = (syncMode.trimmed().compare(QStringLiteral("full"), Qt::CaseInsensitive) == 0)
                                 ? "full"
                                 : "server";
    if (inst->sync_mode == mode) return;
    inst->sync_mode = mode;
    instances_.Save();
    emit stateChanged();
    emit githubSyncChanged();
    if (!inst->sync_origin_url.empty()) {
        CheckAllSyncOriginUpdatesAsync();
    }
}

void BlazeBackend::disconnectSelectedInstanceSyncOrigin() {
    auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    inst->sync_origin_url.clear();
    inst->sync_origin_branch = "main";
    inst->sync_auto_enabled = false;
    inst->sync_mode = "server";
    inst->sync_is_owner = true;
    inst->sync_last_manifest_hash.clear();
    sync_updates_.erase(inst->id);
    local_sync_changes_by_id_.erase(inst->id);
    instances_.Save();
    sync_error_.clear();
    notice_banner_ = QString("Disconnected sync origin from '%1'.").arg(QString::fromStdString(inst->name));
    emit stateChanged();
    emit githubSyncChanged();
}

void BlazeBackend::analyzeSelectedInstanceForSync() {
    if (sync_analyze_busy_) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    if (sync_analyze_thread_.joinable()) sync_analyze_thread_.join();

    const auto game_dir = instances_.InstanceGameDir(*inst);
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    sync_analyze_busy_ = true;
    sync_mod_candidates_.clear();
    sync_config_candidates_.clear();
    raw_sync_mod_candidates_.clear();
    sync_error_.clear();
    emit githubSyncChanged();

    sync_analyze_thread_ = std::thread([this, game_dir, cf_key]() {
        std::vector<instances::SyncModCandidate> mods_c;
        std::vector<instances::SyncConfigCandidate> cfgs_c;
        instances::GitHubSyncManager::AnalyzeInstanceForSync(game_dir, cf_key, mods_c, cfgs_c);

        QVariantList qmods;
        qmods.reserve(static_cast<qsizetype>(mods_c.size()));
        for (const auto& m : mods_c) {
            QVariantMap mm;
            mm["fileName"] = QString::fromStdString(m.file_name);
            mm["displayName"] = QString::fromStdString(m.display_name);
            mm["modId"] = QString::fromStdString(m.mod_id);
            mm["category"] = QString::fromStdString(m.category);
            mm["include"] = m.include;
            mm["reason"] = QString::fromStdString(m.reason);
            mm["downloadable"] = (m.category != "unresolvable");
            qmods.append(std::move(mm));
        }

        QVariantList qcfgs;
        qcfgs.reserve(static_cast<qsizetype>(cfgs_c.size()));
        for (const auto& c : cfgs_c) {
            QVariantMap cm;
            cm["relPath"] = QString::fromStdString(c.rel_path);
            cm["category"] = QString::fromStdString(c.category);
            cm["include"] = c.include;
            cm["reason"] = QString::fromStdString(c.reason);
            cm["sizeLabel"] = FormatBytesCompact(c.size_bytes);
            qcfgs.append(std::move(cm));
        }

        QMetaObject::invokeMethod(this, [this, mods_c = std::move(mods_c), qmods = std::move(qmods), qcfgs = std::move(qcfgs)]() mutable {
            raw_sync_mod_candidates_ = std::move(mods_c);
            sync_mod_candidates_ = std::move(qmods);
            sync_config_candidates_ = std::move(qcfgs);
            sync_analyze_busy_ = false;
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::pushSelectedInstanceToOrigin(const QString& commitMessage,
                                                const QStringList& includedModFiles,
                                                const QStringList& includedConfigPaths,
                                                bool includeFullShare) {
    if (sync_busy_) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    if (!github_account_.IsSignedIn()) {
        sync_error_ = QStringLiteral("Sign in with GitHub first before uploading.");
        emit githubSyncChanged();
        return;
    }
    if (inst->sync_origin_url.empty()) {
        sync_error_ = QStringLiteral("Set a GitHub origin repository first.");
        emit githubSyncChanged();
        return;
    }
    if (!inst->sync_is_owner) {
        sync_error_ = QStringLiteral("Imported instances cannot upload updates to origin.");
        emit githubSyncChanged();
        return;
    }
    {
        std::string owner, repo, br;
        if (!instances::GitHubSyncManager::ParseOriginUrl(inst->sync_origin_url, owner, repo, br) ||
            ToLowerAscii(owner) != ToLowerAscii(github_account_.username)) {
            sync_error_ = QString("Only the repository owner (@%1) can upload updates to this origin.")
                              .arg(QString::fromStdString(owner));
            emit githubSyncChanged();
            return;
        }
    }
    if (sync_thread_.joinable()) sync_thread_.join();

    std::unordered_set<std::string> wanted_mods;
    for (const QString& f : includedModFiles) {
        std::string low = ToLowerAscii(f.trimmed().toStdString());
        if (!low.empty()) wanted_mods.insert(std::move(low));
    }
    std::vector<instances::SyncModCandidate> sel_mods;
    for (const auto& cand : raw_sync_mod_candidates_) {
        if (wanted_mods.count(ToLowerAscii(cand.file_name)) > 0) {
            sel_mods.push_back(cand);
        }
    }
    std::vector<std::string> sel_cfgs;
    for (const QString& cp : includedConfigPaths) {
        std::string s = cp.trimmed().toStdString();
        if (!s.empty()) sel_cfgs.push_back(std::move(s));
    }

    const instances::Instance inst_copy = *inst;
    const auto game_dir = instances_.InstanceGameDir(*inst);
    const std::string token = github_account_.access_token;
    const std::string msg = commitMessage.trimmed().toStdString();
    const auto all_mods_copy = raw_sync_mod_candidates_;

    sync_busy_ = true;
    sync_error_.clear();
    sync_status_ = QStringLiteral("Uploading sync manifest & configs to GitHub...");
    emit githubSyncChanged();

    sync_thread_ = std::thread([this, inst_copy, game_dir, token, msg, includeFullShare, sel_mods = std::move(sel_mods), sel_cfgs = std::move(sel_cfgs), all_mods_copy = std::move(all_mods_copy)]() mutable {
        auto res = instances::GitHubSyncManager::PushToOrigin(
            inst_copy, game_dir, token, inst_copy.sync_origin_url, inst_copy.sync_origin_branch,
            msg, sel_mods, sel_cfgs, includeFullShare, all_mods_copy,
            [this](const std::string& st, int /*pct*/) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst]() {
                    sync_status_ = qst;
                    emit githubSyncChanged();
                }, Qt::QueuedConnection);
            });

        QMetaObject::invokeMethod(this, [this, iid = inst_copy.id, iname = inst_copy.name, includeFullShare, res = std::move(res)]() {
            sync_busy_ = false;
            sync_status_.clear();
            if (res.ok) {
                if (auto* inst = instances_.FindById(iid)) {
                    inst->sync_last_manifest_hash = res.manifest_hash;
                    instances_.Save();
                }
                sync_updates_.erase(iid);
                local_sync_changes_by_id_[iid] = false;
                sync_error_.clear();
                notice_banner_ = includeFullShare
                                     ? QString("Published '%1' to GitHub (Sync: %2 mods, %3 configs | Full Share: %4 mods, %5 packs).")
                                           .arg(QString::fromStdString(iname))
                                           .arg(res.mods_published)
                                           .arg(res.configs_published)
                                           .arg(res.share_mods_published)
                                           .arg(res.share_packs_published)
                                     : QString("Published '%1' to GitHub (%2 mods, %3 gameplay configs).")
                                           .arg(QString::fromStdString(iname))
                                           .arg(res.mods_published)
                                           .arg(res.configs_published);
                AppendLog("[SYNC] Published '" + iname + "' to GitHub (" + std::to_string(res.mods_published) +
                          " sync mods, " + std::to_string(res.configs_published) + " gameplay configs).", iid);
                emit stateChanged();
            } else {
                sync_error_ = QString::fromStdString(res.error);
                error_banner_ = sync_error_;
                emit stateChanged();
            }
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

bool BlazeBackend::selectedCanUploadToOrigin() const {
    const auto* s = instances_.SelectedInstance();
    if (!s || s->sync_origin_url.empty()) return false;
    if (!s->sync_is_owner) return false;
    if (!github_account_.IsSignedIn()) return false;
    std::string owner, repo, br;
    if (!instances::GitHubSyncManager::ParseOriginUrl(s->sync_origin_url, owner, repo, br)) {
        return false;
    }
    return !owner.empty() && ToLowerAscii(owner) == ToLowerAscii(github_account_.username);
}

bool BlazeBackend::selectedHasLocalSyncChanges() const {
    if (!selectedCanUploadToOrigin()) return false;
    const auto* s = instances_.SelectedInstance();
    if (!s || s->sync_origin_url.empty()) return false;
    if (auto it = local_sync_changes_by_id_.find(s->id); it != local_sync_changes_by_id_.end()) {
        return it->second;
    }
    return s->sync_last_manifest_hash.empty();
}

void BlazeBackend::previewSelectedInstancePull(const QString& syncMode) {
    if (sync_pull_preview_busy_) return;
    const auto* inst = instances_.SelectedInstance();
    if (!inst) return;
    if (inst->sync_origin_url.empty()) {
        sync_pull_preview_.clear();
        sync_pull_preview_error_ = QStringLiteral("No GitHub origin is configured for this instance.");
        emit githubSyncChanged();
        return;
    }
    if (sync_pull_preview_thread_.joinable()) sync_pull_preview_thread_.join();

    std::string eff_mode = inst->sync_mode == "full" ? "full" : "server";
    if (!syncMode.trimmed().isEmpty()) {
        eff_mode = (syncMode.trimmed().compare(QStringLiteral("full"), Qt::CaseInsensitive) == 0) ? "full" : "server";
    }
    const bool full_mode = (eff_mode == "full");

    const auto game_dir = instances_.InstanceGameDir(*inst);
    const std::string origin_url = inst->sync_origin_url;
    const std::string branch = inst->sync_origin_branch;
    const std::string token = github_account_.access_token;

    sync_pull_preview_busy_ = true;
    sync_pull_preview_.clear();
    sync_pull_preview_error_.clear();
    emit githubSyncChanged();

    sync_pull_preview_thread_ = std::thread([this, game_dir, origin_url, branch, token, full_mode, eff_mode]() {
        auto pv = instances::GitHubSyncManager::PreviewPullFromOrigin(game_dir, origin_url, branch, token, full_mode);
        QMetaObject::invokeMethod(this, [this, pv = std::move(pv), eff_mode]() {
            sync_pull_preview_busy_ = false;
            if (pv.ok) {
                QVariantMap m;
                m["hasFullManifest"] = pv.has_full_manifest;
                m["syncMode"] = QString::fromStdString(eff_mode);
                m["commitMessage"] = QString::fromStdString(pv.commit_message);
                m["modsToAdd"] = pv.mods_to_add;
                m["modsToRemove"] = pv.mods_to_remove;
                m["resourcepacksToAdd"] = pv.resourcepacks_to_add;
                m["shaderpacksToAdd"] = pv.shaderpacks_to_add;
                QVariantList cfgs;
                cfgs.reserve(static_cast<qsizetype>(pv.changed_configs.size()));
                for (const auto& c : pv.changed_configs) {
                    QVariantMap cm;
                    cm["relPath"] = QString::fromStdString(c.rel_path);
                    cm["repoPath"] = QString::fromStdString(c.repo_path);
                    cm["existsLocally"] = c.exists_locally;
                    cm["category"] = QString::fromStdString(c.category);
                    cfgs.append(std::move(cm));
                }
                m["changedConfigs"] = std::move(cfgs);
                sync_pull_preview_ = std::move(m);
                sync_pull_preview_error_.clear();
            } else {
                sync_pull_preview_.clear();
                sync_pull_preview_error_ = QString::fromStdString(pv.error);
            }
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::pullInstanceFromOrigin(const QString& instanceId) {
    pullInstanceFromOriginWithConfigs(instanceId, QStringList(), QString());
}

void BlazeBackend::pullInstanceFromOriginWithConfigs(const QString& instanceId,
                                                     const QStringList& overrideConfigPaths,
                                                     const QString& syncMode) {
    if (sync_busy_) return;
    const std::string target_id = instanceId.trimmed().isEmpty()
                                      ? instances_.SelectedInstanceId()
                                      : instanceId.trimmed().toStdString();
    auto* inst = instances_.FindById(target_id);
    if (!inst) return;
    if (inst->sync_origin_url.empty()) {
        sync_error_ = QStringLiteral("No GitHub origin is configured for this instance.");
        emit githubSyncChanged();
        return;
    }
    if (IsInstanceRunning(inst->id)) {
        error_banner_ = QStringLiteral("Close Minecraft before syncing this instance from origin.");
        emit stateChanged();
        return;
    }
    if (sync_thread_.joinable()) sync_thread_.join();

    // Persist chosen sync mode so Auto-Sync follows the same mode
    std::string eff_mode = (inst->sync_mode == "full") ? "full" : "server";
    if (!syncMode.trimmed().isEmpty()) {
        eff_mode = (syncMode.trimmed().compare(QStringLiteral("full"), Qt::CaseInsensitive) == 0) ? "full" : "server";
        if (inst->sync_mode != eff_mode) {
            inst->sync_mode = eff_mode;
            instances_.Save();
        }
    }
    const bool full_mode = (eff_mode == "full");

    // Automatic local snapshot before modifying any files
    TryAutoSnapshot(*inst, "Auto-Snapshot before Origin Sync", "auto_update");

    std::set<std::string> override_set;
    for (const QString& cp : overrideConfigPaths) {
        std::string s = cp.trimmed().toStdString();
        if (!s.empty()) override_set.insert(std::move(s));
    }

    const instances::Instance inst_copy = *inst;
    const auto game_dir = instances_.InstanceGameDir(*inst);
    const std::string token = github_account_.access_token;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    cancel_sync_.store(false);
    sync_busy_ = true;
    sync_error_.clear();
    sync_status_ = full_mode
                       ? QStringLiteral("Syncing full instance update from GitHub...")
                       : QStringLiteral("Syncing server-required mods from GitHub...");
    emit githubSyncChanged();

    sync_thread_ = std::thread([this, inst_copy, game_dir, token, cf_key, override_set = std::move(override_set), full_mode]() {
        auto res = instances::GitHubSyncManager::PullFromOrigin(
            inst_copy, game_dir, inst_copy.sync_origin_url, inst_copy.sync_origin_branch,
            token, cf_key, cancel_sync_,
            [this](const std::string& st, int /*pct*/) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst]() {
                    sync_status_ = qst;
                    emit githubSyncChanged();
                }, Qt::QueuedConnection);
            },
            override_set,
            false,
            full_mode);

        QMetaObject::invokeMethod(this, [this, iid = inst_copy.id, iname = inst_copy.name, res = std::move(res)]() {
            sync_busy_ = false;
            sync_status_.clear();
            if (res.ok) {
                if (auto* inst = instances_.FindById(iid)) {
                    inst->sync_last_manifest_hash = res.manifest_hash;
                    instances_.Save();
                }
                sync_updates_.erase(iid);
                local_sync_changes_by_id_[iid] = false;
                sync_error_.clear();
                QStringList parts;
                if (res.mods_added_or_updated > 0) parts << QString("+%1 mods").arg(res.mods_added_or_updated);
                if (res.mods_removed > 0) parts << QString("-%1 removed").arg(res.mods_removed);
                if (res.resourcepacks_added > 0) parts << QString("+%1 resource packs").arg(res.resourcepacks_added);
                if (res.shaderpacks_added > 0) parts << QString("+%1 shaders").arg(res.shaderpacks_added);
                if (res.configs_updated > 0) parts << QString("%1 configs applied").arg(res.configs_updated);
                const QString summary = parts.isEmpty() ? QStringLiteral("already up to date") : parts.join(", ");
                notice_banner_ = QString("Synced '%1' from origin (%2).")
                                     .arg(QString::fromStdString(iname))
                                     .arg(summary);
                AppendLog("[SYNC] Synced '" + iname + "' from origin (" + summary.toStdString() + ").", iid);
                if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == iid) {
                    LoadTrackedContentFast();
                    emit contentChanged();
                    emit modsChanged();
                    emit filesChanged();
                }
                AutoSyncLinkedServersForInstance(iid);
                emit stateChanged();
            } else {
                sync_error_ = QString::fromStdString(res.error);
                error_banner_ = sync_error_;
                emit stateChanged();
            }
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::checkAllSyncOriginUpdates() {
    CheckAllSyncOriginUpdatesAsync();
}

void BlazeBackend::refreshSelectedInstanceSyncStatus() {
    const auto* inst = instances_.SelectedInstance();
    if (!inst || inst->sync_origin_url.empty() || !selectedCanUploadToOrigin()) {
        emit githubSyncChanged();
        return;
    }
    if (sync_local_check_busy_) return;
    if (sync_local_check_thread_.joinable()) sync_local_check_thread_.join();

    const std::string iid = inst->id;
    const auto game_dir = instances_.InstanceGameDir(*inst);
    const std::string last_hash = inst->sync_last_manifest_hash;
    sync_local_check_busy_ = true;

    sync_local_check_thread_ = std::thread([this, iid, game_dir, last_hash]() {
        const bool has_changes = instances::GitHubSyncManager::HasLocalChangesSinceLastSync(game_dir, last_hash);
        QMetaObject::invokeMethod(this, [this, iid, has_changes]() {
            sync_local_check_busy_ = false;
            local_sync_changes_by_id_[iid] = has_changes;
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::clearGithubImportPreview() {
    github_import_preview_.clear();
    github_import_preview_error_.clear();
    github_import_preview_busy_ = false;
    emit githubSyncChanged();
}

void BlazeBackend::previewGithubOriginForImport(const QString& originUrl) {
    if (github_import_preview_busy_) return;
    if (sync_preview_thread_.joinable()) sync_preview_thread_.join();

    const std::string url = originUrl.trimmed().toStdString();
    if (url.empty()) {
        github_import_preview_.clear();
        github_import_preview_error_ = QStringLiteral("Enter a GitHub repository URL or owner/repo.");
        emit githubSyncChanged();
        return;
    }

    const std::string token = github_account_.access_token;
    github_import_preview_busy_ = true;
    github_import_preview_.clear();
    github_import_preview_error_.clear();
    emit githubSyncChanged();

    sync_preview_thread_ = std::thread([this, url, token]() {
        auto pv = instances::GitHubSyncManager::PreviewOriginForImport(url, token);
        QMetaObject::invokeMethod(this, [this, pv = std::move(pv)]() {
            github_import_preview_busy_ = false;
            if (pv.ok) {
                QVariantMap m;
                m["originUrl"] = QString::fromStdString(pv.origin_url);
                m["branch"] = QString::fromStdString(pv.branch);
                m["instanceName"] = QString::fromStdString(pv.instance_name);
                m["mcVersion"] = QString::fromStdString(pv.mc_version);
                m["loader"] = QString::fromStdString(pv.loader);
                m["loaderVersion"] = QString::fromStdString(pv.loader_version);
                m["message"] = QString::fromStdString(pv.message);
                m["hasFullManifest"] = pv.has_full_manifest;
                m["hasSyncManifest"] = pv.has_sync_manifest;
                m["fullModCount"] = pv.full_mod_count;
                m["resourcepackCount"] = pv.resourcepack_count;
                m["shaderpackCount"] = pv.shaderpack_count;
                m["fullConfigCount"] = pv.full_config_count;
                m["syncModCount"] = pv.sync_mod_count;
                m["syncConfigCount"] = pv.sync_config_count;
                github_import_preview_ = std::move(m);
                github_import_preview_error_.clear();
            } else {
                github_import_preview_.clear();
                github_import_preview_error_ = QString::fromStdString(pv.error);
            }
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::createInstanceFromGithubOrigin(const QString& originUrl,
                                                  const QString& branch,
                                                  const QString& instanceName,
                                                  const QString& mcVersion,
                                                  const QString& loader,
                                                  const QString& loaderVersion,
                                                  int ramMb,
                                                  const QString& group,
                                                  bool useFullManifest,
                                                  bool autoSync) {
    if (sync_busy_ || mods_busy_) return;
    std::string owner, repo, parsed_br;
    if (!instances::GitHubSyncManager::ParseOriginUrl(originUrl.toStdString(), owner, repo, parsed_br)) {
        error_banner_ = QStringLiteral("Invalid GitHub repository URL.");
        emit stateChanged();
        return;
    }
    const std::string norm_url = instances::GitHubSyncManager::NormalizeOriginUrl(owner, repo);
    const std::string eff_branch = branch.trimmed().isEmpty() ? parsed_br : branch.trimmed().toStdString();
    const std::string name_s = instanceName.trimmed().isEmpty() ? repo : instanceName.trimmed().toStdString();
    const std::string mc_s = mcVersion.trimmed().isEmpty() ? "1.21.4" : mcVersion.trimmed().toStdString();
    const std::string ldr_s = loader.trimmed().isEmpty() ? "Vanilla" : loader.trimmed().toStdString();
    const std::string lver_s = loaderVersion.trimmed().toStdString();
    const std::string grp_s = group.trimmed().toStdString();

    auto& created = instances_.CreateInstance(name_s, mc_s, std::clamp(ramMb, 1024, 32768), ldr_s, lver_s, grp_s);
    created.sync_origin_url = norm_url;
    created.sync_origin_branch = eff_branch;
    created.sync_auto_enabled = autoSync;
    created.sync_mode = useFullManifest ? "full" : "server";
    created.sync_is_owner = false;
    instances_.SetSelectedInstanceId(created.id);
    instances_.Save();

    const instances::Instance inst_copy = created;
    const auto game_dir = instances_.InstanceGameDir(created);
    const std::string token = github_account_.access_token;
    const std::string cf_key = instances_.Config().EffectiveCfApiKey();

    if (sync_thread_.joinable()) sync_thread_.join();
    cancel_sync_.store(false);
    sync_busy_ = true;
    mods_busy_ = true;
    download_active_ = true;
    mods_progress_ = 5;
    mods_activity_title_ = QString::fromStdString("Importing " + inst_copy.name);
    mods_status_ = QStringLiteral("Downloading instance from GitHub...");
    sync_status_ = mods_status_;
    sync_error_.clear();
    emit stateChanged();
    emit modsChanged();
    emit githubSyncChanged();

    sync_thread_ = std::thread([this, inst_copy, game_dir, norm_url, eff_branch, useFullManifest, token, cf_key]() {
        auto res = instances::GitHubSyncManager::ImportNewInstanceFromOrigin(
            inst_copy, game_dir, norm_url, eff_branch, useFullManifest, token, cf_key, cancel_sync_,
            [this](const std::string& st, int pct) {
                QString qst = QString::fromStdString(st);
                QMetaObject::invokeMethod(this, [this, qst, pct]() {
                    mods_status_ = qst;
                    sync_status_ = qst;
                    mods_progress_ = std::clamp(pct, 0, 100);
                    emit modsChanged();
                    emit githubSyncChanged();
                }, Qt::QueuedConnection);
            });

        QMetaObject::invokeMethod(this, [this, iid = inst_copy.id, iname = inst_copy.name, res = std::move(res)]() {
            sync_busy_ = false;
            mods_busy_ = false;
            download_active_ = false;
            mods_progress_ = 0;
            mods_activity_title_.clear();
            mods_status_.clear();
            sync_status_.clear();

            if (res.ok) {
                if (auto* inst = instances_.FindById(iid)) {
                    inst->sync_last_manifest_hash = res.sync_manifest_hash;
                    instances_.Save();
                }
                sync_updates_.erase(iid);
                local_sync_changes_by_id_[iid] = false;
                notice_banner_ = QString("Imported '%1' from GitHub (%2 mods, %3 resource packs, %4 shaders, %5 configs).")
                                     .arg(QString::fromStdString(iname))
                                     .arg(res.mods_installed)
                                     .arg(res.resourcepacks_installed)
                                     .arg(res.shaderpacks_installed)
                                     .arg(res.configs_installed);
                AppendLog("[SYNC] Imported new instance '" + iname + "' from GitHub (" +
                          std::to_string(res.mods_installed) + " mods, " +
                          std::to_string(res.resourcepacks_installed) + " resource packs, " +
                          std::to_string(res.shaderpacks_installed) + " shaders, " +
                          std::to_string(res.configs_installed) + " configs).", iid);
                if (const auto* cur = instances_.SelectedInstance(); cur && cur->id == iid) {
                    LoadTrackedContentFast();
                    SyncInstalledContentAsync();
                    emit contentChanged();
                    emit filesChanged();
                }
            } else {
                sync_error_ = QString::fromStdString(res.error);
                error_banner_ = sync_error_;
            }
            emit modsChanged();
            emit stateChanged();
            emit githubSyncChanged();
        }, Qt::QueuedConnection);
    });
}

void BlazeBackend::CheckAllSyncOriginUpdatesAsync() {
    struct SyncTarget {
        std::string inst_id;
        std::string origin_url;
        std::string branch;
        std::string local_hash;
        bool auto_sync = false;
        bool full_mode = false;
    };
    std::vector<SyncTarget> targets;
    for (const auto& inst : instances_.Instances()) {
        if (!inst.sync_origin_url.empty()) {
            targets.push_back({inst.id, inst.sync_origin_url, inst.sync_origin_branch,
                               inst.sync_last_manifest_hash, inst.sync_auto_enabled,
                               inst.sync_mode == "full"});
        }
    }
    if (targets.empty()) return;

    if (sync_update_check_thread_.joinable()) sync_update_check_thread_.join();
    const std::string token = github_account_.access_token;

    sync_update_check_thread_ = std::thread([this, token, targets = std::move(targets)]() {
        std::unordered_map<std::string, SyncUpdateInfo> found;
        std::string first_auto_sync_id;
        for (const auto& t : targets) {
            auto chk = instances::GitHubSyncManager::CheckOriginUpdate(
                t.origin_url, t.branch, t.local_hash, token, t.full_mode);
            if (chk.ok && chk.has_manifest && chk.has_update) {
                SyncUpdateInfo info;
                info.has_update = true;
                info.message = chk.message;
                info.manifest_hash = chk.manifest_hash;
                found[t.inst_id] = std::move(info);
                if (t.auto_sync && first_auto_sync_id.empty()) {
                    first_auto_sync_id = t.inst_id;
                }
            }
        }

        QMetaObject::invokeMethod(this, [this, found = std::move(found), first_auto_sync_id]() mutable {
            sync_updates_ = std::move(found);
            emit stateChanged();
            emit githubSyncChanged();
            if (!first_auto_sync_id.empty() && !sync_busy_ && !IsInstanceRunning(first_auto_sync_id)) {
                pullInstanceFromOrigin(QString::fromStdString(first_auto_sync_id));
            }
        }, Qt::QueuedConnection);
    });
}

// ============================================================================
// BLAZE BAR OVERLAY & STREAMER PRIVACY MODE
// ============================================================================

void BlazeBackend::SetGlobalHotkeyFilter(GlobalHotkeyFilter* filter) {
    hotkey_filter_ = filter;
    if (hotkey_filter_) {
        hotkey_filter_->SetCallbacks(
            [this]() { toggleBlazeBar(); },
            [this]() { togglePrivacyMode(); });
    }
}

void BlazeBackend::SetOverlayWindow(QWindow* win) {
    overlay_window_ = win;
    if (overlay_window_) {
        overlay_window_->setTransientParent(nullptr);
        connect(overlay_window_, &QWindow::activeChanged, this, [this]() {
            if (!blaze_bar_visible_ || bar_closing_ || !overlay_window_ || overlay_window_->isActive()) {
                return;
            }
            // Ignore transient focus transitions during slide-in
            const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - bar_opened_at_).count();
            if (elapsed_ms < 450) {
                return;
            }
            QTimer::singleShot(120, this, [this]() {
                if (blaze_bar_visible_ && !bar_closing_ && overlay_window_ && !overlay_window_->isActive()) {
                    HideBlazeBarInternal(false);
                }
            });
        });
    }
}

void BlazeBackend::UpdateBlazeBarGeometryAndScrim(uintptr_t target_hwnd) {
    int mon_px_x = 0, mon_px_y = 0, mon_px_w = 1920, mon_px_h = 1080;
    const bool got_mon = GlobalHotkeyFilter::GetMonitorRectForWindow(
        target_hwnd, mon_px_x, mon_px_y, mon_px_w, mon_px_h);

    QScreen* matched_screen = QGuiApplication::primaryScreen();
    if (got_mon) {
        const double mon_cx = mon_px_x + mon_px_w * 0.5;
        const double mon_cy = mon_px_y + mon_px_h * 0.5;
        double best_dist = 1e18;
        for (QScreen* scr : QGuiApplication::screens()) {
            if (!scr) continue;
            const QRect g = scr->geometry();
            const double dpr = scr->devicePixelRatio() > 0.0 ? scr->devicePixelRatio() : 1.0;
            const double cx = (g.x() + g.width() * 0.5) * dpr;
            const double cy = (g.y() + g.height() * 0.5) * dpr;
            const double dx = cx - mon_cx;
            const double dy = cy - mon_cy;
            const double dist = dx * dx + dy * dy;
            if (dist < best_dist) {
                best_dist = dist;
                matched_screen = scr;
            }
        }
    }

    const QRect log_geom = matched_screen ? matched_screen->geometry() : QRect(0, 0, 1920, 1080);
    const double dpr = (matched_screen && matched_screen->devicePixelRatio() > 0.0)
                           ? matched_screen->devicePixelRatio()
                           : 1.0;
    const bool dock_left = (instances_.Config().blaze_bar_edge == "left");
    const int drawer_log_w = std::clamp(504, 340, std::max(340, log_geom.width() - 80));

    blaze_bar_w_ = drawer_log_w;
    blaze_bar_h_ = log_geom.height();
    blaze_bar_x_ = dock_left ? log_geom.x() : (log_geom.x() + log_geom.width() - drawer_log_w);
    blaze_bar_hidden_log_x_ = dock_left ? (log_geom.x() - drawer_log_w) : (log_geom.x() + log_geom.width());
    blaze_bar_y_ = log_geom.y();

    const int drawer_px_w = std::clamp(
        static_cast<int>(std::lround(drawer_log_w * dpr)),
        200,
        std::max(200, mon_px_w - 80));
    bar_px_target_x_ = dock_left ? mon_px_x : (mon_px_x + mon_px_w - drawer_px_w);
    bar_px_hidden_x_ = dock_left ? (mon_px_x - drawer_px_w) : (mon_px_x + mon_px_w);
    bar_px_y_ = mon_px_y;

    // Dim scrim spans full monitor right behind BlazeBarWindow so sliding over it has zero seam
    scrim_px_x_ = mon_px_x;
    scrim_px_y_ = mon_px_y;
    scrim_px_w_ = mon_px_w;
    scrim_px_h_ = mon_px_h;

    if (overlay_window_ && matched_screen) {
        overlay_window_->setScreen(matched_screen);
    }
}

void BlazeBackend::ApplyGlobalHotkeys() {
    if (!hotkey_filter_) return;
    hotkey_filter_->UnregisterAll();
    auto& cfg = instances_.Config();
    if (!cfg.blaze_bar_enabled) {
        emit blazeBarChanged();
        return;
    }
    std::string norm_bar;
    if (hotkey_filter_->RegisterBlazeBarHotkey(cfg.blaze_bar_hotkey, norm_bar) && !norm_bar.empty()) {
        cfg.blaze_bar_hotkey = norm_bar;
    }
    std::string norm_priv;
    if (hotkey_filter_->RegisterPrivacyHotkey(cfg.privacy_hotkey, norm_priv) && !norm_priv.empty()) {
        cfg.privacy_hotkey = norm_priv;
    }
    emit blazeBarChanged();
}

void BlazeBackend::setBlazeBarActiveTab(const QString& tab) {
    const QString clean = tab.trimmed().toLower();
    if (clean.isEmpty() || blaze_bar_active_tab_ == clean) return;
    blaze_bar_active_tab_ = clean;
    emit blazeBarChanged();
}

QVariantMap BlazeBackend::activeBarInstance() const {
    QVariantMap m;
    const instances::Instance* target = nullptr;
    bool running = false;

    // Prefer the running Minecraft instance that triggered Blaze Bar, then any running instance
    if (!active_bar_instance_id_.empty()) {
        auto it = running_processes_.find(active_bar_instance_id_);
        if (it != running_processes_.end() && it->second && it->second->IsRunning()) {
            if (const auto* inst = instances_.FindById(active_bar_instance_id_)) {
                target = inst;
                running = true;
            }
        }
    }
    if (!target) {
        for (const auto& [iid, proc] : running_processes_) {
            if (proc && proc->IsRunning()) {
                if (const auto* inst = instances_.FindById(iid)) {
                    target = inst;
                    running = true;
                    break;
                }
            }
        }
    }
    if (!target) {
        target = instances_.SelectedInstance();
        if (target) running = IsInstanceRunning(target->id);
    }
    if (!target) {
        m["valid"] = false;
        m["isRunning"] = false;
        return m;
    }

    const auto game_dir = instances_.InstanceGameDir(*target);
    std::error_code ec;
    int mod_count = 0;
    const auto mods_dir = game_dir / "mods";
    if (std::filesystem::exists(mods_dir, ec) && std::filesystem::is_directory(mods_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            const std::string low = ToLowerAscii(entry.path().filename().string());
            if (low.size() >= 4 && low.compare(low.size() - 4, 4, ".jar") == 0) {
                ++mod_count;
            }
        }
    }

    m["valid"] = true;
    m["id"] = QString::fromStdString(target->id);
    m["name"] = QString::fromStdString(target->name);
    m["mcVersion"] = QString::fromStdString(target->mc_version);
    m["loader"] = QString::fromStdString(target->loader.empty() ? "Vanilla" : target->loader);
    m["loaderVersion"] = QString::fromStdString(target->loader_version);
    m["ramMb"] = target->ram_mb;
    m["playTime"] = FormatPlayTimeLabel(target->play_time_seconds);
    m["isRunning"] = running;
    m["modCount"] = mod_count;
    m["gameDir"] = QString::fromStdString(game_dir.string());
    m["hasOrigin"] = !target->sync_origin_url.empty();
    m["syncOriginUrl"] = QString::fromStdString(target->sync_origin_url);
    if (!target->icon_path.empty() && std::filesystem::exists(target->icon_path, ec)) {
        m["iconUrl"] = QUrl::fromLocalFile(QString::fromStdString(target->icon_path)).toString();
    } else {
        m["iconUrl"] = QStringLiteral("qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png");
    }
    return m;
}

void BlazeBackend::toggleBlazeBar() {
    if (blaze_bar_visible_ && !bar_closing_) {
        hideBlazeBar();
    } else {
        showBlazeBar();
    }
}

void BlazeBackend::showBlazeBar(const QString& tab) {
    if (!instances_.Config().blaze_bar_enabled) return;

    // Strictly lock Blaze Bar to an active, foreground Minecraft instance launched by Blaze Launcher.
    std::vector<uint32_t> running_pids;
    std::unordered_map<uint32_t, std::string> pid_to_instance_id;
    for (const auto& [iid, proc] : running_processes_) {
        if (proc && proc->IsRunning()) {
            const uint32_t pid = proc->Pid();
            if (pid != 0) {
                running_pids.push_back(pid);
                pid_to_instance_id[pid] = iid;
            }
        }
    }
    if (running_pids.empty()) {
        return; // No Minecraft instance is running — do not open Blaze Bar
    }

    const bool was_closing = bar_closing_;
    if (was_closing) {
        bar_closing_ = false;
        bar_slide_anim_.stop();
    }

    if (!blaze_bar_visible_) {
        uintptr_t fg_hwnd = 0;
        const uint32_t fg_pid = GlobalHotkeyFilter::GetForegroundWindowInfo(fg_hwnd);
        uint32_t matched_root_pid = 0;
        if (fg_hwnd == 0 ||
            !GlobalHotkeyFilter::IsPidMatchingOrChildOf(fg_pid, running_pids, matched_root_pid)) {
            return; // User is not currently focused on a running Minecraft window
        }

        prev_external_hwnd_ = fg_hwnd;
        auto id_it = pid_to_instance_id.find(matched_root_pid);
        active_bar_instance_id_ = (id_it != pid_to_instance_id.end()) ? id_it->second : std::string{};
        if (!active_bar_instance_id_.empty() && selectedId().toStdString() != active_bar_instance_id_) {
            selectInstance(QString::fromStdString(active_bar_instance_id_));
        }
        bar_opened_at_ = std::chrono::steady_clock::now();

        UpdateBlazeBarGeometryAndScrim(fg_hwnd);
        bar_slide_progress_ = 0.0;
        if (overlay_window_) {
            overlay_window_->setGeometry(blaze_bar_hidden_log_x_, blaze_bar_y_, blaze_bar_w_, blaze_bar_h_);
        }
        blaze_bar_visible_ = true;
    }

    if (!tab.trimmed().isEmpty()) {
        blaze_bar_active_tab_ = tab.trimmed().toLower();
    }

    emit stateChanged();
    emit blazeBarChanged();
    QTimer::singleShot(10, this, [this]() {
        if (!blaze_bar_visible_ || bar_closing_ || !overlay_window_) return;
        const uintptr_t bar_hwnd = static_cast<uintptr_t>(overlay_window_->winId());
        overlay_window_->setTransientParent(nullptr);
        const int cur_px_x = static_cast<int>(
            std::lround(bar_px_hidden_x_ + (bar_px_target_x_ - bar_px_hidden_x_) * bar_slide_progress_));
        GlobalHotkeyFilter::MoveWindowFast(bar_hwnd, cur_px_x, bar_px_y_);
        GlobalHotkeyFilter::ActivateOverlayOnly(bar_hwnd);

        const int dim_pct = std::clamp(instances_.Config().blaze_bar_dim_percent, 0, 70);
        if (hotkey_filter_) {
            if (dim_pct > 0) {
                hotkey_filter_->ShowDimScrim(
                    scrim_px_x_, scrim_px_y_, scrim_px_w_, scrim_px_h_,
                    0,
                    [this]() { hideBlazeBar(); },
                    bar_hwnd);
                hotkey_filter_->SetDimScrimAlphaByte(
                    static_cast<uint8_t>(std::lround(bar_slide_progress_ * dim_pct * 255.0 / 100.0)));
            } else {
                hotkey_filter_->HideDimScrim();
            }
        }

        bar_slide_anim_.stop();
        bar_slide_anim_.setDuration(190);
        bar_slide_anim_.setEasingCurve(QEasingCurve::OutCubic);
        bar_slide_anim_.setStartValue(bar_slide_progress_);
        bar_slide_anim_.setEndValue(1.0);
        bar_slide_anim_.start();
    });
}

void BlazeBackend::hideBlazeBar() {
    HideBlazeBarInternal(true);
}

void BlazeBackend::HideBlazeBarInternal(bool restore_focus) {
    if (!blaze_bar_visible_) {
        if (hotkey_filter_) hotkey_filter_->HideDimScrim();
        return;
    }
    if (bar_closing_) {
        if (restore_focus) bar_pending_restore_focus_ = true;
        return;
    }
    bar_closing_ = true;
    bar_pending_restore_focus_ = restore_focus;
    bar_slide_anim_.stop();
    if (bar_slide_progress_ <= 0.02 || !overlay_window_) {
        bar_slide_anim_.setDuration(1);
        bar_slide_anim_.setStartValue(0.0);
        bar_slide_anim_.setEndValue(0.0);
        bar_slide_anim_.start();
        return;
    }
    bar_slide_anim_.setDuration(140);
    bar_slide_anim_.setEasingCurve(QEasingCurve::InCubic);
    bar_slide_anim_.setStartValue(bar_slide_progress_);
    bar_slide_anim_.setEndValue(0.0);
    bar_slide_anim_.start();
}

void BlazeBackend::setBlazeBarEnabled(bool enabled) {
    if (instances_.Config().blaze_bar_enabled == enabled) return;
    instances_.Config().blaze_bar_enabled = enabled;
    instances_.SaveConfig();
    if (!enabled && blaze_bar_visible_) {
        HideBlazeBarInternal(true);
    }
    ApplyGlobalHotkeys();
    emit blazeBarChanged();
    emit settingsChanged();
}

void BlazeBackend::setBlazeBarEdge(const QString& edge) {
    const std::string clean = (edge.trimmed().compare(QStringLiteral("left"), Qt::CaseInsensitive) == 0) ? "left" : "right";
    if (instances_.Config().blaze_bar_edge == clean) return;
    instances_.Config().blaze_bar_edge = clean;
    instances_.SaveConfig();
    if (blaze_bar_visible_ && !bar_closing_) {
        UpdateBlazeBarGeometryAndScrim(prev_external_hwnd_);
        if (overlay_window_) {
            const uintptr_t bar_hwnd = static_cast<uintptr_t>(overlay_window_->winId());
            GlobalHotkeyFilter::MoveWindowFast(bar_hwnd, bar_px_target_x_, bar_px_y_);
            if (hotkey_filter_) {
                const int dim_pct = std::clamp(instances_.Config().blaze_bar_dim_percent, 0, 70);
                if (dim_pct > 0) {
                    hotkey_filter_->UpdateDimScrim(
                        scrim_px_x_, scrim_px_y_, scrim_px_w_, scrim_px_h_,
                        dim_pct, bar_hwnd);
                } else {
                    hotkey_filter_->HideDimScrim();
                }
            }
        }
    }
    emit blazeBarChanged();
    emit settingsChanged();
}

void BlazeBackend::setBlazeBarDimPercent(int percent) {
    const int clamped = std::clamp(percent, 0, 70);
    if (instances_.Config().blaze_bar_dim_percent == clamped) return;
    instances_.Config().blaze_bar_dim_percent = clamped;
    instances_.SaveConfig();
    if (blaze_bar_visible_ && !bar_closing_ && hotkey_filter_) {
        if (clamped > 0) {
            const uintptr_t bar_hwnd = overlay_window_ ? static_cast<uintptr_t>(overlay_window_->winId()) : 0;
            hotkey_filter_->UpdateDimScrim(
                scrim_px_x_, scrim_px_y_, scrim_px_w_, scrim_px_h_, clamped, bar_hwnd);
        } else {
            hotkey_filter_->HideDimScrim();
        }
    }
    emit blazeBarChanged();
    emit settingsChanged();
}

bool BlazeBackend::setBlazeBarHotkeys(const QString& barHotkey, const QString& privHotkey) {
    auto& cfg = instances_.Config();
    std::string norm_bar, norm_priv;
    unsigned int m1 = 0, v1 = 0, m2 = 0, v2 = 0;
    const std::string bar_s = barHotkey.trimmed().toStdString();
    const std::string priv_s = privHotkey.trimmed().toStdString();
    if (!bar_s.empty() && !GlobalHotkeyFilter::ParseShortcutString(bar_s, m1, v1, norm_bar)) {
        settings_notice_ = QStringLiteral("Invalid Blaze Bar hotkey. Use a combo like Alt+B, Ctrl+Shift+B, or F9.");
        emit settingsChanged();
        return false;
    }
    if (!priv_s.empty() && !GlobalHotkeyFilter::ParseShortcutString(priv_s, m2, v2, norm_priv)) {
        settings_notice_ = QStringLiteral("Invalid Privacy hotkey. Use a combo like Alt+Shift+P or F10.");
        emit settingsChanged();
        return false;
    }
    if (!norm_bar.empty()) cfg.blaze_bar_hotkey = norm_bar;
    if (!norm_priv.empty()) cfg.privacy_hotkey = norm_priv;
    instances_.SaveConfig();
    ApplyGlobalHotkeys();
    settings_notice_ = QString("Updated hotkeys (Blaze Bar: %1 | Privacy: %2).")
                           .arg(QString::fromStdString(cfg.blaze_bar_hotkey))
                           .arg(QString::fromStdString(cfg.privacy_hotkey));
    emit settingsChanged();
    return true;
}

void BlazeBackend::togglePrivacyMode() {
    setPrivacyMode(!privacyMode());
}

void BlazeBackend::setPrivacyMode(bool enabled) {
    if (instances_.Config().privacy_mode == enabled) return;
    instances_.Config().privacy_mode = enabled;
    instances_.SaveConfig();
    notice_banner_ = enabled
                         ? QStringLiteral("Streamer Privacy Mode ON — IPs, paths, and account details masked.")
                         : QStringLiteral("Streamer Privacy Mode OFF.");
    emit privacyModeChanged();
    emit stateChanged();
    emit logsChanged();
    emit serverLogsChanged();
    emit serversChanged();
    emit worldsChanged();
    emit serverTunnelChanged();
}

QString BlazeBackend::sanitizePrivacyText(const QString& text) const {
    if (!privacyMode() || text.isEmpty()) return text;
    QString out = text;

    // 1. Mask Windows user profile paths (C:\Users\<name> or C:/Users/<name>)
    static const QRegularExpression kWinUserRe(
        QStringLiteral(R"(([A-Za-z]:[/\\]Users[/\\])([^/\\\s"']+))"),
        QRegularExpression::CaseInsensitiveOption);
    out.replace(kWinUserRe, QStringLiteral(R"(\1<hidden>)"));

    // 2. Mask IPv4 addresses (with optional :port)
    static const QRegularExpression kIpv4Re(
        QStringLiteral(R"(\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?::\d{1,5})?\b)"));
    out.replace(kIpv4Re, QStringLiteral("[HIDDEN IP]"));

    // 3. Mask Playit / common tunnel domains
    static const QRegularExpression kTunnelRe(
        QStringLiteral(R"(\b[A-Za-z0-9\-_.]+\.(?:gl\.joinmc\.link|joinmc\.link|playit\.gg)(?::\d{1,5})?\b)"),
        QRegularExpression::CaseInsensitiveOption);
    out.replace(kTunnelRe, QStringLiteral("[HIDDEN TUNNEL]"));

    // 4. Mask active Playit tunnel address if present
    if (!server_tunnel_address_.isEmpty()) {
        out.replace(server_tunnel_address_, QStringLiteral("[HIDDEN TUNNEL]"), Qt::CaseInsensitive);
    }

    return out;
}

void BlazeBackend::focusMainLauncherWindow() {
    HideBlazeBarInternal(false);
    emit requestRefocusWindow();
}

void BlazeBackend::copyLatestScreenshot() {
    const instances::Instance* target = nullptr;
    for (const auto& [iid, proc] : running_processes_) {
        if (proc && proc->IsRunning()) {
            target = instances_.FindById(iid);
            if (target) break;
        }
    }
    if (!target) target = instances_.SelectedInstance();
    if (!target) return;

    const auto shot_dir = instances_.InstanceGameDir(*target) / "screenshots";
    std::error_code ec;
    if (!std::filesystem::exists(shot_dir, ec) || !std::filesystem::is_directory(shot_dir, ec)) {
        notice_banner_ = QStringLiteral("No screenshots found in this instance yet.");
        emit stateChanged();
        return;
    }

    std::filesystem::path newest;
    std::filesystem::file_time_type newest_time{};
    bool found = false;
    for (const auto& entry : std::filesystem::directory_iterator(shot_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        const std::string ext = ToLowerAscii(entry.path().extension().string());
        if (ext != ".png" && ext != ".jpg" && ext != ".jpeg") continue;
        auto ft = entry.last_write_time(ec);
        if (!ec && (!found || ft > newest_time)) {
            newest = entry.path();
            newest_time = ft;
            found = true;
        }
    }
    if (!found) {
        notice_banner_ = QStringLiteral("No screenshots found in this instance yet.");
        emit stateChanged();
        return;
    }

    QImage img(QString::fromStdString(newest.string()));
    if (!img.isNull()) {
        if (auto* cb = QGuiApplication::clipboard()) {
            cb->setImage(img);
            notice_banner_ = QString("Copied latest screenshot: %1").arg(QString::fromStdString(newest.filename().string()));
            emit stateChanged();
        }
    }
}

} // namespace blaze::ui
