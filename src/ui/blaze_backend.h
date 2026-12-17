#pragma once

#include "auth/microsoft_auth.h"
#include "auth/skin_cape_service.h"
#include "core/discord_rpc.h"
#include "core/process.h"
#include "instances/github_sync_manager.h"
#include "instances/instance_content.h"
#include "instances/instance_manager.h"
#include "instances/launcher_importer.h"
#include "instances/settings_profile_manager.h"
#include "instances/snapshot_manager.h"
#include "mods/mod_platform.h"
#include "mojang/java_finder.h"
#include "mojang/version_manifest.h"
#include "mojang/world_scanner.h"
#include "servers/server_manager.h"
#include "servers/server_network_manager.h"
#include "ui/global_hotkey_filter.h"

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantAnimation>
#include <QVariantList>

#include <atomic>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <thread>
#include <unordered_map>
#include <vector>

class QQmlEngine;
class QWindow;

namespace blaze::ui {

class PlayerHeadProvider;

class BlazeBackend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString selectedId READ selectedId NOTIFY stateChanged)
    Q_PROPERTY(QString selectedName READ selectedName NOTIFY stateChanged)
    Q_PROPERTY(QString selectedVersion READ selectedVersion NOTIFY stateChanged)
    Q_PROPERTY(QString selectedLoader READ selectedLoader NOTIFY stateChanged)
    Q_PROPERTY(int selectedRamMb READ selectedRamMb NOTIFY stateChanged)
    Q_PROPERTY(QString selectedPlayTime READ selectedPlayTime NOTIFY stateChanged)
    Q_PROPERTY(QString selectedLastPlayed READ selectedLastPlayed NOTIFY stateChanged)
    Q_PROPERTY(QString selectedGameDir READ selectedGameDir NOTIFY stateChanged)
    Q_PROPERTY(QString selectedIconUrl READ selectedIconUrl NOTIFY stateChanged)
    Q_PROPERTY(QString selectedBannerUrl READ selectedBannerUrl NOTIFY stateChanged)
    Q_PROPERTY(bool selectedIsModpack READ selectedIsModpack NOTIFY stateChanged)
    Q_PROPERTY(bool selectedModpackUnlocked READ selectedModpackUnlocked NOTIFY stateChanged)
    Q_PROPERTY(bool selectedModpackLocked READ selectedModpackLocked NOTIFY stateChanged)
    Q_PROPERTY(QString selectedModpackVersionId READ selectedModpackVersionId NOTIFY stateChanged)
    Q_PROPERTY(QString selectedModpackVersionName READ selectedModpackVersionName NOTIFY stateChanged)
    Q_PROPERTY(bool selectedHasModpackUpdate READ selectedHasModpackUpdate NOTIFY stateChanged)
    Q_PROPERTY(QString selectedModpackLatestVersionId READ selectedModpackLatestVersionId NOTIFY stateChanged)
    Q_PROPERTY(QString selectedModpackLatestVersionName READ selectedModpackLatestVersionName NOTIFY stateChanged)
    Q_PROPERTY(int modpackUpdatesCount READ modpackUpdatesCount NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap selectedInstanceConfig READ selectedInstanceConfig NOTIFY stateChanged)
    Q_PROPERTY(QVariantList instanceMods READ instanceMods NOTIFY contentChanged)
    Q_PROPERTY(QVariantList instanceResourcePacks READ instanceResourcePacks NOTIFY contentChanged)
    Q_PROPERTY(QVariantList instanceShaderPacks READ instanceShaderPacks NOTIFY contentChanged)
    Q_PROPERTY(QVariantList instanceScreenshots READ instanceScreenshots NOTIFY screenshotsChanged)
    Q_PROPERTY(QVariantList instanceSchematics READ instanceSchematics NOTIFY schematicsChanged)
    Q_PROPERTY(QString currentFilesSubpath READ currentFilesSubpath NOTIFY filesChanged)
    Q_PROPERTY(QVariantList instanceFiles READ instanceFiles NOTIFY filesChanged)
    Q_PROPERTY(QStringList instanceLogFiles READ instanceLogFiles NOTIFY instanceLogsChanged)
    Q_PROPERTY(QString selectedInstanceLogFile READ selectedInstanceLogFile NOTIFY instanceLogsChanged)
    Q_PROPERTY(QStringList instanceLogLines READ instanceLogLines NOTIFY instanceLogsChanged)
    Q_PROPERTY(QVariantList modpackVersions READ modpackVersions NOTIFY modpackVersionsChanged)
    Q_PROPERTY(bool modpackVersionsBusy READ modpackVersionsBusy NOTIFY modpackVersionsChanged)
    Q_PROPERTY(QStringList availableLoaderVersions READ availableLoaderVersions NOTIFY loaderVersionsChanged)
    Q_PROPERTY(bool loaderVersionsBusy READ loaderVersionsBusy NOTIFY loaderVersionsChanged)
    Q_PROPERTY(QString loaderVersionsError READ loaderVersionsError NOTIFY loaderVersionsChanged)
    Q_PROPERTY(QString pixelFontFamily READ pixelFontFamily NOTIFY settingsChanged)
    Q_PROPERTY(QString uiFontFamily READ uiFontFamily NOTIFY settingsChanged)
    Q_PROPERTY(QString monoFontFamily READ monoFontFamily CONSTANT)

    Q_PROPERTY(QString accountName READ accountName NOTIFY stateChanged)
    Q_PROPERTY(QString accountType READ accountType NOTIFY stateChanged)
    Q_PROPERTY(bool hasAccount READ hasAccount NOTIFY stateChanged)
    Q_PROPERTY(bool hasMicrosoftAccount READ hasMicrosoftAccount NOTIFY stateChanged)
    Q_PROPERTY(bool devOfflineEnabled READ devOfflineEnabled CONSTANT)
    Q_PROPERTY(QString activeSkinPath READ activeSkinPath NOTIFY appearanceStateChanged)
    Q_PROPERTY(bool skinPending READ skinPending NOTIFY appearanceStateChanged)
    Q_PROPERTY(QString activeCapePath READ activeCapePath NOTIFY appearanceStateChanged)
    Q_PROPERTY(QString activeCapeId READ activeCapeId NOTIFY appearanceStateChanged)
    Q_PROPERTY(bool capePending READ capePending NOTIFY appearanceStateChanged)
    Q_PROPERTY(bool activeSkinSlim READ activeSkinSlim NOTIFY appearanceStateChanged)
    Q_PROPERTY(int skinRevision READ skinRevision NOTIFY stateChanged)
    Q_PROPERTY(QVariantList skinWardrobe READ skinWardrobe NOTIFY skinsChanged)
    Q_PROPERTY(QVariantList defaultSkins READ defaultSkins NOTIFY skinsChanged)
    Q_PROPERTY(QVariantList ownedCapes READ ownedCapes NOTIFY skinsChanged)
    Q_PROPERTY(bool skinsBusy READ skinsBusy NOTIFY appearanceStateChanged)

    Q_PROPERTY(bool isBusy READ isBusy NOTIFY stateChanged)
    Q_PROPERTY(bool isRunning READ isRunning NOTIFY stateChanged)
    Q_PROPERTY(bool selectedRunning READ selectedRunning NOTIFY stateChanged)
    Q_PROPERTY(bool selectedLaunching READ selectedLaunching NOTIFY stateChanged)
    Q_PROPERTY(int runningCount READ runningCount NOTIFY stateChanged)
    Q_PROPERTY(QVariantList runningInstances READ runningInstances NOTIFY stateChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY launchProgressChanged)
    Q_PROPERTY(QString errorBanner READ errorBanner NOTIFY stateChanged)
    Q_PROPERTY(QString noticeBanner READ noticeBanner NOTIFY stateChanged)
    Q_PROPERTY(int progressPercent READ progressPercent NOTIFY launchProgressChanged)
    Q_PROPERTY(QString manifestStatus READ manifestStatus NOTIFY stateChanged)

    Q_PROPERTY(bool authInProgress READ authInProgress NOTIFY authChanged)
    Q_PROPERTY(QString authUserCode READ authUserCode NOTIFY authChanged)
    Q_PROPERTY(QString authUrl READ authUrl NOTIFY authChanged)
    Q_PROPERTY(QString authStatus READ authStatus NOTIFY authChanged)
    Q_PROPERTY(QString authError READ authError NOTIFY authChanged)

    Q_PROPERTY(QString msClientId READ msClientId NOTIFY settingsChanged)
    Q_PROPERTY(QString cfApiKey READ cfApiKey NOTIFY settingsChanged)
    Q_PROPERTY(bool isOfficialRelease READ isOfficialRelease CONSTANT)
    Q_PROPERTY(bool showApiKeySettings READ showApiKeySettings CONSTANT)
    Q_PROPERTY(bool hasBuiltinMsClientId READ hasBuiltinMsClientId CONSTANT)
    Q_PROPERTY(bool hasBuiltinCfApiKey READ hasBuiltinCfApiKey CONSTANT)
    Q_PROPERTY(int defaultMinRamMb READ defaultMinRamMb NOTIFY settingsChanged)
    Q_PROPERTY(int defaultRamMb READ defaultRamMb NOTIFY settingsChanged)
    Q_PROPERTY(QString customJavaPath READ customJavaPath NOTIFY settingsChanged)
    Q_PROPERTY(QString defaultExtraJvmArgs READ defaultExtraJvmArgs NOTIFY settingsChanged)
    Q_PROPERTY(bool defaultFullscreen READ defaultFullscreen NOTIFY settingsChanged)
    Q_PROPERTY(bool defaultCustomWindowSize READ defaultCustomWindowSize NOTIFY settingsChanged)
    Q_PROPERTY(int defaultWindowWidth READ defaultWindowWidth NOTIFY settingsChanged)
    Q_PROPERTY(int defaultWindowHeight READ defaultWindowHeight NOTIFY settingsChanged)
    Q_PROPERTY(QString defaultPreLaunchCmd READ defaultPreLaunchCmd NOTIFY settingsChanged)
    Q_PROPERTY(QString defaultWrapperCmd READ defaultWrapperCmd NOTIFY settingsChanged)
    Q_PROPERTY(QString defaultPostExitCmd READ defaultPostExitCmd NOTIFY settingsChanged)
    Q_PROPERTY(QString onLaunchBehavior READ onLaunchBehavior NOTIFY settingsChanged)
    Q_PROPERTY(bool refocusOnExit READ refocusOnExit NOTIFY settingsChanged)
    Q_PROPERTY(bool showPlaytime READ showPlaytime NOTIFY settingsChanged)
    Q_PROPERTY(bool autoOpenLogsOnCrash READ autoOpenLogsOnCrash NOTIFY settingsChanged)
    Q_PROPERTY(bool showSnapshots READ showSnapshots NOTIFY settingsChanged)
    Q_PROPERTY(bool autoSnapshotBeforeUpdates READ autoSnapshotBeforeUpdates NOTIFY settingsChanged)
    Q_PROPERTY(int maxAutoSnapshots READ maxAutoSnapshots NOTIFY settingsChanged)
    Q_PROPERTY(bool snapshotBackupJars READ snapshotBackupJars NOTIFY settingsChanged)
    Q_PROPERTY(QString snapshotStorageMode READ snapshotStorageMode NOTIFY settingsChanged)
    Q_PROPERTY(QString snapshotIgnorePatterns READ snapshotIgnorePatterns NOTIFY settingsChanged)
    Q_PROPERTY(bool serverAutoSnapshotBeforeUpdates READ serverAutoSnapshotBeforeUpdates NOTIFY settingsChanged)
    Q_PROPERTY(int serverMaxAutoSnapshots READ serverMaxAutoSnapshots NOTIFY settingsChanged)
    Q_PROPERTY(bool serverSnapshotBackupJars READ serverSnapshotBackupJars NOTIFY settingsChanged)
    Q_PROPERTY(QString serverSnapshotStorageMode READ serverSnapshotStorageMode NOTIFY settingsChanged)
    Q_PROPERTY(QString serverSnapshotIgnorePatterns READ serverSnapshotIgnorePatterns NOTIFY settingsChanged)
    Q_PROPERTY(QString dependencyInstallPolicy READ dependencyInstallPolicy NOTIFY settingsChanged)
    Q_PROPERTY(QString accentColor READ accentColor NOTIFY settingsChanged)
    Q_PROPERTY(QString accentHover READ accentHover NOTIFY settingsChanged)
    Q_PROPERTY(QString accentBright READ accentBright NOTIFY settingsChanged)
    Q_PROPERTY(QString accentSoft READ accentSoft NOTIFY settingsChanged)
    Q_PROPERTY(QString accentLip READ accentLip NOTIFY settingsChanged)
    Q_PROPERTY(QString accentTint READ accentTint NOTIFY settingsChanged)
    Q_PROPERTY(QString accentBorderMuted READ accentBorderMuted NOTIFY settingsChanged)
    Q_PROPERTY(QString themeId READ themeId NOTIFY settingsChanged)
    Q_PROPERTY(QString themeMode READ themeMode NOTIFY settingsChanged)
    Q_PROPERTY(bool isLightTheme READ isLightTheme NOTIFY settingsChanged)
    Q_PROPERTY(bool systemPrefersLight READ systemPrefersLight NOTIFY settingsChanged)
    Q_PROPERTY(bool isVolcanicTheme READ isVolcanicTheme NOTIFY settingsChanged)
    Q_PROPERTY(bool isClassicTheme READ isClassicTheme NOTIFY settingsChanged)
    Q_PROPERTY(bool isModernTheme READ isModernTheme NOTIFY settingsChanged)
    Q_PROPERTY(int themeFrameWidth READ themeFrameWidth NOTIFY settingsChanged)
    Q_PROPERTY(int themeRadiusCard READ themeRadiusCard NOTIFY settingsChanged)
    Q_PROPERTY(int themeRadiusControl READ themeRadiusControl NOTIFY settingsChanged)
    Q_PROPERTY(int themeRadiusSmall READ themeRadiusSmall NOTIFY settingsChanged)
    Q_PROPERTY(int themeRadiusModal READ themeRadiusModal NOTIFY settingsChanged)
    Q_PROPERTY(bool themeButtonFlat READ themeButtonFlat NOTIFY settingsChanged)
    Q_PROPERTY(bool themeGlassMode READ themeGlassMode NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgWindow READ themeBgWindow NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgPage READ themeBgPage NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgRail READ themeBgRail NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgTopbar READ themeBgTopbar NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgCard READ themeBgCard NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgCardAlt READ themeBgCardAlt NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgCardHover READ themeBgCardHover NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgInput READ themeBgInput NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgPopup READ themeBgPopup NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBgFrame READ themeBgFrame NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBorder READ themeBorder NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBorderSubtle READ themeBorderSubtle NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBorderStrong READ themeBorderStrong NOTIFY settingsChanged)
    Q_PROPERTY(QString themeTextPrimary READ themeTextPrimary NOTIFY settingsChanged)
    Q_PROPERTY(QString themeTextSecondary READ themeTextSecondary NOTIFY settingsChanged)
    Q_PROPERTY(QString themeTextMuted READ themeTextMuted NOTIFY settingsChanged)
    Q_PROPERTY(QString themeTextDim READ themeTextDim NOTIFY settingsChanged)
    Q_PROPERTY(QString themeDivider READ themeDivider NOTIFY settingsChanged)
    Q_PROPERTY(QString themeOverlayScrim READ themeOverlayScrim NOTIFY settingsChanged)
    Q_PROPERTY(QString themeButtonGhostBg READ themeButtonGhostBg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeButtonGhostHover READ themeButtonGhostHover NOTIFY settingsChanged)
    Q_PROPERTY(QString themeButtonGhostFg READ themeButtonGhostFg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBadgeBg READ themeBadgeBg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeBadgeFg READ themeBadgeFg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeSuccessBg READ themeSuccessBg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeSuccessBorder READ themeSuccessBorder NOTIFY settingsChanged)
    Q_PROPERTY(QString themeSuccessFg READ themeSuccessFg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeDangerBg READ themeDangerBg NOTIFY settingsChanged)
    Q_PROPERTY(QString themeDangerBorder READ themeDangerBorder NOTIFY settingsChanged)
    Q_PROPERTY(QString themeDangerFg READ themeDangerFg NOTIFY settingsChanged)
    Q_PROPERTY(QString settingsNotice READ settingsNotice NOTIFY settingsChanged)
    Q_PROPERTY(QString dataDirPath READ dataDirPath NOTIFY settingsChanged)
    Q_PROPERTY(QString defaultDataDirPath READ defaultDataDirPath CONSTANT)
    Q_PROPERTY(bool isCustomDataDir READ isCustomDataDir NOTIFY settingsChanged)
    Q_PROPERTY(QString storageSpaceInfo READ storageSpaceInfo NOTIFY settingsChanged)
    Q_PROPERTY(bool storageRelocating READ storageRelocating NOTIFY storageChanged)
    Q_PROPERTY(QString storageRelocateStatus READ storageRelocateStatus NOTIFY storageChanged)
    Q_PROPERTY(int storageRelocateProgress READ storageRelocateProgress NOTIFY storageChanged)

    Q_PROPERTY(QVariantList settingsProfiles READ settingsProfiles NOTIFY settingsProfilesChanged)
    Q_PROPERTY(QString defaultSettingsProfileId READ defaultSettingsProfileId NOTIFY settingsProfilesChanged)
    Q_PROPERTY(bool discordRpcEnabled READ discordRpcEnabled NOTIFY settingsChanged)
    Q_PROPERTY(bool discordRpcShowIdle READ discordRpcShowIdle NOTIFY settingsChanged)
    Q_PROPERTY(bool discordRpcShowInstanceName READ discordRpcShowInstanceName NOTIFY settingsChanged)

    Q_PROPERTY(QVariantList modSearchResults READ modSearchResults NOTIFY modsChanged)
    Q_PROPERTY(bool modsBusy READ modsBusy NOTIFY modsChanged)
    Q_PROPERTY(bool searchBusy READ searchBusy NOTIFY modsChanged)
    Q_PROPERTY(int modsPage READ modsPage NOTIFY modsChanged)
    Q_PROPERTY(int modsTotalPages READ modsTotalPages NOTIFY modsChanged)
    Q_PROPERTY(int modsTotalHits READ modsTotalHits NOTIFY modsChanged)
    Q_PROPERTY(int modsPageSize READ modsPageSize CONSTANT)
    Q_PROPERTY(bool downloadActive READ downloadActive NOTIFY modsChanged)
    Q_PROPERTY(int modsProgress READ modsProgress NOTIFY modsChanged)
    Q_PROPERTY(QString modsActivityTitle READ modsActivityTitle NOTIFY modsChanged)
    Q_PROPERTY(QString busyProjectId READ busyProjectId NOTIFY modsChanged)
    Q_PROPERTY(QString busyVersionId READ busyVersionId NOTIFY modsChanged)
    Q_PROPERTY(bool contentSyncing READ contentSyncing NOTIFY contentSyncingChanged)
    Q_PROPERTY(QString modsStatus READ modsStatus NOTIFY modsChanged)
    Q_PROPERTY(QString modsError READ modsError NOTIFY modsChanged)

    Q_PROPERTY(QVariantMap projectDetails READ projectDetails NOTIFY projectDetailsChanged)
    Q_PROPERTY(bool projectDetailsBusy READ projectDetailsBusy NOTIFY projectDetailsChanged)
    Q_PROPERTY(QString projectDetailsError READ projectDetailsError NOTIFY projectDetailsChanged)

    Q_PROPERTY(QVariantMap versionChangelog READ versionChangelog NOTIFY versionChangelogChanged)
    Q_PROPERTY(bool versionChangelogBusy READ versionChangelogBusy NOTIFY versionChangelogChanged)
    Q_PROPERTY(QString versionChangelogError READ versionChangelogError NOTIFY versionChangelogChanged)

    Q_PROPERTY(QVariantList itemVersions READ itemVersions NOTIFY itemVersionsChanged)
    Q_PROPERTY(bool itemVersionsBusy READ itemVersionsBusy NOTIFY itemVersionsChanged)
    Q_PROPERTY(QString itemVersionsError READ itemVersionsError NOTIFY itemVersionsChanged)

    Q_PROPERTY(QVariantList instances READ instances NOTIFY stateChanged)
    Q_PROPERTY(QStringList instanceGroupNames READ instanceGroupNames NOTIFY stateChanged)
    Q_PROPERTY(QVariantList groupedInstances READ groupedInstances NOTIFY stateChanged)
    Q_PROPERTY(QVariantList worldGroups READ worldGroups NOTIFY worldsChanged)
    Q_PROPERTY(int totalWorldCount READ totalWorldCount NOTIFY worldsChanged)
    Q_PROPERTY(bool worldsBusy READ worldsBusy NOTIFY worldsChanged)
    Q_PROPERTY(QString worldsStatus READ worldsStatus NOTIFY worldsChanged)
    Q_PROPERTY(QVariantList detectedLaunchers READ detectedLaunchers NOTIFY externalImportChanged)
    Q_PROPERTY(QVariantList externalInstances READ externalInstances NOTIFY externalImportChanged)
    Q_PROPERTY(bool externalImportBusy READ externalImportBusy NOTIFY externalImportChanged)
    Q_PROPERTY(QString externalImportStatus READ externalImportStatus NOTIFY externalImportChanged)
    Q_PROPERTY(QVariantList accounts READ accounts NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap crashDiagnosis READ crashDiagnosis NOTIFY crashAnalysisChanged)
    Q_PROPERTY(bool crashAnalysisBusy READ crashAnalysisBusy NOTIFY crashAnalysisChanged)
    Q_PROPERTY(QVariantList instanceSnapshots READ instanceSnapshots NOTIFY snapshotsChanged)
    Q_PROPERTY(int instanceSnapshotsCount READ instanceSnapshotsCount NOTIFY snapshotsChanged)
    Q_PROPERTY(QString headSnapshotId READ headSnapshotId NOTIFY snapshotsChanged)
    Q_PROPERTY(QString instanceSnapshotsStorageLabel READ instanceSnapshotsStorageLabel NOTIFY snapshotsChanged)
    Q_PROPERTY(bool snapshotsBusy READ snapshotsBusy NOTIFY snapshotsChanged)
    Q_PROPERTY(QVariantMap pendingCheckoutJournal READ pendingCheckoutJournal NOTIFY snapshotsChanged)
    Q_PROPERTY(bool snapshotTargetIsServer READ snapshotTargetIsServer NOTIFY snapshotsChanged)
    Q_PROPERTY(QStringList versionOptions READ versionOptions NOTIFY stateChanged)
    Q_PROPERTY(QVariantList javaRuntimes READ javaRuntimes NOTIFY stateChanged)
    Q_PROPERTY(QStringList logs READ logs NOTIFY logsChanged)

    Q_PROPERTY(QVariantList servers READ servers NOTIFY serversChanged)
    Q_PROPERTY(QVariantMap selectedServerConfig READ selectedServerConfig NOTIFY serversChanged)
    Q_PROPERTY(QVariantMap selectedServerProperties READ selectedServerProperties NOTIFY serversChanged)
    Q_PROPERTY(bool serverRunning READ serverRunning NOTIFY serversChanged)
    Q_PROPERTY(bool serverBusy READ serverBusy NOTIFY serversChanged)
    Q_PROPERTY(QString serverStatus READ serverStatus NOTIFY serversChanged)
    Q_PROPERTY(QStringList serverLogs READ serverLogs NOTIFY serverLogsChanged)
    Q_PROPERTY(QVariantMap serverTelemetry READ serverTelemetry NOTIFY serverTelemetryChanged)
    Q_PROPERTY(QStringList serverOnlinePlayers READ serverOnlinePlayers NOTIFY serverPlayersChanged)
    Q_PROPERTY(QVariantMap serverPlayersState READ serverPlayersState NOTIFY serverPlayersChanged)
    Q_PROPERTY(QVariantList serverContentItems READ serverContentItems NOTIFY serverContentChanged)
    Q_PROPERTY(QVariantMap serverCrashModAlert READ serverCrashModAlert NOTIFY serversChanged)
    Q_PROPERTY(QVariantList serverInstanceAnalysis READ serverInstanceAnalysis NOTIFY serverAnalysisChanged)
    Q_PROPERTY(bool serverAnalysisBusy READ serverAnalysisBusy NOTIFY serverAnalysisChanged)
    Q_PROPERTY(QVariantList serverSnapshots READ serverSnapshots NOTIFY serverSnapshotsChanged)
    Q_PROPERTY(QString serverSnapshotsStorageLabel READ serverSnapshotsStorageLabel NOTIFY serverSnapshotsChanged)
    Q_PROPERTY(bool serverSnapshotsBusy READ serverSnapshotsBusy NOTIFY serverSnapshotsChanged)
    Q_PROPERTY(QVariantList serverHubResults READ serverHubResults NOTIFY serverHubChanged)
    Q_PROPERTY(bool serverHubBusy READ serverHubBusy NOTIFY serverHubChanged)
    Q_PROPERTY(int serverHubTotalHits READ serverHubTotalHits NOTIFY serverHubChanged)
    Q_PROPERTY(QString serverHubInstallingId READ serverHubInstallingId NOTIFY serverHubChanged)
    Q_PROPERTY(QString serverHubError READ serverHubError NOTIFY serverHubChanged)
    Q_PROPERTY(bool serverContentSyncing READ serverContentSyncing NOTIFY serverContentChanged)
    Q_PROPERTY(bool serverContentUpdating READ serverContentUpdating NOTIFY serverHubChanged)
    Q_PROPERTY(QStringList serverPlatformVersions READ serverPlatformVersions NOTIFY serverPlatformVersionsChanged)
    Q_PROPERTY(bool serverPlatformVersionsBusy READ serverPlatformVersionsBusy NOTIFY serverPlatformVersionsChanged)
    Q_PROPERTY(QString serverPlatformVersionsPlatform READ serverPlatformVersionsPlatform NOTIFY serverPlatformVersionsChanged)
    Q_PROPERTY(QString serverPlatformVersionsError READ serverPlatformVersionsError NOTIFY serverPlatformVersionsChanged)
    Q_PROPERTY(QString serverTunnelState READ serverTunnelState NOTIFY serverTunnelChanged)
    Q_PROPERTY(QString serverTunnelStatus READ serverTunnelStatus NOTIFY serverTunnelChanged)
    Q_PROPERTY(QString serverTunnelAddress READ serverTunnelAddress NOTIFY serverTunnelChanged)
    Q_PROPERTY(QString serverTunnelClaimUrl READ serverTunnelClaimUrl NOTIFY serverTunnelChanged)
    Q_PROPERTY(QString serverTunnelError READ serverTunnelError NOTIFY serverTunnelChanged)
    Q_PROPERTY(bool serverTunnelLinked READ serverTunnelLinked NOTIFY serverTunnelChanged)
    Q_PROPERTY(bool serverTunnelIsGuest READ serverTunnelIsGuest NOTIFY serverTunnelChanged)
    Q_PROPERTY(QString serverTunnelServerId READ serverTunnelServerId NOTIFY serverTunnelChanged)
    Q_PROPERTY(QVariantList serverTunnelExistingTunnels READ serverTunnelExistingTunnels NOTIFY serverTunnelChanged)
    Q_PROPERTY(QVariantMap serverNetworkInfo READ serverNetworkInfo NOTIFY serverTunnelChanged)
    Q_PROPERTY(bool hideServerNetworkGuide READ hideServerNetworkGuide NOTIFY stateChanged)
    Q_PROPERTY(bool autoReusePlayitTunnel READ autoReusePlayitTunnel NOTIFY settingsChanged)

    // GitHub Remote Instance Sync
    Q_PROPERTY(bool githubSignedIn READ githubSignedIn NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubUsername READ githubUsername NOTIFY githubSyncChanged)
    Q_PROPERTY(bool githubAuthBusy READ githubAuthBusy NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubUserCode READ githubUserCode NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubVerificationUrl READ githubVerificationUrl NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubAuthStatus READ githubAuthStatus NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubAuthError READ githubAuthError NOTIFY githubSyncChanged)
    Q_PROPERTY(bool syncBusy READ syncBusy NOTIFY githubSyncChanged)
    Q_PROPERTY(QString syncStatus READ syncStatus NOTIFY githubSyncChanged)
    Q_PROPERTY(QString syncError READ syncError NOTIFY githubSyncChanged)
    Q_PROPERTY(bool syncAnalyzeBusy READ syncAnalyzeBusy NOTIFY githubSyncChanged)
    Q_PROPERTY(QVariantList syncModCandidates READ syncModCandidates NOTIFY githubSyncChanged)
    Q_PROPERTY(QVariantList syncConfigCandidates READ syncConfigCandidates NOTIFY githubSyncChanged)
    Q_PROPERTY(bool githubImportPreviewBusy READ githubImportPreviewBusy NOTIFY githubSyncChanged)
    Q_PROPERTY(QVariantMap githubImportPreview READ githubImportPreview NOTIFY githubSyncChanged)
    Q_PROPERTY(QString githubImportPreviewError READ githubImportPreviewError NOTIFY githubSyncChanged)
    Q_PROPERTY(bool selectedHasLocalSyncChanges READ selectedHasLocalSyncChanges NOTIFY githubSyncChanged)
    Q_PROPERTY(bool selectedCanUploadToOrigin READ selectedCanUploadToOrigin NOTIFY githubSyncChanged)
    Q_PROPERTY(bool syncPullPreviewBusy READ syncPullPreviewBusy NOTIFY githubSyncChanged)
    Q_PROPERTY(QVariantMap syncPullPreview READ syncPullPreview NOTIFY githubSyncChanged)
    Q_PROPERTY(QString syncPullPreviewError READ syncPullPreviewError NOTIFY githubSyncChanged)

    // Blaze Bar Overlay & Streamer Privacy Mode
    Q_PROPERTY(bool hudEditing READ hudEditing NOTIFY hudEditingChanged)
    Q_PROPERTY(bool blazeBarVisible READ blazeBarVisible NOTIFY blazeBarChanged)
    Q_PROPERTY(bool blazeBarEnabled READ blazeBarEnabled NOTIFY blazeBarChanged)
    Q_PROPERTY(QString blazeBarEdge READ blazeBarEdge NOTIFY blazeBarChanged)
    Q_PROPERTY(int blazeBarDimPercent READ blazeBarDimPercent NOTIFY blazeBarChanged)
    Q_PROPERTY(QString pinLayout READ pinLayout NOTIFY pinDisplayChanged)
    Q_PROPERTY(int pinLimit READ pinLimit NOTIFY pinDisplayChanged)
    Q_PROPERTY(int pinSeconds READ pinSeconds NOTIFY pinDisplayChanged)
    Q_PROPERTY(int pinIconSize READ pinIconSize WRITE setPinIconSize NOTIFY pinDisplayChanged)
    Q_PROPERTY(double pinX READ pinX NOTIFY pinPositionChanged)
    Q_PROPERTY(double pinY READ pinY NOTIFY pinPositionChanged)
    Q_PROPERTY(int blazeBarX READ blazeBarX NOTIFY blazeBarChanged)
    Q_PROPERTY(int blazeBarY READ blazeBarY NOTIFY blazeBarChanged)
    Q_PROPERTY(int blazeBarWidth READ blazeBarWidth NOTIFY blazeBarChanged)
    Q_PROPERTY(int blazeBarHeight READ blazeBarHeight NOTIFY blazeBarChanged)
    Q_PROPERTY(QString blazeBarHotkey READ blazeBarHotkey NOTIFY blazeBarChanged)
    Q_PROPERTY(QString privacyHotkey READ privacyHotkey NOTIFY blazeBarChanged)
    Q_PROPERTY(bool blazeBarHotkeyOk READ blazeBarHotkeyOk NOTIFY blazeBarChanged)
    Q_PROPERTY(bool privacyHotkeyOk READ privacyHotkeyOk NOTIFY blazeBarChanged)
    Q_PROPERTY(QString blazeBarActiveTab READ blazeBarActiveTab WRITE setBlazeBarActiveTab NOTIFY blazeBarChanged)
    Q_PROPERTY(QVariantMap activeBarInstance READ activeBarInstance NOTIFY stateChanged)
    Q_PROPERTY(bool privacyMode READ privacyMode NOTIFY privacyModeChanged)

