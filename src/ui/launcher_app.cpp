#include "ui/launcher_app.h"
#include "core/paths.h"
#include "mojang/downloader.h"

#include <GLFW/glfw3.h>
#include <RmlUi_Renderer_GL3.h>

#include <algorithm>
#include <filesystem>

namespace blaze::ui {

namespace {

constexpr int kInitialWidth = 1280;
constexpr int kInitialHeight = 760;

} // namespace

LauncherApp::~LauncherApp() {
    cancel_download_.store(true);
    cancel_auth_.store(true);
    game_process_.Stop();

    if (manifest_thread_.joinable()) manifest_thread_.join();
    if (java_thread_.joinable()) java_thread_.join();
    if (launch_thread_.joinable()) launch_thread_.join();
    if (auth_thread_.joinable()) auth_thread_.join();

    if (doc_) {
        doc_->Close();
        doc_ = nullptr;
    }
    if (rml_context_) {
        Rml::RemoveContext(rml_context_->GetName());
        rml_context_ = nullptr;
    }
    Rml::Shutdown();
    hero_scene_.Shutdown();
    render_interface_.reset();
    sys_interface_.reset();
    if (window_) {
        glfwDestroyWindow(window_);
        window_ = nullptr;
    }
    RmlGL3::Shutdown();
    glfwTerminate();
}

bool LauncherApp::InitWindowAndRml() {
    if (!glfwInit()) return false;

    glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 3);
    glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 3);
    glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_CORE_PROFILE);
    glfwWindowHint(GLFW_OPENGL_FORWARD_COMPAT, GLFW_TRUE);
    glfwWindowHint(GLFW_DOUBLEBUFFER, GLFW_TRUE);
    glfwWindowHint(GLFW_RESIZABLE, GLFW_TRUE);
    glfwWindowHint(GLFW_SCALE_TO_MONITOR, GLFW_TRUE);

    window_ = glfwCreateWindow(kInitialWidth, kInitialHeight, "Blaze Launcher", nullptr, nullptr);
    if (!window_) {
        glfwTerminate();
        return false;
    }

    glfwSetWindowSizeLimits(window_, 1020, 650, GLFW_DONT_CARE, GLFW_DONT_CARE);
    glfwMakeContextCurrent(window_);
    glfwSwapInterval(1);

    Rml::String gl_msg;
    if (!RmlGL3::Initialize(&gl_msg)) return false;

    sys_interface_ = std::make_unique<SystemInterface_GLFW>(window_);
    render_interface_ = std::make_unique<BlazeRenderInterface>();
    if (!(*render_interface_)) return false;

    if (!hero_scene_.Initialize(1120, 320)) {
        AppendLog("[WARN] 3D hero viewport failed to initialize; running UI-only mode.");
    }
    render_interface_->SetHeroScene(&hero_scene_);

    Rml::SetSystemInterface(sys_interface_.get());
    Rml::SetRenderInterface(render_interface_.get());
    if (!Rml::Initialise()) return false;

    int fb_w = kInitialWidth, fb_h = kInitialHeight;
    float dp_ratio = 1.0f;
    glfwGetFramebufferSize(window_, &fb_w, &fb_h);
    glfwGetWindowContentScale(window_, &dp_ratio, nullptr);
    render_interface_->SetViewport(fb_w, fb_h);

    rml_context_ = Rml::CreateContext("main", Rml::Vector2i(fb_w, fb_h));
    if (!rml_context_) return false;
    rml_context_->SetDensityIndependentPixelRatio(dp_ratio);

    LoadFonts();
    if (!SetupDataModel()) return false;

    // Bind GLFW input/window callbacks to this LauncherApp
    glfwSetWindowUserPointer(window_, this);
    glfwSetInputMode(window_, GLFW_LOCK_KEY_MODS, GLFW_TRUE);

    glfwSetKeyCallback(window_, [](GLFWwindow* w, int key, int /*scancode*/, int action, int mods) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (!app || !app->rml_context_) return;
        app->glfw_mods_ = mods;
        RmlGLFW::ProcessKeyCallback(app->rml_context_, key, action, mods);
    });
    glfwSetCharCallback(window_, [](GLFWwindow* w, unsigned int cp) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (app && app->rml_context_) RmlGLFW::ProcessCharCallback(app->rml_context_, cp);
    });
    glfwSetCursorEnterCallback(window_, [](GLFWwindow* w, int entered) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (app && app->rml_context_) RmlGLFW::ProcessCursorEnterCallback(app->rml_context_, entered);
    });
    glfwSetCursorPosCallback(window_, [](GLFWwindow* w, double x, double y) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (app && app->rml_context_) RmlGLFW::ProcessCursorPosCallback(app->rml_context_, w, x, y, app->glfw_mods_);
    });
    glfwSetMouseButtonCallback(window_, [](GLFWwindow* w, int btn, int action, int mods) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (!app || !app->rml_context_) return;
        app->glfw_mods_ = mods;
        RmlGLFW::ProcessMouseButtonCallback(app->rml_context_, btn, action, mods);
    });
    glfwSetScrollCallback(window_, [](GLFWwindow* w, double /*xoff*/, double yoff) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (app && app->rml_context_) RmlGLFW::ProcessScrollCallback(app->rml_context_, yoff, app->glfw_mods_);
    });
    glfwSetFramebufferSizeCallback(window_, [](GLFWwindow* w, int width, int height) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (!app || !app->rml_context_ || width <= 0 || height <= 0) return;
        app->render_interface_->SetViewport(width, height);
        RmlGLFW::ProcessFramebufferSizeCallback(app->rml_context_, width, height);
    });
    glfwSetWindowContentScaleCallback(window_, [](GLFWwindow* w, float xscale, float /*yscale*/) {
        auto* app = static_cast<LauncherApp*>(glfwGetWindowUserPointer(w));
        if (app && app->rml_context_) RmlGLFW::ProcessContentScaleCallback(app->rml_context_, xscale);
    });

    auto rml_path = paths::AssetsUiDir() / "blaze.rml";
    doc_ = rml_context_->LoadDocument(rml_path.string());
    if (!doc_) {
        AppendLog("[ERROR] Failed to load UI document: " + rml_path.string());
        return false;
    }
    doc_->Show();
    return true;
}

