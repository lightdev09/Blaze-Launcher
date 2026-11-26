#pragma once

#include <cstdint>
#include <string>

namespace blaze::ui {

// Renders a live 3D Minecraft voxel island + animated player with cape into an OpenGL FBO texture
// that RmlUi displays inside the rounded Hero Banner, plus a crisp 2D player head avatar texture.
class HeroScene3D {
public:
    HeroScene3D() = default;
    ~HeroScene3D();

    HeroScene3D(const HeroScene3D&) = delete;
    HeroScene3D& operator=(const HeroScene3D&) = delete;

    bool Initialize(int width = 960, int height = 340);
    void Shutdown();

    // Load a 64x64 or 64x32 Minecraft skin PNG (or fall back to the built-in Blaze Steve skin)
    void LoadSkinFromFile(const std::string& png_path, bool slim_arms = false);
    void LoadDefaultSkin();

    // Render one animated frame into the offscreen FBO (restores OpenGL state afterwards)
    void Render(float time_seconds, float display_aspect = 0.0f);

    uint32_t HeroTextureId() const { return fbo_color_tex_; }
    int HeroWidth() const { return width_; }
    int HeroHeight() const { return height_; }

    uint32_t HeadTextureId() const { return head_tex_; }
    int HeadSize() const { return 64; }

private:
    void UploadSkinAndHead(const uint8_t* rgba, int w, int h, bool slim_arms);
    void BuildMeshes();

    int width_ = 960;
    int height_ = 340;
    bool initialized_ = false;
    bool slim_arms_ = false;

    uint32_t fbo_ = 0;
    uint32_t fbo_color_tex_ = 0;
    uint32_t fbo_depth_rbo_ = 0;

    uint32_t skin_tex_ = 0;
    uint32_t head_tex_ = 0;

    uint32_t sky_prog_ = 0;
    uint32_t block_prog_ = 0;
    uint32_t skin_prog_ = 0;

    uint32_t sky_vao_ = 0;
    uint32_t sky_vbo_ = 0;

    uint32_t world_vao_ = 0;
    uint32_t world_vbo_ = 0;
    int world_vertex_count_ = 0;

    // 6 textured player limbs (head, torso, right arm, left arm, right leg, left leg) + cape
    uint32_t part_vao_[7]{};
    uint32_t part_vbo_[7]{};
};

} // namespace blaze::ui
