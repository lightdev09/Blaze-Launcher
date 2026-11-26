#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QQuickImageResponse>
#include <QRunnable>
#include <QSize>
#include <QString>

namespace blaze::ui {

// Asynchronous disk-cached remote icon provider (`image://modicon/<base64url_of_http_url>`)
// Decodes PNG, JPEG, GIF, SVG, ICO via Qt AND WebP natively via Windows 11 WIC (IWICImagingFactory)
// so every Modrinth (.webp/.png/.svg) and CurseForge icon renders crisply with zero missing thumbnails!
class ModIconProvider : public QQuickAsyncImageProvider {
public:
    QQuickImageResponse* requestImageResponse(const QString& id, const QSize& requested_size) override;
};

} // namespace blaze::ui