void LauncherApp::LoadFonts() {
    auto try_load = [](const std::filesystem::path& p, bool fallback = false) {
        std::error_code ec;
        if (std::filesystem::exists(p, ec)) {
            Rml::LoadFontFace(p.string(), fallback);
        }
    };

    // Custom bundled fonts if user drops any into assets/fonts/
    auto custom_fonts = paths::ExeDir() / "assets" / "fonts";
    std::error_code ec;
    if (std::filesystem::exists(custom_fonts, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(custom_fonts, ec)) {
            if (entry.path().extension() == ".ttf" || entry.path().extension() == ".otf") {
                Rml::LoadFontFace(entry.path().string());
            }
        }
    }

#ifdef _WIN32
    std::filesystem::path win_fonts("C:/Windows/Fonts");
    try_load(win_fonts / "segoeui.ttf");
    try_load(win_fonts / "segoeuib.ttf");
    try_load(win_fonts / "segoeuisl.ttf");
    try_load(win_fonts / "segoeuii.ttf");
    try_load(win_fonts / "bahnschrift.ttf");
    try_load(win_fonts / "CascadiaMono.ttf");
    try_load(win_fonts / "consola.ttf", true);
    try_load(win_fonts / "arial.ttf", true);
#endif
}

bool LauncherApp::SetupDataModel() {
    Rml::DataModelConstructor c = rml_context_->CreateDataModel("blaze");
    if (!c) return false;

    // Register structs BEFORE arrays of structs (required by RmlUi DataModelConstructor)
    if (auto h = c.RegisterStruct<InstanceView>()) {
        h.RegisterMember("id", &InstanceView::id);
        h.RegisterMember("name", &InstanceView::name);
        h.RegisterMember("mc_version", &InstanceView::mc_version);
        h.RegisterMember("loader", &InstanceView::loader);
        h.RegisterMember("ram_mb", &InstanceView::ram_mb);
        h.RegisterMember("last_played", &InstanceView::last_played);
        h.RegisterMember("badge", &InstanceView::badge);
        h.RegisterMember("selected", &InstanceView::selected);
        h.RegisterMember("running", &InstanceView::running);
    }
    if (auto h = c.RegisterStruct<AccountView>()) {
        h.RegisterMember("id", &AccountView::id);
        h.RegisterMember("username", &AccountView::username);
        h.RegisterMember("kind", &AccountView::kind);
        h.RegisterMember("uuid_short", &AccountView::uuid_short);
        h.RegisterMember("active", &AccountView::active);
    }
    if (auto h = c.RegisterStruct<JavaRuntimeView>()) {
        h.RegisterMember("label", &JavaRuntimeView::label);
        h.RegisterMember("path", &JavaRuntimeView::path);
    }

    c.RegisterArray<std::vector<InstanceView>>();
    c.RegisterArray<std::vector<AccountView>>();
    c.RegisterArray<std::vector<JavaRuntimeView>>();
    c.RegisterArray<std::vector<Rml::String>>();

    // Bind scalar properties
    c.Bind("active_tab", &active_tab_);
    c.Bind("selected_name", &selected_name_);
    c.Bind("selected_version", &selected_version_);
    c.Bind("selected_loader", &selected_loader_);
    c.Bind("selected_ram_mb", &selected_ram_mb_);

    c.Bind("account_name", &account_name_);
    c.Bind("account_type", &account_type_);
    c.Bind("account_uuid", &account_uuid_);
    c.Bind("has_account", &has_account_);

    c.Bind("is_busy", &is_busy_);
    c.Bind("is_running", &is_running_);
    c.Bind("can_play", &can_play_);
    c.Bind("status_text", &status_text_);
    c.Bind("error_banner", &error_banner_);
    c.Bind("progress_pct", &progress_pct_);
    c.Bind("progress_width", &progress_width_);
    c.Bind("manifest_status", &manifest_status_);

    c.Bind("new_inst_open", &new_inst_open_);
    c.Bind("new_inst_name", &new_inst_name_);
    c.Bind("new_inst_version", &new_inst_version_);
    c.Bind("new_inst_ram", &new_inst_ram_);

    c.Bind("auth_modal_open", &auth_modal_open_);
    c.Bind("auth_in_progress", &auth_in_progress_);
    c.Bind("auth_user_code", &auth_user_code_);
    c.Bind("auth_url", &auth_url_);
    c.Bind("auth_status", &auth_status_);
    c.Bind("auth_error", &auth_error_);
    c.Bind("offline_name_input", &offline_name_input_);

    c.Bind("settings_client_id", &settings_client_id_);
    c.Bind("settings_ram_mb", &settings_ram_mb_);
    c.Bind("settings_java_path", &settings_java_path_);
    c.Bind("settings_show_snapshots", &settings_show_snapshots_);
    c.Bind("settings_notice", &settings_notice_);

    // Bind arrays
    c.Bind("instances", &instance_views_);
    c.Bind("accounts", &account_views_);
    c.Bind("version_options", &version_options_);
    c.Bind("java_runtimes", &java_views_);
    c.Bind("logs", &log_lines_);

    // Bind event callbacks
    c.BindEventCallback("set_tab", &LauncherApp::OnSetTab, this);
    c.BindEventCallback("select_instance", &LauncherApp::OnSelectInstance, this);
    c.BindEventCallback("play_selected", &LauncherApp::OnPlaySelected, this);
    c.BindEventCallback("play_instance", &LauncherApp::OnPlayInstance, this);
    c.BindEventCallback("stop_game", &LauncherApp::OnStopGame, this);
    c.BindEventCallback("open_instance_folder", &LauncherApp::OnOpenInstanceFolder, this);
    c.BindEventCallback("delete_instance", &LauncherApp::OnDeleteInstance, this);

    c.BindEventCallback("open_new_instance", &LauncherApp::OnOpenNewInstance, this);
    c.BindEventCallback("close_new_instance", &LauncherApp::OnCloseNewInstance, this);
    c.BindEventCallback("create_instance", &LauncherApp::OnCreateInstance, this);

    c.BindEventCallback("open_auth_modal", &LauncherApp::OnOpenAuthModal, this);
    c.BindEventCallback("close_auth_modal", &LauncherApp::OnCloseAuthModal, this);
    c.BindEventCallback("start_ms_login", &LauncherApp::OnStartMsLogin, this);
    c.BindEventCallback("cancel_ms_login", &LauncherApp::OnCancelMsLogin, this);
    c.BindEventCallback("add_offline_account", &LauncherApp::OnAddOfflineAccount, this);
    c.BindEventCallback("select_account", &LauncherApp::OnSelectAccount, this);
    c.BindEventCallback("remove_account", &LauncherApp::OnRemoveAccount, this);

    c.BindEventCallback("save_settings", &LauncherApp::OnSaveSettings, this);
    c.BindEventCallback("adjust_ram", &LauncherApp::OnAdjustRam, this);
    c.BindEventCallback("rescan_java", &LauncherApp::OnRescanJava, this);
    c.BindEventCallback("refresh_versions", &LauncherApp::OnRefreshVersions, this);
    c.BindEventCallback("open_data_dir", &LauncherApp::OnOpenDataDir, this);
    c.BindEventCallback("clear_logs", &LauncherApp::OnClearLogs, this);
    c.BindEventCallback("open_url", &LauncherApp::OnOpenUrl, this);
    c.BindEventCallback("toggle_snapshots", &LauncherApp::OnToggleSnapshots, this);

    model_ = c.GetModelHandle();
    return static_cast<bool>(model_);
}

