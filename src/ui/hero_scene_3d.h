#pragma once

#include <QElapsedTimer>
#include <QImage>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QQuickImageProvider>
#include <QString>
#include <QTimer>

namespace blaze::ui {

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

// Live 4x MSAA OpenGL 3.3 3D Voxel Meadow + Interactive 360-degree Player & Cape Preview
class HeroViewportItem : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(QString skinPath READ skinPath WRITE setSkinPath NOTIFY skinPathChanged)
    Q_PROPERTY(QString capePath READ capePath WRITE setCapePath NOTIFY capePathChanged)
    Q_PROPERTY(bool slimArms READ slimArms WRITE setSlimArms NOTIFY slimArmsChanged)
    Q_PROPERTY(bool showCape READ showCape WRITE setShowCape NOTIFY showCapeChanged)
    Q_PROPERTY(float yawOffset READ yawOffset WRITE setYawOffset NOTIFY yawOffsetChanged)

public:
    explicit HeroViewportItem(QQuickItem* parent = nullptr);

    Renderer* createRenderer() const override;

    QString skinPath() const { return skin_path_; }
    void setSkinPath(const QString& path);

    QString capePath() const { return cape_path_; }
    void setCapePath(const QString& path);

    bool slimArms() const { return slim_arms_; }
    void setSlimArms(bool slim);

    bool showCape() const { return show_cape_; }
    void setShowCape(bool show);

    float yawOffset() const { return yaw_offset_; }
    void setYawOffset(float yaw_deg);

    QImage TakePendingSkin(bool& out_dirty);
    QImage TakePendingCape(bool& out_dirty, bool& out_has_cape_tex);
    float ElapsedSeconds() const;

signals:
    void skinPathChanged();
    void capePathChanged();
    void slimArmsChanged();
    void showCapeChanged();
    void yawOffsetChanged();

private:
    QString skin_path_;
    QString cape_path_;
    bool slim_arms_ = false;
    bool show_cape_ = true;
    float yaw_offset_ = 0.0f;

    mutable QMutex skin_mutex_;
    QImage current_skin_;
    QImage current_cape_;
    bool skin_dirty_ = true;
    bool cape_dirty_ = false;
    bool has_cape_tex_ = false;

    QTimer frame_timer_;
    QElapsedTimer clock_;
};

} // namespace blaze::ui
