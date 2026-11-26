#include "ui/blaze_backend.h"
#include "ui/hero_scene_3d.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSurfaceFormat>
#include <QUrl>

int main(int argc, char* argv[]) {
    // Use native OpenGL 3.3 Core so our live 4x MSAA 3D voxel hero embeds directly in Qt Quick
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

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("blaze"), head_provider);
    engine.rootContext()->setContextProperty(QStringLiteral("blaze"), &backend);

    backend.Initialize();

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