void LauncherApp::PostToUi(std::function<void()> fn) {
    std::lock_guard<std::mutex> lock(ui_queue_mutex_);
    ui_queue_.push(std::move(fn));
}

void LauncherApp::DrainUiQueue() {
    std::queue<std::function<void()>> batch;
    {
        std::lock_guard<std::mutex> lock(ui_queue_mutex_);
        std::swap(batch, ui_queue_);
    }
    while (!batch.empty()) {
        batch.front()();
        batch.pop();
    }
}

void LauncherApp::AppendLog(const std::string& line) {
    PostToUi([this, line]() {
        log_lines_.push_back(line);
        if (log_lines_.size() > 400) {
            log_lines_.erase(log_lines_.begin(), log_lines_.begin() + 100);
        }
        if (model_) model_.DirtyVariable("logs");
    });
}

void LauncherApp::SyncViewsFromState() {
    can_play_ = (!is_busy_ && !is_running_);

    // Instances
    instance_views_.clear();
    const auto* sel = instances_.SelectedInstance();
    for (const auto& inst : instances_.Instances()) {
        InstanceView v;
        v.id = inst.id;
        v.name = inst.name;
        v.mc_version = inst.mc_version;
        v.loader = inst.loader;
        v.ram_mb = inst.ram_mb;
        v.last_played = inst.last_played;
        v.badge = inst.badge;
        v.selected = (sel && sel->id == inst.id);
        v.running = (is_running_ && running_instance_id_ == inst.id);
        instance_views_.push_back(std::move(v));
    }

    if (sel) {
        selected_name_ = sel->name;
        selected_version_ = sel->mc_version;
        selected_loader_ = sel->loader;
        selected_ram_mb_ = sel->ram_mb;
    } else {
        selected_name_ = "No Instance";
        selected_version_ = "-";
        selected_loader_ = "Vanilla";
        selected_ram_mb_ = instances_.Config().default_ram_mb;
    }

    // Accounts
    account_views_.clear();
    const auto* active_acc = accounts_.ActiveAccount();
    for (const auto& acc : accounts_.Accounts()) {
        AccountView av;
        av.id = acc.id;
        av.username = acc.username;
        av.kind = acc.is_microsoft ? "Microsoft Account" : "Dev Offline";
        av.uuid_short = acc.uuid.size() >= 13 ? (acc.uuid.substr(0, 13) + "...") : acc.uuid;
        av.active = (active_acc && active_acc->id == acc.id);
        account_views_.push_back(std::move(av));
    }

    if (active_acc) {
        has_account_ = true;
        account_name_ = active_acc->username;
        account_type_ = active_acc->is_microsoft ? "Microsoft Account" : "Dev Offline Profile";
        account_uuid_ = active_acc->uuid;
    } else {
        has_account_ = false;
        account_name_ = "Guest";
        account_type_ = "Sign in to play";
        account_uuid_ = "";
    }

    // Settings mirror
    settings_client_id_ = instances_.Config().ms_client_id;
    settings_ram_mb_ = instances_.Config().default_ram_mb;
    settings_java_path_ = instances_.Config().custom_java_path;
    settings_show_snapshots_ = instances_.Config().show_snapshots;

    // Version dropdown list
    version_options_.clear();
    for (const auto& v : manifest_.versions) {
        if (v.type == "release" || (settings_show_snapshots_ && v.type == "snapshot")) {
            version_options_.push_back(v.id);
            if (version_options_.size() >= 80) break;
        }
    }
    if (new_inst_version_.empty() && !version_options_.empty()) {
        new_inst_version_ = version_options_.front();
    }

    // Java list
    java_views_.clear();
    for (const auto& rt : java_runtimes_) {
        JavaRuntimeView jv;
        jv.label = "Java " + std::to_string(rt.major_version) + " (" + rt.vendor + " " + rt.version_string + ")";
        jv.path = rt.executable.string();
        java_views_.push_back(std::move(jv));
    }

    if (model_) model_.DirtyAllVariables();
}

