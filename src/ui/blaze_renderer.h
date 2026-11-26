#pragma once

#include <RmlUi_Renderer_GL3.h>

namespace blaze::ui {

class HeroScene3D;

// Extends RmlUi's GL3 renderer with stb_image PNG/JPG support and zero-copy live OpenGL textures
// (`blaze://hero_viewport` and `blaze://player_head`).
class BlazeRenderInterface : public RenderInterface_GL3 {
public:
    void SetHeroScene(HeroScene3D* scene) { hero_scene_ = scene; }

    Rml::TextureHandle LoadTexture(Rml::Vector2i& texture_dimensions, const Rml::String& source) override;
    void ReleaseTexture(Rml::TextureHandle texture_handle) override;

private:
    HeroScene3D* hero_scene_ = nullptr;
};

} // namespace blaze::ui
