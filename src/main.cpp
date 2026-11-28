#include "ui/blaze_backend.h"
#include "ui/hero_scene_3d.h"
#include "ui/mod_icon_provider.h"

#include <QCoreApplication>
#include <QDir>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QImage>
#include <QMetaObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStringList>
#include <QSurfaceFormat>
#include <QTimer>
#include <QUrl>

int main(int argc, char* argv[]) {
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

    QSurfaceFormat fmt;
    fmt.setVersion(3, 3);
    fmt.setProfile(QSurfaceFormat::CoreProfile);
    fmt.setDepthBufferSize(24);
    fmt.setStencilBufferSize(8);
    fmt.setSamples(4);
    QSurfaceFormat::setDefaultFormat(fmt);

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Blaze Launcher"));
    app.setOrganizationName(QStringLiteral("BlazeLauncher"));

    qmlRegisterType<blaze::ui::HeroViewportItem>("BlazeLauncher", 1, 0, "HeroViewport");

    auto* head_provider = new blaze::ui::PlayerHeadProvider();
    blaze::ui::BlazeBackend backend(head_provider);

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

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("blaze"), head_provider);
    engine.addImageProvider(QStringLiteral("modicon"), new blaze::ui::ModIconProvider());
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

    // Optional automated UI visual verification mode (--capture-ui <dir>)
    if (!capture_dir.isEmpty() && !engine.rootObjects().isEmpty()) {
        auto* root_win = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
        if (root_win) {
            QDir().mkpath(capture_dir);
            static const QStringList kTabs = {
                QStringLiteral("home"),
                QStringLiteral("skins"),
                QStringLiteral("mods"),
                QStringLiteral("worlds"),
                QStringLiteral("servers"),
                QStringLiteral("settings")
            };
            int cursor_ms = 900;
            if (test_skin_switch) {
                QTimer::singleShot(300, &backend, [&backend]() { backend.equipPresetSkin(QStringLiteral("alex")); });
                QTimer::singleShot(520, &backend, [&backend]() { backend.equipPresetSkin(QStringLiteral("steve")); });
                QTimer::singleShot(740, &backend, [&backend]() {
                    const QVariantList w = backend.skinWardrobe();
                    if (!w.isEmpty()) {
                        const QVariantMap first = w.first().toMap();
                        backend.equipWardrobeSkin(first.value(QStringLiteral("pngPath")).toString(),
                                                  first.value(QStringLiteral("slim")).toBool());
                    }
                    backend.clearNotice();
                });
                cursor_ms = 1050;
            }
            for (int idx = 0; idx < kTabs.size(); ++idx) {
                QString tab = kTabs[idx];
                const int settle_ms = (tab == QStringLiteral("mods")) ? 2500 : 450;
                QTimer::singleShot(cursor_ms, root_win, [root_win, tab]() {
                    root_win->setProperty("activeTab", tab);
                });
                cursor_ms += settle_ms;
                QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir, tab]() {
                    QImage shot = root_win->grabWindow();
                    shot.save(capture_dir + QStringLiteral("/") + tab + QStringLiteral(".png"), "PNG");
                });
                cursor_ms += 120;
            }

            // Capture full Instance Info view, Files, Logs, Instance Settings Modal, and New Instance Modal
            const QString orig_sel = backend.selectedId();
            QTimer::singleShot(cursor_ms, root_win, [root_win, &backend]() {
                root_win->setProperty("activeTab", QStringLiteral("home"));
                root_win->setProperty("viewingInstancePage", true);
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    backend.selectInstance(QStringLiteral("new-adventure"));
                    hv->setProperty("activeSubTab", QStringLiteral("mods"));
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/home_instance.png"), "PNG");
            });
            cursor_ms += 120;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    hv->setProperty("activeSubTab", QStringLiteral("files"));
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/home_files.png"), "PNG");
            });
            cursor_ms += 120;
            QTimer::singleShot(cursor_ms, root_win, [root_win, &backend]() {
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    backend.refreshInstanceLogs();
                    hv->setProperty("activeSubTab", QStringLiteral("logs"));
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/home_logs.png"), "PNG");
            });
            cursor_ms += 120;
            QTimer::singleShot(cursor_ms, root_win, [root_win, &backend, orig_sel]() {
                if (!orig_sel.isEmpty()) backend.selectInstance(orig_sel);
                if (auto* hv = root_win->findChild<QObject*>(QStringLiteral("homeView"))) {
                    hv->setProperty("activeSubTab", QStringLiteral("mods"));
                }
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "openSection", Q_ARG(QVariant, QStringLiteral("general")));
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/home_settings_modal.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "close");
                }
                root_win->setProperty("viewingInstancePage", false);
                if (auto* nim = root_win->findChild<QObject*>(QStringLiteral("newInstanceModal"))) {
                    QMetaObject::invokeMethod(nim, "open");
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/new_instance_modal.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* nim = root_win->findChild<QObject*>(QStringLiteral("newInstanceModal"))) {
                    QMetaObject::invokeMethod(nim, "close");
                }
                root_win->setProperty("viewingInstancePage", true);
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "openSection", Q_ARG(QVariant, QStringLiteral("installation")));
                    md->setProperty("editLoader", QStringLiteral("Vanilla"));
                }
            });
            cursor_ms += 350;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/home_settings_installation.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win, &backend]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QString src = backend.selectedBannerUrl();
                    QString mode = QStringLiteral("banner");
                    if (src.isEmpty()) {
                        src = backend.selectedIconUrl();
                        mode = QStringLiteral("icon");
                    }
                    if (!src.isEmpty()) {
                        QMetaObject::invokeMethod(md, "openCropPreview",
                                                  Q_ARG(QVariant, mode),
                                                  Q_ARG(QVariant, src));
                    }
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/image_crop_modal.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* md = root_win->findChild<QObject*>(QStringLiteral("instanceDetailModal"))) {
                    QMetaObject::invokeMethod(md, "close");
                }
                if (auto* crop = root_win->findChild<QObject*>(QStringLiteral("imageCropModal"))) {
                    QMetaObject::invokeMethod(crop, "close");
                }
                root_win->setProperty("activeTab", QStringLiteral("home"));
                root_win->setProperty("browsingInstanceContent", true);
                if (auto* icb = root_win->findChild<QObject*>(QStringLiteral("instanceContentBrowser"))) {
                    QMetaObject::invokeMethod(icb, "openForSelected", Q_ARG(QVariant, QStringLiteral("mod")));
                }
            });
            cursor_ms += 2500;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/instance_content_browser.png"), "PNG");
            });

            // Also capture Modrinth-parity Project Detail View (Description, Gallery, Versions)
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                QMetaObject::invokeMethod(root_win, "openProjectDetail",
                                          Q_ARG(QVariant, QStringLiteral("modrinth")),
                                          Q_ARG(QVariant, QStringLiteral("AANobbMI")),
                                          Q_ARG(QVariant, QStringLiteral("Sodium")),
                                          Q_ARG(QVariant, QString()),
                                          Q_ARG(QVariant, QStringLiteral("mod")));
            });
            cursor_ms += 3200;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/project_detail.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    pdv->setProperty("activeTab", QStringLiteral("gallery"));
                }
            });
            cursor_ms += 2200;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/project_detail_gallery.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    QMetaObject::invokeMethod(pdv, "openLightbox", Q_ARG(QVariant, 0));
                }
            });
            cursor_ms += 900;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/project_detail_lightbox.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    QMetaObject::invokeMethod(pdv, "resetViewState");
                    pdv->setProperty("activeTab", QStringLiteral("changelog"));
                }
            });
            cursor_ms += 400;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/project_detail_changelog.png"), "PNG");
            });
            cursor_ms += 150;
            QTimer::singleShot(cursor_ms, root_win, [root_win]() {
                if (auto* pdv = root_win->findChild<QObject*>(QStringLiteral("projectDetailView"))) {
                    pdv->setProperty("activeTab", QStringLiteral("versions"));
                }
            });
            cursor_ms += 500;
            QTimer::singleShot(cursor_ms, root_win, [root_win, capture_dir]() {
                root_win->grabWindow().save(capture_dir + QStringLiteral("/project_detail_versions.png"), "PNG");
            });

            QTimer::singleShot(cursor_ms + 250, &app, &QCoreApplication::quit);
        }
    }

    return app.exec();
}
