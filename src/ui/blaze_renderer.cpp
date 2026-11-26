#include "ui/blaze_renderer.h"
#include "ui/hero_scene_3d.h"

#include <RmlUi/Core/Core.h>
#include <RmlUi/Core/FileInterface.h>
#include <RmlUi/Core/Log.h>

#define STB_IMAGE_IMPLEMENTATION
#include <stb_image.h>

#include <vector>

namespace blaze::ui {

Rml::TextureHandle BlazeRenderInterface::LoadTexture(Rml::Vector2i& texture_dimensions, const Rml::String& source) {
    if (hero_scene_) {
        if (source == "blaze://hero_viewport" || source.find("blaze://hero_viewport") != Rml::String::npos) {
            texture_dimensions.x = hero_scene_->HeroWidth();
            texture_dimensions.y = hero_scene_->HeroHeight();
            return static_cast<Rml::TextureHandle>(hero_scene_->HeroTextureId());
        }
        if (source == "blaze://player_head" || source.find("blaze://player_head") != Rml::String::npos) {
            texture_dimensions.x = hero_scene_->HeadSize();
            texture_dimensions.y = hero_scene_->HeadSize();
            return static_cast<Rml::TextureHandle>(hero_scene_->HeadTextureId());
        }
    }

    Rml::FileInterface* fi = Rml::GetFileInterface();
    Rml::FileHandle fh = fi->Open(source);
    if (!fh) {
        return RenderInterface_GL3::LoadTexture(texture_dimensions, source);
    }

    fi->Seek(fh, 0, SEEK_END);
    size_t size = fi->Tell(fh);
    fi->Seek(fh, 0, SEEK_SET);
    std::vector<uint8_t> raw(size);
    fi->Read(raw.data(), size, fh);
    fi->Close(fh);

    int w = 0, h = 0, channels = 0;
    unsigned char* pixels = stbi_load_from_memory(raw.data(), static_cast<int>(raw.size()), &w, &h, &channels, 4);
    if (!pixels) {
        return RenderInterface_GL3::LoadTexture(texture_dimensions, source);
    }

    // RmlUi GL3 expects premultiplied RGBA8
    const size_t byte_count = static_cast<size_t>(w) * static_cast<size_t>(h) * 4;
    for (size_t i = 0; i < byte_count; i += 4) {
        unsigned int a = pixels[i + 3];
        pixels[i + 0] = static_cast<unsigned char>((pixels[i + 0] * a) / 255U);
        pixels[i + 1] = static_cast<unsigned char>((pixels[i + 1] * a) / 255U);
        pixels[i + 2] = static_cast<unsigned char>((pixels[i + 2] * a) / 255U);
    }

    texture_dimensions.x = w;
    texture_dimensions.y = h;
    Rml::TextureHandle handle = GenerateTexture({pixels, byte_count}, texture_dimensions);
    stbi_image_free(pixels);
    return handle;
}

void BlazeRenderInterface::ReleaseTexture(Rml::TextureHandle texture_handle) {
    if (hero_scene_) {
        if (texture_handle == static_cast<Rml::TextureHandle>(hero_scene_->HeroTextureId()) ||
            texture_handle == static_cast<Rml::TextureHandle>(hero_scene_->HeadTextureId())) {
            // Owned by HeroScene3D FBO / skin uploader
            return;
        }
    }
    RenderInterface_GL3::ReleaseTexture(texture_handle);
}

} // namespace blaze::ui
