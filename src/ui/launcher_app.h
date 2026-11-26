#pragma once

#include "auth/microsoft_auth.h"
#include "core/process.h"
#include "instances/instance_manager.h"
#include "mojang/java_finder.h"
#include "mojang/version_manifest.h"
#include "ui/blaze_renderer.h"
#include "ui/hero_scene_3d.h"

#include <RmlUi/Core.h>
#include <RmlUi_Platform_GLFW.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

struct GLFWwindow;

namespace blaze::ui {

struct InstanceView {
    Rml::String id;
    Rml::String name;
    Rml::String mc_version;
    Rml::String loader;
    int ram_mb = 4096;
    Rml::String last_played;
    Rml::String badge;
    bool selected = false;
    bool running = false;
};

struct AccountView {
    Rml::String id;
    Rml::String username;
    Rml::String kind;
    Rml::String uuid_short;
    bool active = false;
};

struct JavaRuntimeView {
    Rml::String label;
    Rml::String path;
};

class LauncherApp {
public:
    LauncherApp() = default;
    ~LauncherApp();

    int Run();

private:
    bool InitWindowAndRml();
    void LoadFonts();
    bool SetupDataModel();
    void SyncViewsFromState();
    void UpdateActiveSkinPreview();

    // Main-thread UI task dispatch (safe from any worker thread)
    void PostToUi(std::function<void()> fn);
    void DrainUiQueue();
    void AppendLog(const std::string& line);

    // Async background workflows
    void RefreshManifestAsync(bool force_online);
    void RescanJavaAsync();
    void StartLaunchWorkflow(const std::string& instance_id);
    void StartMicrosoftLoginAsync();

    // RmlUi Event Callbacks
    void OnSetTab(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnSelectInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnPlaySelected(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnPlayInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnStopGame(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnOpenInstanceFolder(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnDeleteInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);

    void OnOpenNewInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnCloseNewInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnCreateInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);

    void OnOpenAuthModal(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnCloseAuthModal(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnStartMsLogin(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnCancelMsLogin(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnAddOfflineAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnSelectAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnRemoveAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);

    void OnSaveSettings(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnAdjustRam(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnRescanJava(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnRefreshVersions(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnOpenDataDir(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnClearLogs(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnOpenUrl(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);
    void OnToggleSnapshots(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args);

    // Core services
    auth::AccountStore accounts_;
    instances::InstanceManager instances_;
    mojang::VersionManifest manifest_;
    std::vector<mojang::JavaRuntime> java_runtimes_;
    proc::ProcessRunner game_process_;

    // Window / RmlUi / 3D Hero
    GLFWwindow* window_ = nullptr;
    int glfw_mods_ = 0;
    std::unique_ptr<SystemInterface_GLFW> sys_interface_;
    std::unique_ptr<BlazeRenderInterface> render_interface_;
    HeroScene3D hero_scene_;
    Rml::Context* rml_context_ = nullptr;
    Rml::ElementDocument* doc_ = nullptr;
    Rml::DataModelHandle model_;

    // Threading & cancellation
    std::mutex ui_queue_mutex_;
    std::queue<std::function<void()>> ui_queue_;
    std::atomic<bool> cancel_download_{false};
    std::atomic<bool> cancel_auth_{false};
    std::thread manifest_thread_;
    std::thread java_thread_;
    std::thread launch_thread_;
    std::thread auth_thread_;

    // Bound UI View State
    Rml::String active_tab_ = "home";
    Rml::String running_instance_id_;
    Rml::String selected_name_ = "Survival Vanilla";
    Rml::String selected_version_ = "1.21.4";
    Rml::String selected_loader_ = "Vanilla";
    int selected_ram_mb_ = 4096;

    Rml::String account_name_ = "Not Signed In";
    Rml::String account_type_ = "Click to add account";
    Rml::String account_uuid_ = "";
    bool has_account_ = false;

    bool is_busy_ = false;
    bool is_running_ = false;
    bool can_play_ = true;
    Rml::String status_text_ = "Ready to play";
    Rml::String error_banner_ = "";
    int progress_pct_ = 0;
    Rml::String progress_width_ = "0%";
    Rml::String manifest_status_ = "Loading versions...";

    // Modals & Inputs
    bool new_inst_open_ = false;
    Rml::String new_inst_name_ = "My World";
    Rml::String new_inst_version_ = "";
    int new_inst_ram_ = 4096;

    bool auth_modal_open_ = false;
    bool auth_in_progress_ = false;
    Rml::String auth_user_code_ = "";
    Rml::String auth_url_ = "https://www.microsoft.com/link";
    Rml::String auth_status_ = "";
    Rml::String auth_error_ = "";
    Rml::String offline_name_input_ = "BlazePlayer";

    // Settings
    Rml::String settings_client_id_ = "";
    int settings_ram_mb_ = 4096;
    Rml::String settings_java_path_ = "";
    bool settings_show_snapshots_ = false;
    Rml::String settings_notice_ = "";

    // Bound arrays
    std::vector<InstanceView> instance_views_;
    std::vector<AccountView> account_views_;
    std::vector<Rml::String> version_options_;
    std::vector<JavaRuntimeView> java_views_;
    std::vector<Rml::String> log_lines_;
};

} // namespace blaze::ui
