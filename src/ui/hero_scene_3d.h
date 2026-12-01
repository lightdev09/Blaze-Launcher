#pragma once

#include <QElapsedTimer>
#include <QImage>
#include <QMap>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QQuickImageProvider>
#include <QString>
#include <QTimer>

namespace blaze::ui {

// Built-in default skin preset IDs: "steve", "alex", "ari", "kai", "noor", "sunny", "zuri", "blaze"
QImage BuildDefaultSkinImage();
QImage BuildPresetSkinImage(const QString& preset_id);
QImage LoadNormalizedSkinImage(const QString& png_path_or_preset);
QImage ExtractHeadAvatar(const QImage& skin_64x64);

// Renders a crisp 3D-shaded isometric upper-body portrait (with 3D hat/crown & jacket layers!)
// for skin selector cards — matches Modrinth's 3D portrait card aesthetic natively in C++.
QImage RenderSkinPortrait3D(const QImage& skin_64x64, bool slim_arms);

// Renders a crisp 3D-shaded angled voxel cape portrait for owned cape cards (matching SkinPortraitCard).
QImage RenderCapePortrait3D(const QImage& cape_64x32);

// Serves:
//   `image://blaze/head/<rev>`                     -> 64x64 2-layer head avatar of active account
//   `image://blaze/portrait/preset:<id>`           -> 3D shaded upper-body portrait of default preset
//   `image://blaze/portrait/file:<slim>:<b64path>` -> 3D shaded upper-body portrait of any local PNG
//   `image://blaze/cape/<b64path>`                 -> 3D shaded angled cape portrait of any local cape PNG
class PlayerHeadProvider : public QQuickImageProvider {
public:
    PlayerHeadProvider();

    void SetSkinPath(const QString& png_path);
    void ClearPortraitCache();
    QImage requestImage(const QString& id, QSize* size, const QSize& requested_size) override;

private:
    mutable QMutex mutex_;
    QImage head_image_;
    QMap<QString, QImage> portrait_cache_;
};

// Live 4x MSAA OpenGL 3.3 3D Character & Cape Viewport (supports both Studio Stage & Voxel Meadow)
class HeroViewportItem : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(QString skinPath READ skinPath WRITE setSkinPath NOTIFY skinPathChanged)
    Q_PROPERTY(QString capePath READ capePath WRITE setCapePath NOTIFY capePathChanged)
    Q_PROPERTY(bool slimArms READ slimArms WRITE setSlimArms NOTIFY slimArmsChanged)
    Q_PROPERTY(bool showCape READ showCape WRITE setShowCape NOTIFY showCapeChanged)
    Q_PROPERTY(bool studioMode READ studioMode WRITE setStudioMode NOTIFY studioModeChanged)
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

    bool studioMode() const { return studio_mode_; }
    void setStudioMode(bool studio);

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
    void studioModeChanged();
    void yawOffsetChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData& value) override;

private:
    void UpdateAnimationTimer();

    QString skin_path_;
    QString cape_path_;
    bool slim_arms_ = false;
    bool show_cape_ = true;
    bool studio_mode_ = false;
    float yaw_offset_ = 0.0f;

    mutable QMutex skin_mutex_;
    QImage current_skin_;
    QImage current_cape_;
    bool skin_dirty_ = true;
    bool cape_dirty_ = false;
    bool has_cape_tex_ = false;

    QTimer frame_timer_;
    QElapsedTimer clock_;
    QMetaObject::Connection win_vis_conn_;
    QMetaObject::Connection win_state_conn_;
};

} // namespace blaze::ui
