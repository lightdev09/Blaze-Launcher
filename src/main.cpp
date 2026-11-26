#include "ui/blaze_backend.h"
#include "ui/hero_scene_3d.h"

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

    int font_id = QFontDatabase::addApplicationFont(
        QStringLiteral(":/qt/qml/BlazeLauncher/assets/fonts/BlazePixel.ttf"));
    if (font_id >= 0) {
        const QStringList families = QFontDatabase::applicationFontFamilies(font_id);
        if (!families.isEmpty()) {
            backend.SetPixelFontFamily(families.first());
        }
    }

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("blaze"), head_provider);
    engine.rootContext()->setContextProperty(QStringLiteral("blaze"), &backend);

    backend.Initialize();

    QString capture_dir;
    const QStringList args = QCoreApplication::arguments();
    for (int i = 1; i < args.size(); ++i) {
        if (args[i] == QStringLiteral("--launch") && i + 1 < args.size()) {
            backend.launchFromCli(args[i + 1]);
        } else if (args[i] == QStringLiteral("--capture-ui") && i + 1 < args.size()) {
            capture_dir = args[i + 1];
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
            for (int idx = 0; idx < kTabs.size(); ++idx) {
                QString tab = kTabs[idx];
                QTimer::singleShot(900 + idx * 450, root_win, [root_win, tab]() {
                    root_win->setProperty("activeTab", tab);
                });
                QTimer::singleShot(1250 + idx * 450, root_win, [root_win, capture_dir, tab]() {
                    QImage shot = root_win->grabWindow();
                    shot.save(capture_dir + QStringLiteral("/") + tab + QStringLiteral(".png"), "PNG");
                });
            }
            QTimer::singleShot(1400 + kTabs.size() * 450, &app, &QCoreApplication::quit);
        }
    }

    return app.exec();
}