void LauncherApp::UpdateActiveSkinPreview() {
    const auto* acc = accounts_.ActiveAccount();
    if (acc && !acc->cached_skin_path.empty()) {
        hero_scene_.LoadSkinFromFile(acc->cached_skin_path, acc->skin_slim);
    } else {
        hero_scene_.LoadDefaultSkin();
    }
}

void LauncherApp::RefreshManifestAsync(bool force_online) {
    if (manifest_thread_.joinable()) manifest_thread_.join();
    manifest_status_ = "Fetching Mojang versions...";
    if (model_) model_.DirtyVariable("manifest_status");

    manifest_thread_ = std::thread([this, force_online]() {
        mojang::VersionManifest fetched;
        std::string err;
        bool ok = mojang::ManifestService::FetchManifest(fetched, err, force_online);
        PostToUi([this, ok, fetched = std::move(fetched), err]() mutable {
            if (ok) {
                manifest_ = std::move(fetched);
                manifest_status_ = "Latest: " + manifest_.latest_release + " (" + std::to_string(manifest_.versions.size()) + " versions)";
                instances_.EnsureDefaultInstance(manifest_.latest_release);
                if (new_inst_version_.empty()) new_inst_version_ = manifest_.latest_release;
                AppendLog("[BLAZE] Loaded Mojang manifest. Latest release: " + manifest_.latest_release);
            } else {
                manifest_status_ = "Offline (manifest unavailable)";
                instances_.EnsureDefaultInstance("1.21.4");
                AppendLog("[WARN] " + err);
            }
            SyncViewsFromState();
        });
    });
}

