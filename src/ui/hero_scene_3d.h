#pragma once

#include <QImage>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QQuickImageProvider>
#include <QString>
#include <QTimer>
#include <QElapsedTimer>

namespace blaze::ui {

// Generates a classic Blaze-themed 64x64 RGBA8 skin image and extracts a crisp 64x64 head avatar
QImage BuildDefaultSkinImage();
QImage LoadNormalizedSkinImage(const QString& png_path);
QImage ExtractHeadAvatar(const QImage& skin_64x64);

// Serves `image://blaze/head/<rev>` cleanly to QML Image elements
class PlayerHeadProvider : public QQuickImageProvider {
public:
    PlayerHeadProvider();

    void SetSkinPath(const QString& png_path);
    QImage requestImage(const QString& id, QSize* size, const QSize& requested_size) override;

private:
    mutable QMutex mutex_;
    QImage head_image_;
};

// Live 4x MSAA OpenGL 3.3 3D Voxel Meadow + Animated Waving Player embedded directly in QML
class HeroViewportItem : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(QString skinPath READ skinPath WRITE setSkinPath NOTIFY skinPathChanged)

public:
    explicit HeroViewportItem(QQuickItem* parent = nullptr);

    Renderer* createRenderer() const override;

    QString skinPath() const { return skin_path_; }
    void setSkinPath(const QString& path);

    QImage TakePendingSkin(bool& out_dirty);
    float ElapsedSeconds() const;

signals:
    void skinPathChanged();

private:
    QString skin_path_;
    mutable QMutex skin_mutex_;
    QImage current_skin_;
    bool skin_dirty_ = true;

    QTimer frame_timer_;
    QElapsedTimer clock_;
};

} // namespace blaze::ui
