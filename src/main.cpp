#include "core/paths.h"
#include "core/scratchpad.h"
#include "ui/bar_telemetry.h"
#include "ui/blaze_backend.h"
#include "ui/global_hotkey_filter.h"
#include "ui/hero_scene_3d.h"
#include "ui/mc_asset_provider.h"
#include "ui/mod_icon_provider.h"
#include "ui/schematic_viewer_3d.h"

#include <QApplication>
#include <QCoreApplication>
#include <QMenu>
#include <QSystemTrayIcon>
#include <QDir>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMetaObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStringList>
#include <QStyleHints>
#include <QSurfaceFormat>
#include <QTimer>
#include <QUrl>

#include <functional>
#include <memory>
#include <vector>

int main(int argc, char* argv[]) {
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

    QSurfaceFormat fmt;
    fmt.setVersion(3, 3);
    fmt.setProfile(QSurfaceFormat::CoreProfile);
    // Qt Quick's OpenGL batch renderer requires a 24-bit depth buffer (front-to-back opaque pass)
    // and 8-bit stencil buffer (clip: true), while 4x MSAA is only needed inside HeroViewport's FBO.
    fmt.setDepthBufferSize(24);
    fmt.setStencilBufferSize(8);
    fmt.setSamples(0);
    QSurfaceFormat::setDefaultFormat(fmt);

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Blaze Launcher"));
    app.setOrganizationName(QStringLiteral("BlazeLauncher"));
    app.setWindowIcon(QIcon(QStringLiteral(":/qt/qml/BlazeLauncher/assets/icons/blaze_launcher.ico")));

    blaze::paths::InitDataDir();

    qmlRegisterType<blaze::ui::HeroViewportItem>("BlazeLauncher", 1, 0, "HeroViewport");
    qmlRegisterType<blaze::ui::SchematicViewportItem>("BlazeLauncher", 1, 0, "SchematicViewport");

    auto* head_provider = new blaze::ui::PlayerHeadProvider();
    // The backend uses the filter during teardown, so the filter must outlive it.
    blaze::ui::GlobalHotkeyFilter hotkey_filter;
    blaze::ui::BlazeBackend backend(head_provider);
    app.installNativeEventFilter(&hotkey_filter);
    backend.SetGlobalHotkeyFilter(&hotkey_filter);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &backend, [&hotkey_filter]() {
        hotkey_filter.UnregisterAll();
    });

    int pixel_font_id = QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/MinecraftOfficial.ttf"));
    if (pixel_font_id >= 0) {
        const QStringList families = QFontDatabase::applicationFontFamilies(pixel_font_id);
        if (!families.isEmpty()) {
            backend.SetPixelFontFamily(families.first());
        }
    }

    int mono_med_id = QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/JetBrainsMono-Medium.ttf"));
    QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/JetBrainsMono-Bold.ttf"));
    if (mono_med_id >= 0) {
        const QStringList mono_families = QFontDatabase::applicationFontFamilies(mono_med_id);
        if (!mono_families.isEmpty()) {
            backend.SetMonoFontFamily(mono_families.first());
        }
    }

    int plex_reg_id = QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/IBMPlexSans-Regular.ttf"));
    QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/IBMPlexSans-SemiBold.ttf"));
    if (plex_reg_id >= 0) {
        const QStringList plex_families = QFontDatabase::applicationFontFamilies(plex_reg_id);
        if (!plex_families.isEmpty()) {
            backend.SetClassicFontFamily(plex_families.first());
        }
    }

    int rubik_id = QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/Rubik-Variable.ttf"));
    if (rubik_id >= 0) {
        const QStringList rubik_families = QFontDatabase::applicationFontFamilies(rubik_id);
        if (!rubik_families.isEmpty()) {
            backend.SetModernFontFamily(rubik_families.first());
        }
    }

    if (auto* hints = QGuiApplication::styleHints()) {
        QObject::connect(hints, &QStyleHints::colorSchemeChanged, &backend, [&backend](Qt::ColorScheme) {
            backend.NotifySystemColorSchemeChanged();
        });
    }

    blaze::Scratchpad scratchpad(blaze::paths::DataDir() / "scratchpad");
    blaze::ui::BlazeToolsHelper tools_helper;
    blaze::ui::BarTelemetry bar_telemetry;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("scratchpad"), &scratchpad);
    engine.rootContext()->setContextProperty(QStringLiteral("blazeTools"), &tools_helper);
    engine.rootContext()->setContextProperty(QStringLiteral("barTelemetry"), &bar_telemetry);
    backend.SetQmlEngine(&engine);
    engine.addImageProvider(QStringLiteral("blaze"), head_provider);
    engine.addImageProvider(QStringLiteral("modicon"), new blaze::ui::ModIconProvider());
    engine.addImageProvider(QStringLiteral("mcasset"), new blaze::ui::McAssetProvider());
    engine.addImageProvider(QStringLiteral("materialunit"), new blaze::ui::MaterialUnitProvider());
    engine.rootContext()->setContextProperty(QStringLiteral("blaze"), &backend);

    backend.Initialize();

    QString capture_dir;
    bool test_skin_switch = false;
    const QStringList args = QCoreApplication::arguments();
    for (int i = 1; i < args.size(); ++i) {
        if (args[i] == QStringLiteral("--launch") && i + 1 < args.size()) {
            backend.launchFromCli(args[i + 1]);
        } else if (args[i] == QStringLiteral("--capture-ui") && i + 1 < args.size()) {
            capture_dir = args[i + 1];
        } else if (args[i] == QStringLiteral("--test-skin-switch")) {
            test_skin_switch = true;
        }
    }

    const QUrl main_url(QStringLiteral("qrc:/qt/qml/BlazeLauncher/qml/Main.qml"));
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);

    engine.load(main_url);

    QMenu trayMenu;
    QSystemTrayIcon tray(app.windowIcon());
    if (auto* window = qobject_cast<QWindow*>(engine.rootObjects().value(0))) {
        tray.setToolTip(app.applicationName());
        trayMenu.addAction(QStringLiteral("Open Blaze Launcher"), &backend,
                           &blaze::ui::BlazeBackend::focusMainLauncherWindow);
        trayMenu.addAction(QStringLiteral("Quit"), &app, &QCoreApplication::quit);
        tray.setContextMenu(&trayMenu);
        QObject::connect(&tray, &QSystemTrayIcon::activated, &backend,
                         [&backend](QSystemTrayIcon::ActivationReason reason) {
            if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::DoubleClick)
                backend.focusMainLauncherWindow();
        });
        QObject::connect(&backend, &blaze::ui::BlazeBackend::requestMinimizeWindow, window,
                         [window, &backend, &tray]() {
            if (backend.onLaunchBehavior() == "tray" && QSystemTrayIcon::isSystemTrayAvailable()
                && !tray.icon().isNull()) {
                tray.show();
                window->hide();
            } else {
                window->showMinimized();
            }
        });
        QObject::connect(window, &QWindow::visibleChanged, &tray, [&tray](bool visible) {
            if (visible) tray.hide();
        });
    }

    // Load Blaze Bar as a completely independent top-level overlay Window (zero owner link to Main window!)
    const QUrl bar_url(QStringLiteral("qrc:/qt/qml/BlazeLauncher/qml/components/BlazeBarWindow.qml"));
    engine.load(bar_url);
    if (engine.rootObjects().size() >= 2) {
        if (auto* bar_win = qobject_cast<QWindow*>(engine.rootObjects().last())) {
            bar_win->setTransientParent(nullptr);
            backend.SetOverlayWindow(bar_win);
        }
    }

    engine.load(QUrl(QStringLiteral("qrc:/qt/qml/BlazeLauncher/qml/components/MaterialOverlay.qml")));

    // Optional automated UI visual verification mode (--capture-ui <dir>)
    // Executes each step strictly sequentially so animations/network settles never race or invert.
    if (!capture_dir.isEmpty() && !engine.rootObjects().isEmpty()) {
        auto* root_win = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
        if (root_win) {
            QDir().mkpath(capture_dir);
            struct CaptureStep {
                int delay_ms = 0;
                std::function<void()> fn;
            };
            auto steps = std::make_shared<std::vector<CaptureStep>>();
            auto add_step = [steps](int delay_ms, std::function<void()> fn) {
                steps->push_back({delay_ms, std::move(fn)});
            };
            auto add_shot = [&add_step, root_win, capture_dir](int delay_ms, const QString& filename) {
                add_step(delay_ms, [root_win, capture_dir, filename]() {
                    root_win->grabWindow().save(capture_dir + QStringLiteral("/") + filename, "PNG");
                });
            };

            if (test_skin_switch) {
                add_step(300, [&backend]() { backend.equipPresetSkin(QStringLiteral("alex")); });
                add_step(220, [&backend]() { backend.equipPresetSkin(QStringLiteral("steve")); });
                add_step(220, [&backend]() {
                    const QVariantList w = backend.skinWardrobe();
                    if (!w.isEmpty()) {
                        const QVariantMap first = w.first().toMap();
                        backend.equipWardrobeSkin(first.value(QStringLiteral("pngPath")).toString(),
                                                  first.value(QStringLiteral("slim")).toBool());
                    }
                    backend.clearNotice();
                });
            }

            static const QStringList kTabs = {
                QStringLiteral("home"),
                QStringLiteral("skins"),
                QStringLiteral("mods"),
                QStringLiteral("worlds"),
                QStringLiteral("servers"),
                QStringLiteral("settings")
            };
            for (int idx = 0; idx < kTabs.size(); ++idx) {
                QString tab = kTabs[idx];
                add_step(idx == 0 ? 700 : 120, [root_win, tab]() {
                    root_win->setProperty("activeTab", tab);
                });
                add_shot(tab == QStringLiteral("mods") ? 2200 : (tab == QStringLiteral("home") ? 2200 : 380), tab + QStringLiteral(".png"));
                if (tab == QStringLiteral("mods")) {
                    add_step(120, [root_win]() {
                        if (auto* mh = root_win->findChild<QObject*>(QStringLiteral("modsHub"))) {
                            QMetaObject::invokeMethod(mh, "switchPlatform", Q_ARG(QVariant, QStringLiteral("curseforge")));
                        }
                    });
                    add_step(2200, [root_win]() {
                        if (auto* mh = root_win->findChild<QObject*>(QStringLiteral("modsHub"))) {
                            QMetaObject::invokeMethod(mh, "triggerSearch", Q_ARG(QVariant, 2));
                        }
                    });
                    add_shot(2400, QStringLiteral("mods_curseforge_p2.png"));
                    add_step(120, [root_win]() {
                        if (auto* mh = root_win->findChild<QObject*>(QStringLiteral("modsHub"))) {
                            QMetaObject::invokeMethod(mh, "switchPlatform", Q_ARG(QVariant, QStringLiteral("modrinth")));
                        }
                    });
                }
            }

            const QString orig_sel = backend.selectedId();
            QString modpack_inst_id = orig_sel;
            QString custom_modded_id = orig_sel;
            {
                const QVariantList insts = backend.instances();
                bool found_mp = false;
                bool found_custom = false;
                for (const QVariant& v : insts) {
                    const QVariantMap m = v.toMap();
                    const bool is_mp = m.value(QStringLiteral("isModpack")).toBool();
                    const QString ldr = m.value(QStringLiteral("loader")).toString();
                    const QString iid = m.value(QStringLiteral("id")).toString();
                    if (is_mp && !found_mp) {
                        modpack_inst_id = iid;
                        found_mp = true;
                    }
                    if (!is_mp && ldr.compare(QStringLiteral("Vanilla"), Qt::CaseInsensitive) != 0 && !found_custom) {
                        custom_modded_id = iid;
                        found_custom = true;
                    }
                }
            }
            add_step(120, [root_win, &backend, modpack_inst_id]() {
                root_win->setProperty("activeTab", QStringLiteral("home"));
                root_win->setProperty("viewingInstancePage", true);
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    if (!modpack_inst_id.isEmpty()) backend.selectInstance(modpack_inst_id);
                    hv->setProperty("activeSubTab", QStringLiteral("mods"));
                }
                if (auto* sp = root_win->findChild<QObject*>(QStringLiteral("blazeSyncPill"))) {
                    sp->setProperty("previewSyncing", true);
                }
            });
            add_shot(2800, QStringLiteral("home_instance.png"));
            add_step(80, [root_win]() {
                if (auto* sp = root_win->findChild<QObject*>(QStringLiteral("blazeSyncPill"))) {
                    sp->setProperty("previewSyncing", false);
                }
            });

            // Open single-version changelog modal for an installed mod (prefer Sodium if present)
            add_step(120, [root_win, &backend]() {
                const QVariantList mods = backend.instanceMods();
                QVariantMap picked;
                for (const QVariant& v : mods) {
                    const QVariantMap m = v.toMap();
                    if (m.value(QStringLiteral("versionId")).toString().isEmpty()) continue;
                    if (picked.isEmpty() ||
                        m.value(QStringLiteral("projectTitle")).toString().contains(QStringLiteral("Sodium"), Qt::CaseInsensitive)) {
                        picked = m;
                    }
                }
                if (!picked.isEmpty()) {
                    if (auto* vcm = root_win->findChild<QObject*>(QStringLiteral("versionChangelogModal"))) {
                        QMetaObject::invokeMethod(
                            vcm, "openForVersion",
                            Q_ARG(QVariant, picked.value(QStringLiteral("platform"), QStringLiteral("modrinth"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("projectId"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("versionId"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("projectTitle"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("installedVersion"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("iconKey"))),
                            Q_ARG(QVariant, picked.value(QStringLiteral("author"))),
                            Q_ARG(QVariant, QStringLiteral("mod")));
                    }
                }
            });
            add_shot(1800, QStringLiteral("version_changelog_modal.png"));

            add_step(120, [root_win]() {
                if (auto* vcm = root_win->findChild<QObject*>(QStringLiteral("versionChangelogModal"))) {
                    QMetaObject::invokeMethod(vcm, "close");
                }
            });

            add_step(120, [root_win]() {
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    hv->setProperty("activeSubTab", QStringLiteral("files"));
                }
            });
            add_shot(350, QStringLiteral("home_files.png"));

            add_step(120, [root_win, &backend]() {
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    backend.refreshInstanceLogs();
                    hv->setProperty("activeSubTab", QStringLiteral("logs"));
                }
            });
            add_shot(350, QStringLiteral("home_logs.png"));

            add_step(120, [root_win, &backend]() {
                backend.analyzeSelectedInstanceLog();
                if (auto* cdm = root_win->findChild<QObject*>(QStringLiteral("crashDiagnosisModal"))) {
                    QMetaObject::invokeMethod(cdm, "open");
                }
            });
            add_shot(550, QStringLiteral("crash_diagnosis_modal.png"));
            add_step(80, [root_win]() {
                if (auto* cdm = root_win->findChild<QObject*>(QStringLiteral("crashDiagnosisModal"))) {
                    QMetaObject::invokeMethod(cdm, "close");
                }
            });

            add_step(120, [root_win, &backend, orig_sel]() {
                if (!orig_sel.isEmpty()) backend.selectInstance(orig_sel);
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    hv->setProperty("activeSubTab", QStringLiteral("mods"));
                }
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "openSection", Q_ARG(QVariant, QStringLiteral("general")));
                }
            });
            add_shot(380, QStringLiteral("home_settings_modal.png"));

            add_step(120, [root_win]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "close");
                }
                root_win->setProperty("viewingInstancePage", false);
                if (auto* nim = root_win->findChild<QObject*>(QStringLiteral("newInstanceModal"))) {
                    QMetaObject::invokeMethod(nim, "open");
                }
            });
            add_shot(380, QStringLiteral("new_instance_modal.png"));

            add_step(120, [root_win, &backend, modpack_inst_id]() {
                if (auto* nim = root_win->findChild<QObject*>(QStringLiteral("newInstanceModal"))) {
                    QMetaObject::invokeMethod(nim, "close");
                }
                if (!modpack_inst_id.isEmpty()) backend.selectInstance(modpack_inst_id);
                root_win->setProperty("viewingInstancePage", true);
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "openSection", Q_ARG(QVariant, QStringLiteral("installation")));
                }
            });
            add_shot(1400, QStringLiteral("home_settings_installation.png"));

            add_step(120, [root_win, &backend, custom_modded_id]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "close");
                }
                if (!custom_modded_id.isEmpty()) backend.selectInstance(custom_modded_id);
                root_win->setProperty("activeTab", QStringLiteral("home"));
                root_win->setProperty("browsingInstanceContent", true);
                if (auto* icb = root_win->findChild<QObject*>(QStringLiteral("instanceContentBrowser"))) {
                    QMetaObject::invokeMethod(icb, "openForSelected", Q_ARG(QVariant, QStringLiteral("mod")));
                }
            });
            add_shot(2200, QStringLiteral("instance_content_browser.png"));

            add_step(120, [root_win, &backend, orig_sel]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "close");
                }
                if (!orig_sel.isEmpty()) backend.selectInstance(orig_sel);
                QMetaObject::invokeMethod(root_win, "openProjectDetail",
                                          Q_ARG(QVariant, QStringLiteral("modrinth")),
                                          Q_ARG(QVariant, QStringLiteral("AANobbMI")),
                                          Q_ARG(QVariant, QStringLiteral("Sodium")),
                                          Q_ARG(QVariant, QString()),
                                          Q_ARG(QVariant, QStringLiteral("mod")),
                                          Q_ARG(QVariant, true));
            });
            add_shot(2800, QStringLiteral("project_detail.png"));

            add_step(120, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    pdv->setProperty("activeTab", QStringLiteral("gallery"));
                }
            });
            add_shot(1800, QStringLiteral("project_detail_gallery.png"));

            add_step(120, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    QMetaObject::invokeMethod(pdv, "openLightbox", Q_ARG(QVariant, 0));
                }
            });
            add_shot(700, QStringLiteral("project_detail_lightbox.png"));

            add_step(120, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    QMetaObject::invokeMethod(pdv, "resetViewState");
                    pdv->setProperty("activeTab", QStringLiteral("changelog"));
                }
            });
            add_shot(380, QStringLiteral("project_detail_changelog.png"));

            add_step(120, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    pdv->setProperty("activeTab", QStringLiteral("versions"));
                }
            });
            add_shot(450, QStringLiteral("project_detail_versions.png"));

            // Capture Discover Target Instance Picker Modal
            add_step(150, [root_win]() {
                QMetaObject::invokeMethod(root_win, "clearProjectDetail");
                root_win->setProperty("activeTab", QStringLiteral("mods"));
                if (auto* itm = root_win->findChild<QObject*>(QStringLiteral("installTargetModal"))) {
                    QMetaObject::invokeMethod(itm, "openForProject",
                                              Q_ARG(QVariant, QStringLiteral("modrinth")),
                                              Q_ARG(QVariant, QStringLiteral("YL57xq9U")),
                                              Q_ARG(QVariant, QStringLiteral("mod")),
                                              Q_ARG(QVariant, QString()),
                                              Q_ARG(QVariant, QStringLiteral("Iris Shaders")),
                                              Q_ARG(QVariant, QStringLiteral("iris")),
                                              Q_ARG(QVariant, QString()),
                                              Q_ARG(QVariant, QString()));
                }
            });
            add_shot(450, QStringLiteral("install_target_modal.png"));

            // Capture Missing Required Dependencies Prompt Modal
            add_step(150, [root_win]() {
                if (auto* itm = root_win->findChild<QObject*>(QStringLiteral("installTargetModal"))) {
                    QMetaObject::invokeMethod(itm, "close");
                }
            });
            add_step(200, [root_win]() {
                if (auto* dpm = root_win->findChild<QObject*>(QStringLiteral("dependencyPromptModal"))) {
                    QVariantMap sample;
                    sample[QStringLiteral("projectTitle")] = QStringLiteral("Mod Menu");
                    sample[QStringLiteral("projectType")] = QStringLiteral("mod");
                    sample[QStringLiteral("instanceName")] = QStringLiteral("New Adventure");
                    sample[QStringLiteral("mcVersion")] = QStringLiteral("26.3");
                    sample[QStringLiteral("loader")] = QStringLiteral("Fabric");
                    QVariantMap dep1;
                    dep1[QStringLiteral("projectId")] = QStringLiteral("P7dR8mSH");
                    dep1[QStringLiteral("title")] = QStringLiteral("Fabric API");
                    dep1[QStringLiteral("summary")] = QStringLiteral("Lightweight and modular API providing common hooks and intercompatibility measures.");
                    dep1[QStringLiteral("projectType")] = QStringLiteral("mod");
                    dep1[QStringLiteral("iconKey")] = QString();
                    QVariantList deps;
                    deps.append(dep1);
                    sample[QStringLiteral("dependencies")] = deps;
                    QMetaObject::invokeMethod(dpm, "openWithData", Q_ARG(QVariant, sample));
                }
            });
            add_shot(450, QStringLiteral("dependency_prompt_modal.png"));

            // Capture Global Live Download Progress Dock over Discover Content
            add_step(150, [root_win]() {
                if (auto* dpm = root_win->findChild<QObject*>(QStringLiteral("dependencyPromptModal"))) {
                    QMetaObject::invokeMethod(dpm, "close");
                }
                if (auto* dock = root_win->findChild<QObject*>(QStringLiteral("downloadProgressDock"))) {
                    dock->setProperty("previewActive", true);
                }
            });
            add_shot(350, QStringLiteral("download_progress_dock.png"));

            add_step(100, [root_win]() {
                if (auto* dock = root_win->findChild<QObject*>(QStringLiteral("downloadProgressDock"))) {
                    dock->setProperty("previewActive", false);
                }
                root_win->setProperty("activeTab", QStringLiteral("home"));
                root_win->setProperty("viewingInstancePage", false);
                if (auto* am = root_win->findChild<QObject*>(QStringLiteral("authModal"))) {
                    QMetaObject::invokeMethod(am, "open");
                }
            });
            add_shot(380, QStringLiteral("auth_modal.png"));

            add_step(200, [&app]() { app.quit(); });

            auto run_next = std::make_shared<std::function<void(size_t)>>();
            *run_next = [steps, run_next, root_win](size_t idx) {
                if (idx >= steps->size()) return;
                const auto& st = (*steps)[idx];
                QTimer::singleShot(st.delay_ms, root_win, [steps, run_next, idx]() {
                    (*steps)[idx].fn();
                    (*run_next)(idx + 1);
                });
            };
            (*run_next)(0);
        }
    }

    return app.exec();
}