void LauncherApp::RescanJavaAsync() {
    if (java_thread_.joinable()) java_thread_.join();
    java_thread_ = std::thread([this]() {
        auto found = mojang::JavaFinder::DiscoverRuntimes();
        PostToUi([this, found = std::move(found)]() mutable {
            java_runtimes_ = std::move(found);
            AppendLog("[BLAZE] Discovered " + std::to_string(java_runtimes_.size()) + " local Java runtime(s).");
            for (const auto& rt : java_runtimes_) {
                AppendLog("  - Java " + std::to_string(rt.major_version) + " [" + rt.vendor + "] " + rt.executable.string());
            }
            SyncViewsFromState();
        });
    });
}

void LauncherApp::StartLaunchWorkflow(const std::string& instance_id) {
    if (is_busy_ || is_running_) return;

    auto* inst_ptr = instances_.FindById(instance_id);
    if (!inst_ptr) {
        error_banner_ = "Select or create an instance first.";
        model_.DirtyVariable("error_banner");
        return;
    }

    auto* acc_ptr = accounts_.ActiveAccount();
    if (!acc_ptr) {
        auth_modal_open_ = true;
        auth_status_ = "Add a Microsoft account or Dev Offline Profile to launch.";
        model_.DirtyAllVariables();
        return;
    }

    if (launch_thread_.joinable()) launch_thread_.join();

    instances::Instance inst_copy = *inst_ptr;
    auth::Account acc_copy = *acc_ptr;
    std::string client_id = instances_.Config().ms_client_id;
    std::string custom_java_path = instances_.Config().custom_java_path;
    auto runtimes_copy = java_runtimes_;
    mojang::VersionManifest manifest_copy = manifest_;

    is_busy_ = true;
    can_play_ = false;
    error_banner_ = "";
    progress_pct_ = 2;
    progress_width_ = "2%";
    status_text_ = "Preparing " + inst_copy.name + " (" + inst_copy.mc_version + ")...";
    cancel_download_.store(false);
    model_.DirtyAllVariables();

    AppendLog("[BLAZE] Preparing launch for '" + inst_copy.name + "' (Minecraft " + inst_copy.mc_version + ")...");

    launch_thread_ = std::thread([this, inst_copy, acc_copy, client_id, custom_java_path, runtimes_copy, manifest_copy]() mutable {
        auto set_status = [this](const std::string& msg, int pct) {
            PostToUi([this, msg, pct]() {
                status_text_ = msg;
                progress_pct_ = std::clamp(pct, 0, 100);
                progress_width_ = std::to_string(progress_pct_) + "%";
                if (model_) {
                    model_.DirtyVariable("status_text");
                    model_.DirtyVariable("progress_pct");
                    model_.DirtyVariable("progress_width");
                }
            });
        };

        auto fail = [this](const std::string& err) {
            AppendLog("[ERROR] " + err);
            PostToUi([this, err]() {
                is_busy_ = false;
                can_play_ = !is_running_;
                status_text_ = "Launch failed";
                error_banner_ = err;
                progress_pct_ = 0;
                progress_width_ = "0%";
                if (model_) model_.DirtyAllVariables();
            });
        };

        std::string err;

        // 1. Refresh Microsoft token if needed
        if (acc_copy.is_microsoft) {
            if (!auth::MicrosoftAuth::EnsureFreshToken(
                    client_id, acc_copy, [&](const std::string& s) { set_status(s, 5); }, err)) {
                fail(err);
                return;
            }
            PostToUi([this, acc_copy]() {
                accounts_.UpsertAccount(acc_copy, false);
            });
        }

        // 2. Fetch or load version details
        set_status("Resolving Mojang metadata for " + inst_copy.mc_version + "...", 8);
        mojang::VersionDetails details;
        const auto* summary = manifest_copy.Find(inst_copy.mc_version);
        bool have_details = false;
        if (summary) {
            have_details = mojang::ManifestService::FetchVersionDetails(*summary, details, err);
        } else {
            have_details = mojang::ManifestService::LoadCachedVersionDetails(inst_copy.mc_version, details, err);
        }
        if (!have_details) {
            fail("Could not load version metadata for " + inst_copy.mc_version + ": " + err);
            return;
        }

        // 3. Ensure compatible Java runtime exists (or auto-download Mojang's managed JRE!)
        auto matched_java = mojang::JavaFinder::SelectBest(
            runtimes_copy, details.java_major_version, custom_java_path);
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
                PostToUi([this, rt = *inspected]() {
                    java_runtimes_.push_back(rt);
                    SyncViewsFromState();
                });
            }
        }

        // 4. Verify & download client JAR, libraries, assets, and natives
        bool prepared = mojang::GameDownloader::PrepareVersion(
            details,
            [&](const mojang::DownloadProgress& p) {
                int scaled = 40 + static_cast<int>(p.percent * 0.55f);
                std::string label = p.stage;
                if (p.total_files > 1) {
                    label += " (" + std::to_string(p.completed_files) + "/" + std::to_string(p.total_files) + ")";
                }
                set_status(label, scaled);
            },
            cancel_download_,
            err);

        if (!prepared) {
            fail(err);
            return;
        }

        // 5. Build JVM launch command
        set_status("Starting Minecraft " + details.id + "...", 98);
        instances::LaunchCommand cmd;
        if (!instances_.BuildLaunchCommand(inst_copy, details, acc_copy, runtimes_copy, cmd, err)) {
            fail(err);
            return;
        }

        AppendLog("[BLAZE] Java: " + cmd.java_exe.string());
        AppendLog("[BLAZE] Game Dir: " + cmd.game_dir.string());
        AppendLog("[BLAZE] Main Class: " + details.main_class + " (RAM: " + std::to_string(inst_copy.ram_mb) + " MB)");

        auto last_err_line = std::make_shared<std::string>();
        auto last_err_mtx = std::make_shared<std::mutex>();

        bool started = game_process_.Start(
            cmd.java_exe,
            cmd.args,
            cmd.game_dir,
            [this, last_err_line, last_err_mtx](const std::string& line) {
                if (line.find("Error") != std::string::npos ||
                    line.find("Exception") != std::string::npos ||
                    line.find("FATAL") != std::string::npos ||
                    line.find("UnsupportedClassVersionError") != std::string::npos) {
                    std::lock_guard<std::mutex> lk(*last_err_mtx);
                    *last_err_line = line;
                }
                AppendLog(line);
            },
            [this, inst_id = inst_copy.id, inst_name = inst_copy.name, last_err_line, last_err_mtx](int exit_code) {
                AppendLog("[BLAZE] '" + inst_name + "' exited with code " + std::to_string(exit_code));
                std::string captured_err;
                {
                    std::lock_guard<std::mutex> lk(*last_err_mtx);
                    captured_err = *last_err_line;
                }
                PostToUi([this, exit_code, captured_err]() {
                    is_running_ = false;
                    running_instance_id_.clear();
                    if (exit_code == 0) {
                        status_text_ = "Ready to play";
                    } else {
                        status_text_ = "Game closed (exit code " + std::to_string(exit_code) + ")";
                        error_banner_ = captured_err.empty()
                                            ? ("Minecraft exited with code " + std::to_string(exit_code) + ". Check the Logs tab for details.")
                                            : ("Minecraft exited (" + std::to_string(exit_code) + "): " + captured_err);
                    }
                    progress_pct_ = 0;
                    progress_width_ = "0%";
                    SyncViewsFromState();
                });
            },
            err);

        if (!started) {
            fail(err);
            return;
        }

        PostToUi([this, inst_id = inst_copy.id, inst_name = inst_copy.name]() {
            is_busy_ = false;
            is_running_ = true;
            running_instance_id_ = inst_id;
            status_text_ = "Playing " + inst_name;
            progress_pct_ = 100;
            progress_width_ = "100%";
            instances_.TouchLastPlayed(inst_id);
            SyncViewsFromState();
        });
    });
}

