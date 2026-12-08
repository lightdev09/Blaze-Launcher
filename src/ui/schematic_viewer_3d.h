#pragma once

#include "core/schematic_parser.h"

#include <QImage>
#include <QMutex>
#include <QQuickFramebufferObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QVector3D>

#include <atomic>
#include <memory>
#include <thread>
#include <vector>

namespace blaze::ui {

struct SchematicMeshVertex {
    float x, y, z;
    float nx, ny, nz;
    float u, v;
    float r, g, b;
};

struct SchematicRenderPayload {
    std::vector<SchematicMeshVertex> opaque_verts;
    std::vector<SchematicMeshVertex> cutout_verts;
    std::vector<SchematicMeshVertex> translucent_verts;
    std::vector<float> grid_lines; // x,y,z pairs
    QImage atlas_image;
    bool atlas_dirty = false;
    uint64_t revision = 0;
};

// Interactive OpenGL 3.3 Core 3D Schematic Viewer for QML (Left-drag Orbit, Right-drag Pan, Scroll Zoom)
class SchematicViewportItem : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(QString schematicPath READ schematicPath WRITE setSchematicPath NOTIFY schematicPathChanged)
    Q_PROPERTY(QString instanceGameDir READ instanceGameDir WRITE setInstanceGameDir NOTIFY contextChanged)
    Q_PROPERTY(QString mcVersion READ mcVersion WRITE setMcVersion NOTIFY contextChanged)
    Q_PROPERTY(int maxSliceY READ maxSliceY WRITE setMaxSliceY NOTIFY maxSliceYChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadStateChanged)
    Q_PROPERTY(QString errorText READ errorText NOTIFY loadStateChanged)
    Q_PROPERTY(QVariantMap schematicMeta READ schematicMeta NOTIFY loadStateChanged)
    Q_PROPERTY(QVariantList materialList READ materialList NOTIFY loadStateChanged)

public:
    explicit SchematicViewportItem(QQuickItem* parent = nullptr);
    ~SchematicViewportItem() override;

    Renderer* createRenderer() const override;

    QString schematicPath() const { return schematic_path_; }
    void setSchematicPath(const QString& path);

    QString instanceGameDir() const { return instance_game_dir_; }
    void setInstanceGameDir(const QString& dir);

    QString mcVersion() const { return mc_version_; }
    void setMcVersion(const QString& ver);

    int maxSliceY() const { return max_slice_y_; }
    void setMaxSliceY(int y);

    bool loading() const { return loading_; }
    QString errorText() const { return error_text_; }
    QVariantMap schematicMeta() const { return schematic_meta_; }
    QVariantList materialList() const { return material_list_; }

    Q_INVOKABLE void resetCamera();
    Q_INVOKABLE void orbitBy(float dx, float dy);
    Q_INVOKABLE void panBy(float dx, float dy);
    Q_INVOKABLE void zoomBy(float wheelSteps);

    struct CameraState {
        QVector3D target{0.0f, 0.0f, 0.0f};
        float yaw_deg = 40.0f;
        float pitch_deg = 26.0f;
        float distance = 28.0f;
    };

    struct CachedAtlasData;

    CameraState GetCameraState() const;
    std::shared_ptr<SchematicRenderPayload> GetRenderPayload(uint64_t last_seen_rev, bool& out_changed) const;

signals:
    void schematicPathChanged();
    void contextChanged();
    void maxSliceYChanged();
    void loadStateChanged();

private:
    void StartLoadAsync();
    void RebuildMeshForSlice();

    QString schematic_path_;
    QString instance_game_dir_;
    QString mc_version_;
    int max_slice_y_ = 0;

    bool loading_ = false;
    QString error_text_;
    QVariantMap schematic_meta_;
    QVariantList material_list_;

    mutable QMutex state_mutex_;
    CameraState camera_;
    CameraState default_camera_;
    float scene_radius_ = 16.0f;

    std::shared_ptr<core::SchematicData> loaded_data_;
    std::shared_ptr<CachedAtlasData> cached_atlas_;
    std::shared_ptr<SchematicRenderPayload> payload_;
    uint64_t payload_rev_ = 0;

    std::atomic<uint64_t> load_generation_{0};
    std::thread load_thread_;
};

} // namespace blaze::ui
