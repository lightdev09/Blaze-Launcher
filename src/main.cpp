#include "ui/blaze_backend.h"
#include "ui/hero_scene_3d.h"

#include <QCoreApplication>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStringList>
#include <QSurfaceFormat>
#include <QUrl>

int main(int argc, char* argv[]) {
    // Use native OpenGL 3.3 Core so our live 4x MSAA 3D voxel viewport embeds directly in Qt Quick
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

    // Load bundled Blaze Pixel display font from Qt resources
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

    // Support Desktop Shortcut CLI flag: BlazeLauncher.exe --launch <instance_id>
    const QStringList args = QCoreApplication::arguments();
    for (int i = 1; i < args.size(); ++i) {
        if (args[i] == QStringLiteral("--launch") && i + 1 < args.size()) {
            backend.launchFromCli(args[i + 1]);
            break;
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
    return app.exec();
}