void LauncherApp::StartMicrosoftLoginAsync() {
    if (auth_in_progress_) return;
    if (auth_thread_.joinable()) auth_thread_.join();

    std::string client_id = instances_.Config().ms_client_id;
    cancel_auth_.store(false);
    auth_in_progress_ = true;
    auth_error_ = "";
    auth_user_code_ = "";
    auth_status_ = "Contacting Microsoft OAuth...";
    model_.DirtyAllVariables();

    auth_thread_ = std::thread([this, client_id]() {
        auth::DeviceCodeSession session;
        std::string err;
        if (!auth::MicrosoftAuth::RequestDeviceCode(client_id, session, err)) {
            PostToUi([this, err]() {
                auth_in_progress_ = false;
                auth_error_ = err;
                auth_status_ = "";
                model_.DirtyAllVariables();
            });
            return;
        }

        PostToUi([this, session]() {
            auth_user_code_ = session.user_code;
            auth_url_ = session.verification_uri;
            auth_status_ = "Browser opened. Enter the code below on Microsoft's page to sign in.";
            model_.DirtyAllVariables();
            proc::OpenUrlInBrowser(session.verification_uri);
        });

        auth::Account account;
        bool ok = auth::MicrosoftAuth::PollAndCompleteLogin(
            client_id,
            session,
            cancel_auth_,
            [this](const std::string& st) {
                PostToUi([this, st]() {
                    auth_status_ = st;
                    if (model_) model_.DirtyVariable("auth_status");
                });
            },
            account,
            err);

        PostToUi([this, ok, account, err]() {
            auth_in_progress_ = false;
            if (ok) {
                accounts_.UpsertAccount(account, true);
                auth_modal_open_ = false;
                auth_user_code_ = "";
                auth_status_ = "";
                auth_error_ = "";
                AppendLog("[BLAZE] Signed in as Microsoft account: " + account.username);
                UpdateActiveSkinPreview();
                SyncViewsFromState();
            } else {
                auth_error_ = err;
                auth_status_ = "";
                AppendLog("[AUTH] " + err);
                model_.DirtyAllVariables();
            }
        });
    });
}