public:
    explicit BlazeBackend(PlayerHeadProvider* head_provider, QObject* parent = nullptr);
    ~BlazeBackend() override;

    void Initialize();
    void SetGlobalHotkeyFilter(GlobalHotkeyFilter* filter);
    bool hudEditing() const { return hud_editing_; }
    Q_INVOKABLE bool beginHudEditor();
    Q_INVOKABLE void endHudEditor();
    Q_INVOKABLE void refreshHudBounds();
    void SetOverlayWindow(QWindow* win);
    void SetQmlEngine(QQmlEngine* engine) { qml_engine_ = engine; }
    void SetPixelFontFamily(const QString& family) { pixel_font_family_ = family; }
    void SetMonoFontFamily(const QString& family) { mono_font_family_ = family; }
    void SetClassicFontFamily(const QString& family) { classic_font_family_ = family; }
    void SetModernFontFamily(const QString& family) { modern_font_family_ = family; }
    void NotifySystemColorSchemeChanged();

    QString selectedId() const;
    QString selectedName() const;
    QString selectedVersion() const;
    QString selectedLoader() const;
    int selectedRamMb() const;
    QString selectedPlayTime() const;
    QString selectedLastPlayed() const;
    QString selectedGameDir() const;
    QString selectedIconUrl() const;
    QString selectedBannerUrl() const;
    bool selectedIsModpack() const;
    bool selectedModpackUnlocked() const;
    bool selectedModpackLocked() const;
    QString selectedModpackVersionId() const;
    QString selectedModpackVersionName() const;
    bool selectedHasModpackUpdate() const;
    QString selectedModpackLatestVersionId() const;
    QString selectedModpackLatestVersionName() const;
    int modpackUpdatesCount() const;
    QVariantMap selectedInstanceConfig() const;
    QVariantList instanceMods() const;
    QVariantList instanceResourcePacks() const;
    QVariantList instanceShaderPacks() const;
    QVariantList instanceScreenshots() const { return cached_screenshots_list_; }
    QVariantList instanceSchematics() const { return cached_schematics_list_; }
    QString currentFilesSubpath() const { return current_files_subpath_; }
    QVariantList instanceFiles() const;
    QStringList instanceLogFiles() const { return instance_log_files_; }
    QString selectedInstanceLogFile() const { return selected_instance_log_file_; }
    QStringList instanceLogLines() const { return instance_log_lines_; }
    QVariantList modpackVersions() const { return modpack_versions_; }
    bool modpackVersionsBusy() const { return modpack_versions_busy_; }
    QStringList availableLoaderVersions() const { return available_loader_versions_; }
    bool loaderVersionsBusy() const { return loader_versions_busy_; }
    QString loaderVersionsError() const { return loader_versions_error_; }
    QString pixelFontFamily() const;
    QString uiFontFamily() const;
    QString monoFontFamily() const { return mono_font_family_; }

    QString accountName() const;
    QString accountType() const;
    bool hasAccount() const;
    bool hasMicrosoftAccount() const {
        const auto* account = accounts_.ActiveAccount();
        return account && account->is_microsoft;
    }
    bool devOfflineEnabled() const;
    QString activeSkinPath() const { return pending_skin_ ? pending_skin_->source : active_skin_path_; }
    bool skinPending() const { return pending_skin_.has_value(); }
    QString activeCapePath() const;
    QString activeCapeId() const;
    bool capePending() const { return has_pending_cape_; }
    bool activeSkinSlim() const;
    int skinRevision() const { return skin_revision_; }
    QVariantList skinWardrobe() const;
    QVariantList defaultSkins() const;
    QVariantList ownedCapes() const;
    bool skinsBusy() const { return skins_busy_ || has_pending_cape_ || skinPending(); }

    bool isBusy() const { return is_busy_; }
    bool isRunning() const { return !running_processes_.empty(); }
    bool selectedRunning() const;
    bool selectedLaunching() const { return is_busy_ && launching_instance_id_ == selectedId(); }
    int runningCount() const { return static_cast<int>(running_processes_.size()); }
    QVariantList runningInstances() const;
    QString statusText() const { return status_text_; }
    QString errorBanner() const { return error_banner_; }
    QString noticeBanner() const { return notice_banner_; }
    int progressPercent() const { return progress_pct_; }
    QString manifestStatus() const { return manifest_status_; }

    bool authInProgress() const { return auth_in_progress_; }
    QString authUserCode() const { return auth_user_code_; }
    QString authUrl() const { return auth_url_; }
    QString authStatus() const { return auth_status_; }
    QString authError() const { return auth_error_; }

    QString msClientId() const { return QString::fromStdString(instances_.Config().ms_client_id); }
    QString cfApiKey() const { return QString::fromStdString(instances_.Config().cf_api_key); }
    bool isOfficialRelease() const { return blaze::build_config::kIsOfficialRelease; }
    bool showApiKeySettings() const { return !blaze::build_config::kIsOfficialRelease; }
    bool hasBuiltinMsClientId() const { return blaze::build_config::kDefaultMsClientId[0] != '\0'; }
    bool hasBuiltinCfApiKey() const { return blaze::build_config::kDefaultCfApiKey[0] != '\0'; }
    int defaultMinRamMb() const { return instances_.Config().default_min_ram_mb; }
    int defaultRamMb() const { return instances_.Config().default_ram_mb; }
    QString customJavaPath() const { return QString::fromStdString(instances_.Config().custom_java_path); }
    QString defaultExtraJvmArgs() const { return QString::fromStdString(instances_.Config().default_extra_jvm_args); }
    bool defaultFullscreen() const { return instances_.Config().default_fullscreen; }
    bool defaultCustomWindowSize() const { return instances_.Config().default_custom_window_size; }
    int defaultWindowWidth() const { return instances_.Config().default_window_width; }
    int defaultWindowHeight() const { return instances_.Config().default_window_height; }
    QString defaultPreLaunchCmd() const { return QString::fromStdString(instances_.Config().default_pre_launch_cmd); }
    QString defaultWrapperCmd() const { return QString::fromStdString(instances_.Config().default_wrapper_cmd); }
    QString defaultPostExitCmd() const { return QString::fromStdString(instances_.Config().default_post_exit_cmd); }
    QString onLaunchBehavior() const { return QString::fromStdString(instances_.Config().on_launch_behavior); }
    bool refocusOnExit() const { return instances_.Config().refocus_on_exit; }
    bool showPlaytime() const { return instances_.Config().show_playtime; }
    bool autoOpenLogsOnCrash() const { return instances_.Config().auto_open_logs_on_crash; }
    bool showSnapshots() const { return instances_.Config().show_snapshots; }
    bool autoSnapshotBeforeUpdates() const { return instances_.Config().auto_snapshot_before_updates; }
    int maxAutoSnapshots() const { return instances_.Config().max_auto_snapshots; }
    bool snapshotBackupJars() const { return instances_.Config().snapshot_backup_jars; }
    QString snapshotStorageMode() const { return QString::fromStdString(instances_.Config().snapshot_storage_mode); }
    QString snapshotIgnorePatterns() const;
    bool serverAutoSnapshotBeforeUpdates() const { return instances_.Config().server_auto_snapshot_before_updates; }
    int serverMaxAutoSnapshots() const { return instances_.Config().server_max_auto_snapshots; }
    bool serverSnapshotBackupJars() const { return instances_.Config().server_snapshot_backup_jars; }
    QString serverSnapshotStorageMode() const { return QString::fromStdString(instances_.Config().server_snapshot_storage_mode); }
    QString serverSnapshotIgnorePatterns() const;
    QString dependencyInstallPolicy() const { return QString::fromStdString(instances_.Config().dependency_install_policy); }
    QString accentColor() const;
    QString accentHover() const;
    QString accentBright() const;
    QString accentSoft() const;
    QString accentLip() const;
    QString accentTint() const;
    QString accentBorderMuted() const;
    QString themeId() const { return QString::fromStdString(instances_.Config().theme_id); }
    QString themeMode() const { return QString::fromStdString(instances_.Config().theme_mode); }
    bool isLightTheme() const;
    bool systemPrefersLight() const;
    bool isVolcanicTheme() const { return instances_.Config().theme_id == "volcanic"; }
    bool isClassicTheme() const { return instances_.Config().theme_id == "classic"; }
    bool isModernTheme() const { return instances_.Config().theme_id == "modern"; }
    int themeFrameWidth() const { return isVolcanicTheme() ? 2 : 0; }
    int themeRadiusCard() const { return isModernTheme() ? 12 : (isClassicTheme() ? 4 : 0); }
    int themeRadiusControl() const { return isModernTheme() ? 8 : (isClassicTheme() ? 3 : 0); }
    int themeRadiusSmall() const { return isModernTheme() ? 6 : (isClassicTheme() ? 2 : 0); }
    int themeRadiusModal() const { return isModernTheme() ? 16 : (isClassicTheme() ? 4 : 0); }
    bool themeButtonFlat() const { return !isVolcanicTheme(); }
    bool themeGlassMode() const { return isModernTheme(); }
    QString themeBgWindow() const;
    QString themeBgPage() const;
    QString themeBgRail() const;
    QString themeBgTopbar() const;
    QString themeBgCard() const;
    QString themeBgCardAlt() const;
    QString themeBgCardHover() const;
    QString themeBgInput() const;
    QString themeBgPopup() const;
    QString themeBgFrame() const;
    QString themeBorder() const;
    QString themeBorderSubtle() const;
    QString themeBorderStrong() const;
    QString themeTextPrimary() const;
    QString themeTextSecondary() const;
    QString themeTextMuted() const;
    QString themeTextDim() const;
    QString themeDivider() const;
    QString themeOverlayScrim() const;
    QString themeButtonGhostBg() const;
    QString themeButtonGhostHover() const;
    QString themeButtonGhostFg() const;
    QString themeBadgeBg() const;
    QString themeBadgeFg() const;
    QString themeSuccessBg() const;
    QString themeSuccessBorder() const;
    QString themeSuccessFg() const;
    QString themeDangerBg() const;
    QString themeDangerBorder() const;
    QString themeDangerFg() const;
    QString settingsNotice() const { return settings_notice_; }
    QString dataDirPath() const;
    QString defaultDataDirPath() const;
    bool isCustomDataDir() const;
    QString storageSpaceInfo() const;
    bool storageRelocating() const { return storage_relocating_; }
    QString storageRelocateStatus() const { return storage_relocate_status_; }
    int storageRelocateProgress() const { return storage_relocate_progress_; }
    QVariantList settingsProfiles() const;
    QString defaultSettingsProfileId() const;
    bool discordRpcEnabled() const { return instances_.Config().discord_rpc_enabled; }
    bool discordRpcShowIdle() const { return instances_.Config().discord_rpc_show_idle; }
    bool discordRpcShowInstanceName() const { return instances_.Config().discord_rpc_show_instance_name; }

    QVariantList modSearchResults() const;
    bool modsBusy() const { return mods_busy_; }
    bool searchBusy() const { return search_in_flight_; }
    int modsPage() const { return mods_page_; }
    int modsTotalPages() const { return mods_total_pages_; }
    int modsTotalHits() const { return mods_total_hits_; }
    int modsPageSize() const { return 20; }
    bool downloadActive() const { return download_active_; }
    int modsProgress() const { return mods_progress_; }
    QString modsActivityTitle() const { return mods_activity_title_; }
    QString busyProjectId() const { return busy_project_id_; }
    QString busyVersionId() const { return busy_version_id_; }
    bool contentSyncing() const { return content_sync_in_flight_; }
    QString modsStatus() const { return mods_status_; }
    QString modsError() const { return mods_error_; }

    QVariantMap projectDetails() const;
    bool projectDetailsBusy() const { return project_details_busy_; }
    QString projectDetailsError() const { return project_details_error_; }

    QVariantMap versionChangelog() const { return version_changelog_; }
    bool versionChangelogBusy() const { return version_changelog_busy_; }
    QString versionChangelogError() const { return version_changelog_error_; }

    QVariantList itemVersions() const { return item_versions_; }
    bool itemVersionsBusy() const { return item_versions_busy_; }
    QString itemVersionsError() const { return item_versions_error_; }

    QVariantList instances() const;
    QStringList instanceGroupNames() const;
    QVariantList groupedInstances() const;
    QVariantList worldGroups() const;
    int totalWorldCount() const;
    bool worldsBusy() const { return worlds_busy_; }
    QString worldsStatus() const { return worlds_status_; }
    QVariantList detectedLaunchers() const;
    QVariantList externalInstances() const;
    bool externalImportBusy() const { return external_import_busy_; }
    QString externalImportStatus() const { return external_import_status_; }
    QVariantList accounts() const;
    QStringList versionOptions() const;
    QVariantList javaRuntimes() const;
    QStringList logs() const;

    QVariantList servers() const;
    QVariantMap selectedServerConfig() const;
    QVariantMap selectedServerProperties() const;
    bool serverRunning() const { return server_running_; }
    bool serverBusy() const { return server_busy_; }
    QString serverStatus() const { return server_status_; }
    QStringList serverLogs() const;
    QVariantMap serverTelemetry() const { return server_telemetry_; }
    QStringList serverOnlinePlayers() const { return server_online_players_; }
    QVariantMap serverPlayersState() const { return server_players_state_; }
    QVariantList serverContentItems() const { return server_content_items_; }
    QVariantMap serverCrashModAlert() const { return server_crash_mod_alert_; }
    QVariantList serverInstanceAnalysis() const { return server_instance_analysis_; }
    bool serverAnalysisBusy() const { return server_analysis_busy_; }
    QVariantList serverSnapshots() const { return server_snapshots_; }
    QString serverSnapshotsStorageLabel() const { return server_snapshots_storage_label_; }
    bool serverSnapshotsBusy() const { return server_snapshots_busy_; }
    QVariantList serverHubResults() const { return server_hub_results_; }
    bool serverHubBusy() const { return server_hub_busy_; }
    int serverHubTotalHits() const { return server_hub_total_hits_; }
    QString serverHubInstallingId() const { return server_hub_installing_id_; }
    QString serverHubError() const { return server_hub_error_; }
    bool serverContentSyncing() const { return server_content_syncing_; }
    bool serverContentUpdating() const { return server_content_updating_; }
    QStringList serverPlatformVersions() const { return server_platform_versions_; }
    bool serverPlatformVersionsBusy() const { return server_platform_versions_busy_; }
    QString serverPlatformVersionsPlatform() const { return server_platform_versions_platform_; }
    QString serverPlatformVersionsError() const { return server_platform_versions_error_; }
    QString serverTunnelState() const { return server_tunnel_state_; }
    QString serverTunnelStatus() const { return server_tunnel_status_; }
    QString serverTunnelAddress() const { return server_tunnel_address_; }
    QString serverTunnelClaimUrl() const { return server_tunnel_claim_url_; }
    QString serverTunnelError() const { return server_tunnel_error_; }
    bool serverTunnelLinked() const { return server_tunnel_linked_; }
    bool serverTunnelIsGuest() const { return server_tunnel_is_guest_; }
    QString serverTunnelServerId() const { return server_tunnel_server_id_; }
    QVariantList serverTunnelExistingTunnels() const { return server_tunnel_existing_tunnels_; }
    QVariantMap serverNetworkInfo() const;
    bool hideServerNetworkGuide() const { return instances_.Config().hide_server_network_guide; }
    bool autoReusePlayitTunnel() const { return instances_.Config().auto_reuse_playit_tunnel; }

    bool githubSignedIn() const { return github_account_.IsSignedIn(); }
    QString githubUsername() const { return QString::fromStdString(github_account_.username); }
    bool githubAuthBusy() const { return github_auth_busy_; }
    QString githubUserCode() const { return github_user_code_; }
    QString githubVerificationUrl() const { return github_verification_url_; }
    QString githubAuthStatus() const { return github_auth_status_; }
    QString githubAuthError() const { return github_auth_error_; }
    bool syncBusy() const { return sync_busy_; }
    QString syncStatus() const { return sync_status_; }
    QString syncError() const { return sync_error_; }
    bool syncAnalyzeBusy() const { return sync_analyze_busy_; }
    QVariantList syncModCandidates() const { return sync_mod_candidates_; }
    QVariantList syncConfigCandidates() const { return sync_config_candidates_; }
    bool githubImportPreviewBusy() const { return github_import_preview_busy_; }
    QVariantMap githubImportPreview() const { return github_import_preview_; }
    QString githubImportPreviewError() const { return github_import_preview_error_; }
    bool selectedHasLocalSyncChanges() const;
    bool selectedCanUploadToOrigin() const;
    bool syncPullPreviewBusy() const { return sync_pull_preview_busy_; }
    QVariantMap syncPullPreview() const { return sync_pull_preview_; }
    QString syncPullPreviewError() const { return sync_pull_preview_error_; }

    bool blazeBarVisible() const { return blaze_bar_visible_; }
    bool blazeBarEnabled() const { return instances_.Config().blaze_bar_enabled; }
    QString blazeBarEdge() const { return QString::fromStdString(instances_.Config().blaze_bar_edge); }
    int blazeBarDimPercent() const { return instances_.Config().blaze_bar_dim_percent; }
    QString pinLayout() const { return QString::fromStdString(instances_.Config().pin_layout); }
    int pinLimit() const { return instances_.Config().pin_limit; }
    int pinSeconds() const { return instances_.Config().pin_seconds; }
    int pinIconSize() const { return instances_.Config().pin_icon_size; }
    double pinX() const { return instances_.Config().pin_x; }
    double pinY() const { return instances_.Config().pin_y; }
    void setPinIconSize(int size);
    Q_INVOKABLE void setPinPosition(double x, double y);
    Q_INVOKABLE void setPinDisplay(const QString& layout, int limit, int seconds);
    QString blazeBarHotkey() const { return QString::fromStdString(instances_.Config().blaze_bar_hotkey); }
    QString privacyHotkey() const { return QString::fromStdString(instances_.Config().privacy_hotkey); }
    bool blazeBarHotkeyOk() const { return hotkey_filter_ ? hotkey_filter_->IsBlazeBarRegistered() : false; }
    bool privacyHotkeyOk() const { return hotkey_filter_ ? hotkey_filter_->IsPrivacyRegistered() : false; }
    int blazeBarX() const { return blaze_bar_x_; }
    int blazeBarY() const { return blaze_bar_y_; }
    int blazeBarWidth() const { return blaze_bar_w_; }
    int blazeBarHeight() const { return blaze_bar_h_; }
    QString blazeBarActiveTab() const { return blaze_bar_active_tab_; }
    void setBlazeBarActiveTab(const QString& tab);
    QVariantMap activeBarInstance() const;
    bool privacyMode() const { return instances_.Config().privacy_mode; }

    QVariantMap crashDiagnosis() const { return crash_diagnosis_; }
    bool crashAnalysisBusy() const { return crash_analysis_busy_; }
    QVariantList instanceSnapshots() const { return instance_snapshots_; }
    int instanceSnapshotsCount() const { return instance_snapshots_.size(); }
    QString headSnapshotId() const { return head_snapshot_id_; }
    QString instanceSnapshotsStorageLabel() const { return instance_snapshots_storage_label_; }
    bool snapshotsBusy() const { return snapshots_busy_; }
    bool snapshotTargetIsServer() const { return snapshot_target_is_server_; }
    QVariantMap pendingCheckoutJournal() const { return pending_checkout_journal_; }

    Q_INVOKABLE void selectInstance(const QString& id);
    Q_INVOKABLE void playSelected();
    Q_INVOKABLE void playInstance(const QString& id);
    Q_INVOKABLE void stopInstance(const QString& id);
    Q_INVOKABLE void stopAllInstances();
    Q_INVOKABLE void playWorld(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE void playMultiplayerServer(const QString& instanceId,
                                           const QString& serverAddress,
                                           const QString& serverName = QString());
    Q_INVOKABLE void refreshWorlds();
    Q_INVOKABLE void openWorldFolder(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE void deleteWorld(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE QVariantList listWorldBackups(const QString& instanceId, const QString& worldFolder) const;
    Q_INVOKABLE void createWorldBackup(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE void restoreWorldBackup(const QString& instanceId, const QString& worldFolder, const QString& backupFileName);
    Q_INVOKABLE void deleteWorldBackup(const QString& instanceId, const QString& worldFolder, const QString& backupFileName);
    Q_INVOKABLE void openWorldBackupsFolder(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE void exportWorldToFile(const QString& instanceId, const QString& worldFolder, const QString& destFileUrlOrPath);
    Q_INVOKABLE void importWorldFromFile(const QString& instanceId, const QString& sourceFileUrlOrPath);
    Q_INVOKABLE void stopOrCancel();
    Q_INVOKABLE void createInstance(const QString& name, const QString& mcVersion, int ramMb);
    Q_INVOKABLE void createCustomInstance(const QString& name,
                                          const QString& mcVersion,
                                          const QString& loader,
                                          int ramMb,
                                          const QString& group = QString(),
                                          const QString& loaderVersion = QString());
    Q_INVOKABLE void fetchLoaderVersions(const QString& loader, const QString& mcVersion);
    Q_INVOKABLE bool createInstanceGroup(const QString& name);
    Q_INVOKABLE bool renameInstanceGroup(const QString& oldName, const QString& newName);
    Q_INVOKABLE bool deleteInstanceGroup(const QString& name);
    Q_INVOKABLE void setInstanceGroup(const QString& id, const QString& groupName);
    Q_INVOKABLE void setInstanceLoader(const QString& id, const QString& loader, const QString& loaderVersion);
    Q_INVOKABLE void duplicateInstance(const QString& id);
    Q_INVOKABLE void changeSelectedVersion(const QString& mcVersion);
    Q_INVOKABLE void prepareSelectedAgain();
    Q_INVOKABLE void createDesktopShortcut(const QString& id);
    Q_INVOKABLE void launchFromCli(const QString& id);
    Q_INVOKABLE void deleteInstance(const QString& id);
    Q_INVOKABLE void openInstanceFolder(const QString& id);
    Q_INVOKABLE void openInstanceSubfolder(const QString& subfolder);

    Q_INVOKABLE void refreshInstanceContent();
    Q_INVOKABLE void checkInstalledContentUpdates();
    Q_INVOKABLE void toggleContentItem(const QString& category, const QString& fileName);
    Q_INVOKABLE void deleteContentItem(const QString& category, const QString& fileName);
    Q_INVOKABLE void togglePinContentItem(const QString& category, const QString& fileName);
    Q_INVOKABLE QVariantMap previewTransferModsToInstance(const QString& targetInstanceId,
                                                          const QStringList& fileNames);
    Q_INVOKABLE bool transferModsToInstance(const QString& targetInstanceId,
                                            const QStringList& fileNames,
                                            bool moveInsteadOfCopy,
                                            bool includeConfigs,
                                            bool replaceExisting);
    Q_INVOKABLE void fetchItemVersions(const QString& platform,
                                       const QString& projectId,
                                       const QString& projectType,
                                       const QString& currentVersionId);
    Q_INVOKABLE void switchContentItemVersion(const QString& category,
                                              const QString& platform,
                                              const QString& projectId,
                                              const QString& versionId,
                                              const QString& title,
                                              const QString& slug,
                                              const QString& oldFileName,
                                              const QString& iconUrl,
                                              bool pinAfterSwitch);
    Q_INVOKABLE void bulkSetContentEnabled(const QString& category, const QStringList& fileNames, bool enable);
    Q_INVOKABLE void bulkDeleteContent(const QString& category, const QStringList& fileNames);
    Q_INVOKABLE void updateAllContent(const QString& category = QString());
    Q_INVOKABLE void bulkUpdateContent(const QString& category, const QStringList& fileNames);
    Q_INVOKABLE void importLocalContentFile(const QString& category, const QString& fileUrlOrPath);

    // Per-world Data Packs management
    Q_INVOKABLE QVariantList getWorldsForInstance(const QString& instanceId) const;
    Q_INVOKABLE QVariantList listWorldDatapacks(const QString& instanceId, const QString& worldFolder) const;
    Q_INVOKABLE void toggleWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileName);
    Q_INVOKABLE void deleteWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileName);
    Q_INVOKABLE void importWorldDatapack(const QString& instanceId, const QString& worldFolder, const QString& fileUrlOrPath);
    Q_INVOKABLE void openWorldDatapacksFolder(const QString& instanceId, const QString& worldFolder);
    Q_INVOKABLE void installDatapackToWorld(const QString& instanceId,
                                            const QString& worldFolder,
                                            const QString& platform,
                                            const QString& projectId,
                                            const QString& versionId,
                                            const QString& title);

    // Built-in Screenshots Gallery
    Q_INVOKABLE void refreshInstanceScreenshots();
    Q_INVOKABLE void copyScreenshotToClipboard(const QString& fileName);
    Q_INVOKABLE void renameScreenshot(const QString& oldName, const QString& newName);
    Q_INVOKABLE void deleteScreenshot(const QString& fileName);
    Q_INVOKABLE void revealScreenshot(const QString& fileName);

    // Built-in 3D Schematics Browser
    Q_INVOKABLE void refreshInstanceSchematics();
    Q_INVOKABLE void importSchematicFile(const QString& fileUrlOrPath);
    Q_INVOKABLE void deleteSchematicFile(const QString& fullPath);
    Q_INVOKABLE void revealSchematicFile(const QString& fullPath);
    Q_INVOKABLE void saveInstanceSettings(const QVariantMap& cfg);
    Q_INVOKABLE QString prepareCropPreviewUrl(const QString& fileUrlOrPath);
    Q_INVOKABLE void setInstanceIcon(const QString& fileUrlOrPath);
    Q_INVOKABLE void setInstanceIconCropped(const QString& fileUrlOrPath, double normX, double normY, double normW, double normH);
    Q_INVOKABLE void setInstanceBanner(const QString& fileUrlOrPath);
    Q_INVOKABLE void setInstanceBannerCropped(const QString& fileUrlOrPath, double normX, double normY, double normW, double normH);
    Q_INVOKABLE void exportInstanceToFile(const QString& destFileUrlOrPath, bool includeSaves);
    Q_INVOKABLE void exportInstanceAsMrpack(const QString& destFileUrlOrPath,
                                            const QString& packName,
                                            const QString& packVersion,
                                            const QString& summary,
                                            bool includeConfigs,
                                            bool includeSaves);
    Q_INVOKABLE void scanDetectedLaunchers();
    Q_INVOKABLE void scanExternalLauncherFolder(const QString& launcherId, const QString& folderUrlOrPath);
    Q_INVOKABLE void importExternalInstanceById(const QString& extId, bool copySaves, bool copyScreenshots);
    Q_INVOKABLE void relocateDataDir(const QString& targetFolderUrlOrPath, bool copyExisting, bool removeOldAfterCopy);
    Q_INVOKABLE void resetDataDirToDefault(bool copyExisting, bool removeOldAfterCopy);

    // Settings Profiles & Cross-Instance Settings Sync
    Q_INVOKABLE bool saveSettingsProfileFromInstance(const QString& instanceId,
                                                     const QString& profileName,
                                                     const QString& description,
                                                     bool keybinds,
                                                     bool controls,
                                                     bool video,
                                                     bool audio,
                                                     bool serversDat,
                                                     bool launcherSettings,
                                                     const QString& overwriteId = QString());
    Q_INVOKABLE bool renameSettingsProfile(const QString& profileId, const QString& newName);
    Q_INVOKABLE bool deleteSettingsProfile(const QString& profileId);
    Q_INVOKABLE void setDefaultSettingsProfile(const QString& profileId);
    Q_INVOKABLE bool applySettingsProfileToInstance(const QString& profileId, const QString& instanceId);
    Q_INVOKABLE bool applySettingsProfileToAllInstances(const QString& profileId);
    Q_INVOKABLE bool syncSettingsFromInstanceToAll(const QString& sourceInstanceId,
                                                   bool keybinds,
                                                   bool controls,
                                                   bool video,
                                                   bool audio,
                                                   bool serversDat,
                                                   bool launcherSettings);
    Q_INVOKABLE void fetchSelectedModpackVersions();
    Q_INVOKABLE void reinstallOrSwitchModpack(const QString& targetVersionId);
    Q_INVOKABLE void setModpackUnlocked(bool unlocked);

    Q_INVOKABLE void navigateFiles(const QString& relativeSubpath);
    Q_INVOKABLE void navigateFilesUp();
    Q_INVOKABLE void refreshInstanceFiles();
    Q_INVOKABLE void createInstanceFolder(const QString& folderName);
    Q_INVOKABLE void renameInstancePath(const QString& oldName, const QString& newName);
    Q_INVOKABLE void deleteInstancePath(const QString& name);
    Q_INVOKABLE bool moveInstancePath(const QString& srcRelPath, const QString& destDirRelPath);
    Q_INVOKABLE bool copyInstancePath(const QString& srcRelPath, const QString& destDirRelPath);
    Q_INVOKABLE void importFileToCurrentDir(const QString& fileUrlOrPath);
    Q_INVOKABLE void revealInstancePath(const QString& name);
    Q_INVOKABLE QVariantMap readInstanceTextFile(const QString& relativePath);
    Q_INVOKABLE bool saveInstanceTextFile(const QString& relativePath, const QString& content);

    Q_INVOKABLE void refreshInstanceLogs();
    Q_INVOKABLE void selectInstanceLogFile(const QString& relName);
    Q_INVOKABLE void analyzeSelectedInstanceLog();
    Q_INVOKABLE void analyzeLatestInstanceCrash(int exitCode = -1);
    Q_INVOKABLE void clearCrashDiagnosis();
    Q_INVOKABLE void disableModByFileName(const QString& fileName);
    Q_INVOKABLE void toggleModByFileName(const QString& fileName);
    Q_INVOKABLE void removeModByFileName(const QString& fileName);
    Q_INVOKABLE void quickInstallDependencyMod(const QString& modQueryOrId);
    Q_INVOKABLE void increaseSelectedInstanceRam(int newRamMb);
    Q_INVOKABLE void revealInstanceRelativePath(const QString& relativePath);

    Q_INVOKABLE void searchMods(const QString& platform,
                                const QString& query,
                                const QString& projectType,
                                const QString& mcVersion,
                                const QString& loader,
                                const QString& sortBy = QString(),
                                int page = 1,
                                const QStringList& categories = QStringList(),
                                const QString& environment = QString());
    Q_INVOKABLE QVariantList getInstancesForInstall(const QString& platform,
                                                    const QString& projectId,
                                                    const QString& projectType) const;
    Q_INVOKABLE void installProjectToInstance(const QString& instanceId,
                                              const QString& platform,
                                              const QString& projectId,
                                              const QString& projectType,
                                              const QString& versionId,
                                              const QString& title,
                                              const QString& slug,
                                              const QString& oldFileName = QString(),
                                              const QString& iconUrl = QString());
    Q_INVOKABLE void confirmPendingInstall(bool installDependencies, bool rememberChoice);
    Q_INVOKABLE void cancelPendingInstall();
    Q_INVOKABLE void setDependencyInstallPolicy(const QString& policy);
    Q_INVOKABLE void setAccentColor(const QString& hexColor);
    Q_INVOKABLE void setTheme(const QString& themeId, const QString& themeMode);
    Q_INVOKABLE void setDiscordRpcSettings(bool enabled, bool showIdle, bool showInstanceName);
    Q_INVOKABLE void setDiscordUiContext(const QString& section,
                                         const QString& detail = QString(),
                                         const QString& extra = QString());
    Q_INVOKABLE void installProjectToSelected(const QString& platform,
                                              const QString& projectId,
                                              const QString& projectType,
                                              const QString& title);
    Q_INVOKABLE void installOrUpdateProject(const QString& platform,
                                            const QString& projectId,
                                            const QString& projectType,
                                            const QString& title,
                                            const QString& slug,
                                            const QString& oldFileName,
                                            const QString& iconUrl = QString());
    Q_INVOKABLE void installModpackFromHub(const QString& platform,
                                           const QString& projectId,
                                           const QString& mcVersionFilter,
                                           const QString& iconUrl = QString(),
                                           const QString& title = QString());
    Q_INVOKABLE void cancelActiveDownload();
    Q_INVOKABLE void importModpackFile(const QString& fileUrlOrPath);
    Q_INVOKABLE void fetchProjectDetails(const QString& platform,
                                         const QString& projectId,
                                         const QString& fallbackTitle = QString(),
                                         const QString& fallbackIconKey = QString(),
                                         const QString& fallbackType = QStringLiteral("mod"));
    Q_INVOKABLE void fetchVersionChangelog(const QString& platform,
                                           const QString& projectId,
                                           const QString& versionId,
                                           const QString& projectTitle = QString(),
                                           const QString& versionNumber = QString(),
                                           const QString& iconKey = QString(),
                                           const QString& author = QString(),
                                           const QString& projectType = QStringLiteral("mod"));
    Q_INVOKABLE void installSpecificProjectVersion(const QString& platform,
                                                   const QString& projectId,
                                                   const QString& projectType,
                                                   const QString& versionId,
                                                   const QString& title,
                                                   const QString& slug,
                                                   const QString& iconUrl = QString());

    Q_INVOKABLE void startMicrosoftBrowserLogin();
    Q_INVOKABLE void startMicrosoftLogin();
    Q_INVOKABLE void cancelMicrosoftLogin();
    Q_INVOKABLE void addOfflineAccount(const QString& username);
    Q_INVOKABLE void selectAccount(const QString& id);
    Q_INVOKABLE void removeAccount(const QString& id);
    Q_INVOKABLE void copyToClipboard(const QString& text);

    Q_INVOKABLE void uploadAndEquipSkin(const QString& fileUrlOrPath, bool slim);
    Q_INVOKABLE void importSkinFromUsername(const QString& mcUsername);
    Q_INVOKABLE void equipWardrobeSkin(const QString& pngPath, bool slim);
    Q_INVOKABLE void equipPresetSkin(const QString& presetId);
    Q_INVOKABLE void removeWardrobeSkin(const QString& skinId);
    Q_INVOKABLE void equipCape(const QString& capeId);
    Q_INVOKABLE void refreshOwnedCapes();

    Q_INVOKABLE void saveSettings(const QString& clientId,
                                  const QString& cfApiKey,
                                  int ramMb,
                                  const QString& customJava,
                                  bool showSnapshots,
                                  const QString& dependencyPolicy = QString());
    Q_INVOKABLE void setLauncherBehavior(const QString& onLaunchBehavior,
                                         bool refocusOnExit,
                                         bool showPlaytime,
                                         bool autoOpenLogsOnCrash,
                                         bool showSnapshots,
                                         const QString& dependencyPolicy);
    Q_INVOKABLE void setGlobalSnapshotSettings(bool autoBeforeUpdates,
                                               int maxAutoSnapshots,
                                               bool backupJars,
                                               const QString& storageMode = QString());
    Q_INVOKABLE void setGlobalSnapshotIgnorePatterns(const QString& patterns);
    Q_INVOKABLE void resetGlobalSnapshotIgnorePatterns();
    Q_INVOKABLE QString defaultSnapshotIgnorePatterns() const;
    Q_INVOKABLE void setGlobalServerSnapshotSettings(bool autoBeforeUpdates,
                                                     int maxAutoSnapshots,
                                                     bool backupJars,
                                                     const QString& storageMode = QString());
    Q_INVOKABLE void setGlobalServerSnapshotIgnorePatterns(const QString& patterns);
    Q_INVOKABLE void resetGlobalServerSnapshotIgnorePatterns();
    Q_INVOKABLE QString defaultServerSnapshotIgnorePatterns() const;

    // Git-Style Instance Snapshots & Config Diffing
    Q_INVOKABLE void setSnapshotTargetMode(bool isServer);
    Q_INVOKABLE void refreshInstanceSnapshots();
    Q_INVOKABLE void createInstanceSnapshot(const QString& label = QString());
    Q_INVOKABLE void createInstanceSnapshotWithOptions(const QString& label,
                                                       const QString& instanceIgnoreRules,
                                                       bool saveIgnoreToInstance);
    Q_INVOKABLE bool toggleSnapshotIgnorePath(const QString& relPath, bool isDir);
    Q_INVOKABLE QVariantList listSnapshotIgnorableItems() const;
    Q_INVOKABLE bool isSnapshotPathIgnored(const QString& relPath, bool isDir) const;
    Q_INVOKABLE bool renameInstanceSnapshot(const QString& snapshotId, const QString& newLabel);
    Q_INVOKABLE bool deleteInstanceSnapshot(const QString& snapshotId);
    Q_INVOKABLE QVariantMap computeSnapshotDiff(const QString& baseSnapshotId,
                                                const QString& targetSnapshotId = QString());
    Q_INVOKABLE QVariantMap computeSnapshotCommitDiff(const QString& snapshotId);
    Q_INVOKABLE QVariantMap computeSnapshotFileDiff(const QString& baseSnapshotId,
                                                    const QString& targetSnapshotId,
                                                    const QString& relPath);
    Q_INVOKABLE bool restoreSnapshotFile(const QString& snapshotId, const QString& relPath);
    Q_INVOKABLE bool restoreSnapshotFileChanges(const QString& snapshotId,
                                                const QString& relPath,
                                                const QVariantList& changeIds);
    Q_INVOKABLE void rollbackInstanceSnapshot(const QString& snapshotId,
                                              bool restoreMods,
                                              bool restoreConfigs,
                                              bool createRevertCommit = false);
    Q_INVOKABLE void recoverPendingCheckout(bool resumeTarget);
    Q_INVOKABLE void dismissPendingCheckoutJournal();

    // GitHub Remote Instance Sync
    Q_INVOKABLE void startGithubDeviceLogin();
    Q_INVOKABLE void cancelGithubDeviceLogin();
    Q_INVOKABLE void signOutGithub();
    Q_INVOKABLE void createGithubSyncRepoAndSetOrigin(const QString& repoName, bool isPrivate);
    Q_INVOKABLE void setSelectedInstanceSyncOrigin(const QString& originUrl, bool autoSync);
    Q_INVOKABLE void setSelectedInstanceSyncAuto(bool autoSync);
    Q_INVOKABLE void setSelectedInstanceSyncMode(const QString& syncMode);
    Q_INVOKABLE void disconnectSelectedInstanceSyncOrigin();
    Q_INVOKABLE void analyzeSelectedInstanceForSync();
    Q_INVOKABLE void pushSelectedInstanceToOrigin(const QString& commitMessage,
                                                  const QStringList& includedModFiles,
                                                  const QStringList& includedConfigPaths,
                                                  bool includeFullShare = true);
    Q_INVOKABLE void pullInstanceFromOrigin(const QString& instanceId = QString());
    Q_INVOKABLE void previewSelectedInstancePull(const QString& syncMode = QString());
    Q_INVOKABLE void pullInstanceFromOriginWithConfigs(const QString& instanceId,
                                                       const QStringList& overrideConfigPaths,
                                                       const QString& syncMode = QString());
    Q_INVOKABLE void checkAllSyncOriginUpdates();
    Q_INVOKABLE void refreshSelectedInstanceSyncStatus();
    Q_INVOKABLE void previewGithubOriginForImport(const QString& originUrl);
    Q_INVOKABLE void clearGithubImportPreview();
    Q_INVOKABLE void createInstanceFromGithubOrigin(const QString& originUrl,
                                                    const QString& branch,
                                                    const QString& instanceName,
                                                    const QString& mcVersion,
                                                    const QString& loader,
                                                    const QString& loaderVersion,
                                                    int ramMb,
                                                    const QString& group,
                                                    bool useFullManifest,
                                                    bool autoSync);

    // Blaze Bar Overlay & Streamer Privacy Mode
    Q_INVOKABLE QVariantList scratchpadTargets(bool inGame) const;
    Q_INVOKABLE QVariantMap materialOverlayTarget() const;
    Q_INVOKABLE bool pasteScratchpad(const QString& text, bool openChat);
    Q_INVOKABLE void toggleBlazeBar();
    Q_INVOKABLE void showBlazeBar(const QString& tab = QString());
    Q_INVOKABLE void hideBlazeBar();
    Q_INVOKABLE void setBlazeBarEnabled(bool enabled);
    Q_INVOKABLE void setBlazeBarEdge(const QString& edge);
    Q_INVOKABLE void setBlazeBarDimPercent(int percent);
    Q_INVOKABLE bool setBlazeBarHotkeys(const QString& barHotkey, const QString& privHotkey);
    Q_INVOKABLE void togglePrivacyMode();
    Q_INVOKABLE void setPrivacyMode(bool enabled);
    Q_INVOKABLE QString sanitizePrivacyText(const QString& text) const;
    Q_INVOKABLE void focusMainLauncherWindow();
    Q_INVOKABLE void copyLatestScreenshot();
    Q_INVOKABLE void setMemoryAndWindowDefaults(int minRamMb,
                                                int maxRamMb,
                                                const QString& extraJvmArgs,
                                                bool fullscreen,
                                                bool customWindowSize,
                                                int windowWidth,
                                                int windowHeight);
    Q_INVOKABLE void setGlobalLaunchHooks(const QString& preLaunchCmd,
                                          const QString& wrapperCmd,
                                          const QString& postExitCmd);
    Q_INVOKABLE void setJavaOverride(const QString& customJava);
    Q_INVOKABLE void setPlatformKeys(const QString& clientId, const QString& cfApiKey);
    Q_INVOKABLE void rescanJava();
    Q_INVOKABLE void refreshVersions();
    Q_INVOKABLE void openDataDir();
    Q_INVOKABLE void openUrl(const QString& url);
    Q_INVOKABLE void clearLogs();
    Q_INVOKABLE void clearError();
    Q_INVOKABLE void clearNotice();
    Q_INVOKABLE void trimUiMemory(bool clearPortraits = false);
    Q_INVOKABLE void clearProjectDetailsCache();

    Q_INVOKABLE void selectServer(const QString& id);
    Q_INVOKABLE void fetchServerPlatformVersions(const QString& platform);
    Q_INVOKABLE void createServer(const QString& name,
                                  const QString& platform,
                                  const QString& mcVersion,
                                  int ramMb,
                                  int port,
                                  bool eulaAccepted,
                                  const QString& networkMode = QStringLiteral("playit"));
    Q_INVOKABLE void deleteSelectedServer();
    Q_INVOKABLE void saveSelectedServerConfig(const QVariantMap& cfg);
    Q_INVOKABLE void saveSelectedServerAllProperties(const QVariantMap& props, const QVariantMap& meta);
    Q_INVOKABLE void setSelectedServerIcon(const QString& fileUrlOrPath);
    Q_INVOKABLE void clearSelectedServerIcon();
    Q_INVOKABLE QVariantList listServerFiles(const QString& relDir = QString()) const;
    Q_INVOKABLE QString readServerTextFile(const QString& relPath) const;
    Q_INVOKABLE bool writeServerTextFile(const QString& relPath, const QString& content);
    Q_INVOKABLE bool createServerFolder(const QString& relDir, const QString& folderName);
    Q_INVOKABLE bool deleteServerFile(const QString& relPath);
    Q_INVOKABLE void openServerPathInOs(const QString& relPath);
    Q_INVOKABLE QVariantList listServerLogFiles() const;
    Q_INVOKABLE QString readServerLogFile(const QString& fileName) const;
    Q_INVOKABLE void startSelectedServer();
    Q_INVOKABLE void stopServerGracefully();
    Q_INVOKABLE void killServer();
    Q_INVOKABLE void startPlayitTunnel();
    Q_INVOKABLE void stopPlayitTunnel();
    Q_INVOKABLE void dismissPlayitError();
    Q_INVOKABLE void resetPlayitAccount();
    Q_INVOKABLE void openPlayitClaimUrl();
    Q_INVOKABLE void reuseExistingPlayitTunnel(const QString& tunnelId);
    Q_INVOKABLE void setSelectedServerNetworkMode(const QString& mode);
    Q_INVOKABLE void refreshServerNetworkInfo();
    Q_INVOKABLE void startPortForwarding();
    Q_INVOKABLE void stopPortForwarding();
    Q_INVOKABLE void dismissPortForwardBanner();
    Q_INVOKABLE void createPlayitVoiceTunnel();
    Q_INVOKABLE void setHideServerNetworkGuide(bool hide);
    Q_INVOKABLE void setAutoReusePlayitTunnel(bool enabled);
    Q_INVOKABLE void sendServerCommand(const QString& command);
    Q_INVOKABLE void clearServerLogs();
    Q_INVOKABLE void openServerSubfolder(const QString& subfolder);

    // Phase 1 Server Maker Overhaul: Instance-to-Server, Crash Auto-Fix, Players, Mods/Plugins, Server Snapshots
    Q_INVOKABLE void analyzeInstanceForServer(const QString& instanceId);
    Q_INVOKABLE void createServerFromInstance(const QString& instanceId,
                                              const QString& serverName,
                                              int ramMb,
                                              int port,
                                              bool eulaAccepted,
                                              bool copyConfigs,
                                              const QStringList& includedModFiles,
                                              const QString& networkMode = QStringLiteral("playit"),
                                              bool autoSyncFromInstance = false,
                                              const QString& sourceWorldFolder = QString());
    Q_INVOKABLE void syncSelectedServerFromSourceInstance(bool copyConfigs,
                                                          const QStringList& includedModFiles);
    Q_INVOKABLE void disableCrashModAndRestart();
    Q_INVOKABLE void dismissServerCrashAlert();
    Q_INVOKABLE void refreshSelectedServerPlayers();
    Q_INVOKABLE void serverPlayerAction(const QString& action,
                                        const QString& username,
                                        const QString& reason = QString());
    Q_INVOKABLE void refreshSelectedServerContent();
    Q_INVOKABLE void toggleServerContentItem(const QString& fileName);
    Q_INVOKABLE void toggleServerContentPin(const QString& fileName);
    Q_INVOKABLE void deleteServerContentItem(const QString& fileName);
    Q_INVOKABLE void bulkSetServerContentEnabled(const QStringList& fileNames, bool enabled);
    Q_INVOKABLE void bulkDeleteServerContent(const QStringList& fileNames);
    Q_INVOKABLE void bulkUpdateServerContent(const QStringList& fileNames);
    Q_INVOKABLE void updateAllServerContent();
    Q_INVOKABLE void syncSelectedServerContent();
    Q_INVOKABLE void importServerContentFile(const QString& fileUrlOrPath);
    Q_INVOKABLE void saveSelectedServerSnapshotSettings(const QVariantMap& cfg);
    Q_INVOKABLE bool toggleServerSnapshotIgnorePath(const QString& relPath, bool isDir);
    Q_INVOKABLE void refreshServerSnapshots();
    Q_INVOKABLE void createServerSnapshot(const QString& label);
    Q_INVOKABLE void rollbackServerSnapshot(const QString& snapshotId);
    Q_INVOKABLE void deleteServerSnapshot(const QString& snapshotId);
    Q_INVOKABLE QVariantMap computeServerSnapshotDiff(const QString& snapshotId) const;
    Q_INVOKABLE void searchServerHub(const QString& query,
                                     const QString& sortBy = QStringLiteral("downloads"),
                                     int page = 1,
                                     bool filterVersion = true);
    Q_INVOKABLE void installServerHubProject(const QString& projectId,
                                             const QString& title,
                                             const QString& slug,
                                             const QString& iconUrl = QString(),
                                             const QString& author = QString(),
                                             const QString& specificVersionId = QString());

signals:
    void stateChanged();
    void launchProgressChanged();
    void contentChanged();
    void contentSyncingChanged();
    void filesChanged();
    void instanceLogsChanged();
    void crashAnalysisChanged();
    void snapshotsChanged();
    void modpackVersionsChanged();
    void loaderVersionsChanged();
    void worldsChanged();
    void worldBackupsChanged();
    void externalImportChanged();
    void storageChanged();
    void authChanged();
    void skinsChanged();
    void appearanceStateChanged();
    void appearanceResult(bool success, const QString& message);
    void modsChanged();
    void projectDetailsChanged();
    void versionChangelogChanged();
    void itemVersionsChanged();
    void datapacksChanged();
    void screenshotsChanged();
    void schematicsChanged();
    void settingsChanged();
    void settingsProfilesChanged();
    void logsChanged();
    void serversChanged();
    void serverLogsChanged();
    void serverTelemetryChanged();
    void serverPlayersChanged();
    void serverContentChanged();
    void serverAnalysisChanged();
    void serverSnapshotsChanged();
    void serverHubChanged();
    void serverPlatformVersionsChanged();
    void serverTunnelChanged();
    void githubSyncChanged();
    void blazeBarChanged();
    void pinDisplayChanged();
    void pinPositionChanged();
    void hudEditingChanged();
    void privacyModeChanged();
    void requestAuthModal();
    void requestMinimizeWindow();
    void requestRefocusWindow();
    void requestOpenConsoleTab();
    void requestOpenCrashDiagnosisModal();
    void authSucceeded();
    void dependencyPromptReady(const QVariantMap& promptData);

private:
    struct PendingInstallJob {
        bool valid = false;
        std::string instance_id;
        std::string instance_name;
        std::string mc_version;
        std::string loader;
        std::filesystem::path game_dir;
        std::string platform;
        std::string project_id;
        std::string project_type;
        std::string version_id;
        std::string title;
        std::string slug;
        std::string old_file_name;
        std::string icon_url;
        bool override_pin = false;
        bool pin_after_install = false;
        std::vector<mods::MissingDependencyInfo> missing_deps;
    };

    void ExecuteInstallJob(const PendingInstallJob& job, bool include_deps);
    void AppendLog(const std::string& line, const std::string& instance_id = "");
    void AppendServerLog(const std::string& line, const std::string& server_id = {});
    void FlushPendingLogs();
    bool IsInstanceRunning(const std::string& id) const;
    void UpdateRunningStatusText();
    void UpdateDiscordPresence();
    void RefreshSkinPreview(bool clear_portrait_cache = true);
    bool AcceptAppearanceResult(const auth::Account& account, bool success);
    void QueueSkinEquip(const QString& source, bool slim);
    void FlushPendingSkinEquip();
    void FlushPendingCapeEquip();
    void LoadTrackedContentFast();
    void RebuildContentCache();
    void SyncInstalledContentAsync();
    void AutoSyncLinkedServersForInstance(const std::string& instance_id,
                                          const std::vector<std::string>& removed_files = {});
    void BackfillModpackIconsAsync();
    void CheckAllModpackUpdatesAsync();
    void CheckAllSyncOriginUpdatesAsync();
    void StartBatchContentUpdate(const std::string& category_filter,
                                 const std::set<std::string>& only_files_lower);
    void LoadSelectedInstanceLogContent();
    void RunCrashAnalysisAsync(const std::string& instance_id,
                               const QString& source_label,
                               const std::string& log_text,
                               int exit_code,
                               bool open_modal_on_crash = false);
    void RefreshManifestAsync(bool force_online);
    void StartLaunchWorkflow(const std::string& instance_id,
                             const std::string& quick_play_world = "",
                             bool launch_after = true,
                             const std::string& quick_play_multiplayer = "");
    void PingScannedServersAsync();

    PlayerHeadProvider* head_provider_ = nullptr;
    QQmlEngine* qml_engine_ = nullptr;

    auth::AccountStore accounts_;
    instances::InstanceManager instances_;
    instances::SettingsProfileManager settings_profiles_;
    core::DiscordRpcClient discord_rpc_;
    int64_t discord_launcher_start_ts_ = 0;
    int64_t discord_play_start_ts_ = 0;
    std::string discord_ui_section_ = "home";
    std::string discord_ui_detail_;
    std::string discord_ui_extra_;
    mojang::VersionManifest manifest_;
    std::vector<mojang::JavaRuntime> java_runtimes_;
    std::vector<mojang::InstanceWorldsGroup> world_groups_;
    servers::ServerManager servers_;
    std::unordered_map<std::string, std::shared_ptr<proc::ProcessRunner>> running_processes_;
    std::unordered_map<std::string, QStringList> live_instance_logs_;
    proc::ProcessRunner server_process_;

    std::atomic<bool> cancel_download_{false};
    std::atomic<bool> cancel_auth_{false};
    std::atomic<bool> cancel_server_{false};
    std::thread manifest_thread_;
    std::thread java_thread_;
    std::thread launch_thread_;
    std::thread auth_thread_;
    std::thread mods_thread_;
    std::thread search_thread_;
    std::thread modpack_versions_thread_;
    std::thread modpack_update_check_thread_;
    std::thread loader_versions_thread_;
    std::thread details_thread_;
    std::thread version_changelog_thread_;
    std::thread item_versions_thread_;
    std::thread content_sync_thread_;
    std::thread icon_backfill_thread_;
    std::thread skins_thread_;
    std::thread server_thread_;
    std::thread worlds_thread_;
    std::thread worlds_scan_thread_;
    std::thread worlds_ping_thread_;
    uint64_t worlds_ping_gen_ = 0;
    std::thread screenshots_thread_;
    std::thread external_import_thread_;
    std::thread storage_thread_;
    std::thread crash_analysis_thread_;
    std::thread quick_dep_thread_;
    uint64_t crash_analysis_gen_ = 0;
    bool crash_analysis_busy_ = false;
    QVariantMap crash_diagnosis_;

    struct PendingLogEntry {
        std::string line;
        std::string instance_id;
    };
    std::mutex pending_logs_mutex_;
    std::vector<PendingLogEntry> pending_logs_;
    std::vector<PendingLogEntry> pending_server_logs_;
    std::atomic<bool> log_flush_scheduled_{false};
    QTimer log_flush_timer_;

    bool worlds_scan_in_flight_ = false;
    bool pending_worlds_rescan_ = false;
    bool worlds_ping_in_flight_ = false;
    bool pending_worlds_ping_ = false;
    uint64_t screenshots_gen_ = 0;
    bool screenshots_in_flight_ = false;
    bool pending_screenshots_rescan_ = false;

    QString launching_instance_id_;
    QString running_server_id_;
    bool server_running_ = false;
    bool server_busy_ = false;
    QString server_status_;
    std::unordered_map<std::string, QStringList> server_logs_by_id_;
    QVariantMap server_telemetry_;
    QStringList server_online_players_;
    QVariantMap server_players_state_;
    QVariantList server_content_items_;
    QVariantMap server_crash_mod_alert_;
    QVariantList server_instance_analysis_;
    bool server_analysis_busy_ = false;
    QVariantList server_snapshots_;
    QString server_snapshots_storage_label_;
    bool server_snapshots_busy_ = false;
    QVariantList server_hub_results_;
    bool server_hub_busy_ = false;
    int server_hub_total_hits_ = 0;
    QString server_hub_installing_id_;
    QString server_hub_error_;
    bool server_content_syncing_ = false;
    bool server_content_updating_ = false;
    struct ServerUpdateInfo {
        bool has_update = false;
        std::string latest_version_id;
        std::string latest_version_number;
    };
    std::unordered_map<std::string, ServerUpdateInfo> server_updates_by_key_;
    int server_icon_rev_ = 1;
    bool server_ready_for_players_ = false;
    int64_t server_started_epoch_sec_ = 0;
    QTimer server_stats_timer_;
    std::thread server_aux_thread_;
    std::thread server_snap_thread_;
    std::thread server_hub_thread_;
    std::thread server_hub_install_thread_;
    std::thread server_content_sync_thread_;
    std::thread auto_sync_servers_thread_;
    bool auto_sync_servers_in_flight_ = false;
    struct PendingAutoSyncReq {
        std::string instance_id;
        std::vector<std::string> removed_files;
    };
    std::vector<PendingAutoSyncReq> pending_auto_sync_reqs_;
    QStringList server_platform_versions_;
    bool server_platform_versions_busy_ = false;
    QString server_platform_versions_platform_;
    QString server_platform_versions_error_;
    bool server_platform_versions_in_flight_ = false;
    QString server_platform_versions_pending_;
    std::unordered_map<std::string, QStringList> server_platform_versions_cache_;
    std::thread server_platform_versions_thread_;
    void StartFetchServerPlatformVersions(const QString& platform);

    // Phase 2: Managed playit.gg public tunnel state
    proc::ProcessRunner playit_process_;
    std::atomic<bool> cancel_playit_{false};
    std::thread playit_thread_;
    QString server_tunnel_state_ = QStringLiteral("offline");
    QString server_tunnel_status_;
    QString server_tunnel_address_;
    QString server_tunnel_claim_url_;
    QString server_tunnel_error_;
    bool server_tunnel_linked_ = false;
    bool server_tunnel_is_guest_ = false;
    QString server_tunnel_server_id_;
    QVariantList server_tunnel_existing_tunnels_;

    // Phase 2: Direct Port Forwarding (UPnP / NAT-PMP), CGNAT, LAN/Tailscale & Voice Chat UDP
    std::atomic<bool> cancel_port_forward_{false};
    std::thread port_forward_thread_;
    std::thread voice_tunnel_thread_;
    std::mutex port_mappings_mutex_;
    std::vector<servers::PortForwardMapping> active_port_mappings_;
    QString server_lan_ip_;
    QString server_gateway_ip_;
    QString server_tailscale_ip_;
    QString server_public_ip_;
    QString server_router_wan_ip_;
    QString port_forward_state_ = QStringLiteral("idle"); // "idle", "mapping", "mapped", "cgnat", "unavailable"
    QString port_forward_method_;
    QString port_forward_status_;
    QString port_forward_error_;
    QString port_forward_server_id_;
    bool server_cgnat_detected_ = false;
    bool server_voice_detected_ = false;
    QString server_voice_plugin_name_;
    int server_voice_udp_port_ = 0;
    bool server_voice_udp_mapped_ = false;
    bool server_voice_tunnel_busy_ = false;
    QString server_voice_tunnel_error_;
    std::vector<std::string> server_session_logs_;
    std::mutex server_session_logs_mutex_;
    struct SkinSelection {
        QString source;
        bool slim;
        std::string account;
        bool operator==(const SkinSelection&) const = default;
    };
    QString active_skin_path_ = QStringLiteral("preset:steve");
    std::optional<SkinSelection> pending_skin_;
    QTimer skin_debounce_timer_;
    QTimer cape_debounce_timer_;
    QString pending_cape_id_;
    std::string pending_cape_account_;
    bool has_pending_cape_ = false;
    bool skins_busy_ = false;
    int skin_revision_ = 1;

    bool is_busy_ = false;
    bool worlds_busy_ = false;
    QString worlds_status_;
    std::vector<instances::DetectedLauncher> detected_launchers_;
    std::vector<instances::ExternalInstanceInfo> external_instances_;
    bool external_import_busy_ = false;
    QString external_import_status_;
    bool storage_relocating_ = false;
    QString storage_relocate_status_;
    int storage_relocate_progress_ = 0;
    QString status_text_ = QStringLiteral("Ready to play");
    QString error_banner_;
    QString notice_banner_;
    QString pixel_font_family_ = QStringLiteral("Minecraft Seven");
    QString mono_font_family_ = QStringLiteral("Consolas");
    QString classic_font_family_ = QStringLiteral("IBM Plex Sans");
    QString modern_font_family_ = QStringLiteral("Rubik");
    QString pending_cli_launch_id_;
    int progress_pct_ = 0;
    QString manifest_status_ = QStringLiteral("Loading Mojang versions...");

    bool auth_in_progress_ = false;
    QString auth_user_code_;
    QString auth_url_ = QStringLiteral("https://www.microsoft.com/link");
    QString auth_status_;
    QString auth_error_;

    QString settings_notice_;
    QString current_files_subpath_;
    QStringList instance_log_files_;
    QString selected_instance_log_file_;
    QStringList instance_log_lines_;
    QVariantList modpack_versions_;
    uint64_t modpack_versions_gen_ = 0;
    bool modpack_versions_busy_ = false;
    bool pending_modpack_versions_refresh_ = false;

    struct ModpackUpdateInfo {
        bool has_update = false;
        std::string latest_version_id;
        std::string latest_version_name;
        std::string latest_mc_version;
    };
    std::unordered_map<std::string, ModpackUpdateInfo> modpack_updates_;

    struct PendingLoaderVerReq {
        QString loader;
        QString mc_version;
    };
    QStringList available_loader_versions_;
    QString loader_versions_error_;
    uint64_t loader_versions_gen_ = 0;
    bool loader_versions_busy_ = false;
    bool has_pending_loader_versions_ = false;
    PendingLoaderVerReq pending_loader_versions_;
    void StartFetchLoaderVersions(const PendingLoaderVerReq& req);

    QVariantList mod_search_results_;
    struct PendingSearchReq {
        QString platform;
        QString query;
        QString project_type;
        QString mc_version;
        QString loader;
        QString sort_by;
        int page = 1;
        QStringList categories;
        QString environment;
    };
    uint64_t search_gen_ = 0;
    bool search_in_flight_ = false;
    bool has_pending_search_ = false;
    PendingSearchReq pending_search_;
    int mods_page_ = 1;
    int mods_total_pages_ = 1;
    int mods_total_hits_ = 0;
    void StartSearchRequest(const PendingSearchReq& req);
    QVariantList cached_mods_list_;
    QVariantList cached_rpacks_list_;
    QVariantList cached_shaders_list_;
    QVariantList cached_screenshots_list_;
    std::vector<mods::InstalledContentMeta> tracked_content_;
    mods::ModPlatform::ModpackFileMap modpack_managed_files_;
    std::string tracked_content_instance_id_;
    uint64_t content_sync_gen_ = 0;
    bool content_sync_in_flight_ = false;
    bool pending_content_resync_ = false;
    bool mods_busy_ = false;
    bool download_active_ = false;
    int mods_progress_ = 0;
    QString mods_activity_title_;
    QString busy_project_id_;
    QString busy_version_id_;
    QString mods_status_;
    QString mods_error_;

    struct PendingDetailsReq {
        QString platform;
        QString project_id;
        QString fallback_title;
        QString fallback_icon_key;
        QString fallback_type;
    };
    QVariantMap project_details_raw_;
    uint64_t details_gen_ = 0;
    bool details_in_flight_ = false;
    bool has_pending_details_ = false;
    PendingDetailsReq pending_details_;
    PendingInstallJob pending_install_job_;
    bool project_details_busy_ = false;
    QString project_details_error_;

    struct PendingVersionChangelogReq {
        QString platform;
        QString project_id;
        QString version_id;
        QString project_title;
        QString version_number;
        QString icon_key;
        QString author;
        QString project_type;
    };
    QVariantMap version_changelog_;
    uint64_t version_changelog_gen_ = 0;
    bool version_changelog_in_flight_ = false;
    bool has_pending_version_changelog_ = false;
    PendingVersionChangelogReq pending_version_changelog_;
    bool version_changelog_busy_ = false;
    QString version_changelog_error_;

    struct PendingItemVersionsReq {
        QString platform;
        QString project_id;
        QString project_type;
        QString current_version_id;
    };
    QVariantList item_versions_;
    uint64_t item_versions_gen_ = 0;
    bool item_versions_in_flight_ = false;
    bool has_pending_item_versions_ = false;
    PendingItemVersionsReq pending_item_versions_;
    bool item_versions_busy_ = false;
    QString item_versions_error_;
    void StartFetchItemVersions(const PendingItemVersionsReq& req);
    void EffectiveSnapshotSettingsFor(const instances::Instance& inst,
                                      bool& out_auto,
                                      int& out_max_auto,
                                      bool& out_backup_jars) const;
    std::string EffectiveSnapshotIgnorePatternsFor(const instances::Instance& inst) const;
    void TryAutoSnapshot(const instances::Instance& inst,
                         const std::string& label,
                         const std::string& trigger);
    void EffectiveSnapshotSettingsForServer(const servers::ServerInstance& srv,
                                            bool& out_auto,
                                            int& out_max_auto,
                                            bool& out_backup_jars) const;
    std::string EffectiveSnapshotIgnorePatternsForServer(const servers::ServerInstance& srv) const;
    bool TryAutoSnapshotServer(const servers::ServerInstance& srv,
                               const std::string& label,
                               const std::string& trigger);

    struct SnapshotTargetInfo {
        bool valid = false;
        bool is_server = false;
        std::string id;
        std::string name;
        std::filesystem::path game_dir;
        instances::SnapshotRuntimeState runtime;
        bool is_running = false;
        std::string ignore_patterns;
        bool backup_jars = true;
        int max_auto = 15;
    };
    SnapshotTargetInfo ResolveSnapshotTarget() const;

    QVariantList instance_snapshots_;
    QString head_snapshot_id_;
    QString instance_snapshots_storage_label_;
    QVariantMap pending_checkout_journal_;
    bool snapshots_busy_ = false;
    bool snapshot_target_is_server_ = false;
    std::thread snapshot_thread_;

    // GitHub Remote Instance Sync state
    instances::GitHubAccount github_account_;
    std::atomic<bool> cancel_github_auth_{false};
    std::atomic<bool> cancel_sync_{false};
    std::thread github_auth_thread_;
    std::thread sync_thread_;
    std::thread sync_analyze_thread_;
    std::thread sync_update_check_thread_;
    std::thread sync_preview_thread_;
    std::thread sync_local_check_thread_;
    std::thread sync_pull_preview_thread_;
    bool sync_local_check_busy_ = false;
    std::unordered_map<std::string, bool> local_sync_changes_by_id_;
    bool sync_pull_preview_busy_ = false;
    QVariantMap sync_pull_preview_;
    QString sync_pull_preview_error_;
    bool github_import_preview_busy_ = false;
    QVariantMap github_import_preview_;
    QString github_import_preview_error_;
    bool github_auth_busy_ = false;
    QString github_user_code_;
    QString github_verification_url_;
    QString github_auth_status_;
    QString github_auth_error_;
    bool sync_busy_ = false;
    QString sync_status_;
    QString sync_error_;
    bool sync_analyze_busy_ = false;
    QVariantList sync_mod_candidates_;
    QVariantList sync_config_candidates_;
    std::vector<instances::SyncModCandidate> raw_sync_mod_candidates_;
    struct SyncUpdateInfo {
        bool has_update = false;
        std::string message;
        std::string manifest_hash;
    };
    std::unordered_map<std::string, SyncUpdateInfo> sync_updates_;

    // Blaze Bar Overlay state
    GlobalHotkeyFilter* hotkey_filter_ = nullptr;
    QWindow* overlay_window_ = nullptr;
    bool blaze_bar_visible_ = false;
    bool hud_editing_ = false;
    bool bar_closing_ = false;
    bool bar_pending_restore_focus_ = false;
    double bar_slide_progress_ = 0.0;
    QVariantAnimation bar_slide_anim_;
    QString blaze_bar_active_tab_ = QStringLiteral("quick");
    void DeliverScratchpadPaste(uintptr_t hwnd);
    QString scratchpad_paste_;
    uint32_t scratchpad_pid_ = 0;
    bool scratchpad_open_chat_ = false;
    std::unordered_map<std::string, QString> scratchpad_servers_;
    void TrackScratchpadServer(const std::string& instance, const QString& line);
    std::string active_bar_instance_id_;
    uintptr_t prev_external_hwnd_ = 0;
    int blaze_bar_x_ = 0;
    int blaze_bar_y_ = 0;
    int blaze_bar_w_ = 504;
    int blaze_bar_h_ = 1080;
    int blaze_bar_hidden_log_x_ = 1920;
    int bar_px_target_x_ = 1416;
    int bar_px_hidden_x_ = 1920;
    int bar_px_y_ = 0;
    int scrim_px_x_ = 0;
    int scrim_px_y_ = 0;
    int scrim_px_w_ = 0;
    int scrim_px_h_ = 0;
    std::chrono::steady_clock::time_point bar_opened_at_{};
    void ApplyGlobalHotkeys();
    void UpdateBlazeBarGeometryAndScrim(uintptr_t target_hwnd);
    void HideBlazeBarInternal(bool restore_focus);

    QVariantList cached_schematics_list_;
    QStringList logs_;
};

} // namespace blaze::ui