// -----------------------------------------------------------------------------
// Event Callbacks
// -----------------------------------------------------------------------------

void LauncherApp::OnSetTab(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (args.empty()) return;
    active_tab_ = args[0].Get<Rml::String>();
    settings_notice_ = "";
    model_.DirtyVariable("active_tab");
    model_.DirtyVariable("settings_notice");
}

void LauncherApp::OnSelectInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (args.empty()) return;
    instances_.SetSelectedInstanceId(args[0].Get<Rml::String>());
    SyncViewsFromState();
}

void LauncherApp::OnPlaySelected(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    if (is_running_) {
        game_process_.Stop();
        return;
    }
    if (const auto* sel = instances_.SelectedInstance()) {
        StartLaunchWorkflow(sel->id);
    }
}

void LauncherApp::OnPlayInstance(Rml::DataModelHandle, Rml::Event& ev, const Rml::VariantList& args) {
    ev.StopPropagation();
    if (args.empty()) return;
    std::string id = args[0].Get<Rml::String>();
    if (is_running_ && running_instance_id_ == id) {
        game_process_.Stop();
        return;
    }
    instances_.SetSelectedInstanceId(id);
    SyncViewsFromState();
    StartLaunchWorkflow(id);
}

void LauncherApp::OnStopGame(Rml::DataModelHandle, Rml::Event& ev, const Rml::VariantList&) {
    ev.StopPropagation();
    if (is_running_) {
        AppendLog("[BLAZE] Stopping running Minecraft instance...");
        game_process_.Stop();
    } else if (is_busy_) {
        cancel_download_.store(true);
    }
}

void LauncherApp::OnOpenInstanceFolder(Rml::DataModelHandle, Rml::Event& ev, const Rml::VariantList& args) {
    ev.StopPropagation();
    std::string id = args.empty() ? instances_.SelectedInstanceId() : args[0].Get<Rml::String>();
    if (auto* inst = instances_.FindById(id)) {
        proc::OpenFolderInExplorer(instances_.InstanceGameDir(*inst));
    }
}

void LauncherApp::OnDeleteInstance(Rml::DataModelHandle, Rml::Event& ev, const Rml::VariantList& args) {
    ev.StopPropagation();
    if (args.empty()) return;
    std::string id = args[0].Get<Rml::String>();
    if (is_running_ && running_instance_id_ == id) return;
    instances_.DeleteInstance(id);
    SyncViewsFromState();
}

void LauncherApp::OnOpenNewInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    new_inst_open_ = true;
    new_inst_name_ = "New Adventure";
    new_inst_ram_ = instances_.Config().default_ram_mb;
    if (new_inst_version_.empty() && !version_options_.empty()) {
        new_inst_version_ = version_options_.front();
    }
    model_.DirtyAllVariables();
}

void LauncherApp::OnCloseNewInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    new_inst_open_ = false;
    model_.DirtyVariable("new_inst_open");
}

void LauncherApp::OnCreateInstance(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    std::string ver = new_inst_version_.empty()
                          ? (manifest_.latest_release.empty() ? "1.21.4" : manifest_.latest_release)
                          : new_inst_version_;
    instances_.CreateInstance(new_inst_name_, ver, new_inst_ram_);
    new_inst_open_ = false;
    AppendLog("[BLAZE] Created instance '" + new_inst_name_ + "' (" + ver + ")");
    SyncViewsFromState();
}

void LauncherApp::OnOpenAuthModal(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    auth_modal_open_ = true;
    auth_error_ = "";
    model_.DirtyAllVariables();
}

void LauncherApp::OnCloseAuthModal(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    cancel_auth_.store(true);
    auth_modal_open_ = false;
    model_.DirtyVariable("auth_modal_open");
}

void LauncherApp::OnStartMsLogin(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    StartMicrosoftLoginAsync();
}

void LauncherApp::OnCancelMsLogin(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    cancel_auth_.store(true);
}

void LauncherApp::OnAddOfflineAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    auto acc = auth::MicrosoftAuth::CreateDevOfflineAccount(offline_name_input_);
    accounts_.UpsertAccount(acc, true);
    auth_modal_open_ = false;
    auth_error_ = "";
    AppendLog("[BLAZE] Added Dev Offline Profile: " + acc.username + " (" + acc.uuid + ")");
    UpdateActiveSkinPreview();
    SyncViewsFromState();
}

void LauncherApp::OnSelectAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (args.empty()) return;
    accounts_.SetActiveAccountId(args[0].Get<Rml::String>());
    UpdateActiveSkinPreview();
    SyncViewsFromState();
}

void LauncherApp::OnRemoveAccount(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (args.empty()) return;
    accounts_.RemoveAccount(args[0].Get<Rml::String>());
    UpdateActiveSkinPreview();
    SyncViewsFromState();
}

void LauncherApp::OnSaveSettings(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    instances_.Config().ms_client_id = settings_client_id_;
    instances_.Config().default_ram_mb = std::clamp(settings_ram_mb_, 1024, 32768);
    instances_.Config().custom_java_path = settings_java_path_;
    instances_.Config().show_snapshots = settings_show_snapshots_;
    instances_.SaveConfig();
    settings_notice_ = "Settings saved.";
    SyncViewsFromState();
}

void LauncherApp::OnAdjustRam(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (args.empty()) return;
    int delta = args[0].Get<int>();
    settings_ram_mb_ = std::clamp(settings_ram_mb_ + delta, 1024, 16384);
    new_inst_ram_ = settings_ram_mb_;
    instances_.Config().default_ram_mb = settings_ram_mb_;
    if (auto* sel = instances_.SelectedInstance()) {
        sel->ram_mb = settings_ram_mb_;
        instances_.Save();
    } else {
        instances_.SaveConfig();
    }
    SyncViewsFromState();
}

void LauncherApp::OnToggleSnapshots(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    settings_show_snapshots_ = !settings_show_snapshots_;
    instances_.Config().show_snapshots = settings_show_snapshots_;
    instances_.SaveConfig();
    SyncViewsFromState();
}

void LauncherApp::OnRescanJava(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    RescanJavaAsync();
}

void LauncherApp::OnRefreshVersions(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    RefreshManifestAsync(true);
}

void LauncherApp::OnOpenDataDir(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    proc::OpenFolderInExplorer(paths::DataDir());
}

void LauncherApp::OnClearLogs(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList&) {
    log_lines_.clear();
    model_.DirtyVariable("logs");
}

void LauncherApp::OnOpenUrl(Rml::DataModelHandle, Rml::Event&, const Rml::VariantList& args) {
    if (!args.empty()) {
        proc::OpenUrlInBrowser(args[0].Get<Rml::String>());
    }
}

int LauncherApp::Run() {
    paths::EnsureBaseDirs();
    accounts_.Load();
    instances_.Load();

    if (!InitWindowAndRml()) {
        return 1;
    }

    AppendLog("[BLAZE] Blaze Launcher v" BLAZE_VERSION_STRING " started (Native C++20 + OpenGL 3.3 + RmlUi 6).");
    AppendLog("[BLAZE] Data directory: " + paths::DataDir().string());

    UpdateActiveSkinPreview();
    SyncViewsFromState();
    RefreshManifestAsync(true);
    RescanJavaAsync();

    while (!glfwWindowShouldClose(window_)) {
        glfwPollEvents();
        DrainUiQueue();

        // Render live 3D voxel hero banner matching the card's exact on-screen aspect ratio
        float hero_aspect = 0.0f;
        if (doc_) {
            if (auto* hero_el = doc_->GetElementById("hero-img")) {
                float hw = hero_el->GetClientWidth();
                float hh = hero_el->GetClientHeight();
                if (hw > 10.0f && hh > 10.0f) hero_aspect = hw / hh;
            }
        }
        hero_scene_.Render(static_cast<float>(glfwGetTime()), hero_aspect);

        rml_context_->Update();

        render_interface_->Clear();
        render_interface_->BeginFrame();
        rml_context_->Render();
        render_interface_->EndFrame();

        glfwSwapBuffers(window_);
    }

    return 0;
}

} // namespace blaze::ui
