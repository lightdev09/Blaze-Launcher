#include "ui/hero_scene_3d.h"

#include <QByteArray>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QOpenGLFunctions_3_3_Core>
#include <QQuickOpenGLUtils>
#include <QQuickWindow>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <limits>
#include <vector>

namespace blaze::ui {

namespace {

constexpr float kPi = 3.14159265359f;

struct Mat4 {
    float m[16]{};

    static Mat4 Identity() {
        Mat4 r;
        r.m[0] = r.m[5] = r.m[10] = r.m[15] = 1.0f;
        return r;
    }

    static Mat4 Multiply(const Mat4& a, const Mat4& b) {
        Mat4 r;
        for (int col = 0; col < 4; ++col) {
            for (int row = 0; row < 4; ++row) {
                float sum = 0.0f;
                for (int k = 0; k < 4; ++k) {
                    sum += a.m[k * 4 + row] * b.m[col * 4 + k];
                }
                r.m[col * 4 + row] = sum;
            }
        }
        return r;
    }

    static Mat4 Translate(float x, float y, float z) {
        Mat4 r = Identity();
        r.m[12] = x;
        r.m[13] = y;
        r.m[14] = z;
        return r;
    }

    static Mat4 RotateX(float rad) {
        Mat4 r = Identity();
        float c = std::cos(rad), s = std::sin(rad);
        r.m[5] = c;  r.m[9] = -s;
        r.m[6] = s;  r.m[10] = c;
        return r;
    }

    static Mat4 RotateY(float rad) {
        Mat4 r = Identity();
        float c = std::cos(rad), s = std::sin(rad);
        r.m[0] = c;  r.m[8] = s;
        r.m[2] = -s; r.m[10] = c;
        return r;
    }

    static Mat4 RotateZ(float rad) {
        Mat4 r = Identity();
        float c = std::cos(rad), s = std::sin(rad);
        r.m[0] = c; r.m[4] = -s;
        r.m[1] = s; r.m[5] = c;
        return r;
    }

    static Mat4 Perspective(float fov_rad, float aspect, float znear, float zfar) {
        Mat4 r;
        float f = 1.0f / std::tan(fov_rad * 0.5f);
        r.m[0] = f / aspect;
        r.m[5] = f;
        r.m[10] = (zfar + znear) / (znear - zfar);
        r.m[11] = -1.0f;
        r.m[14] = (2.0f * zfar * znear) / (znear - zfar);
        return r;
    }

    static Mat4 LookAt(float ex, float ey, float ez, float cx, float cy, float cz) {
        float fx = cx - ex, fy = cy - ey, fz = cz - ez;
        float fl = std::sqrt(fx * fx + fy * fy + fz * fz);
        fx /= fl; fy /= fl; fz /= fl;

        float ux = 0.0f, uy = 1.0f, uz = 0.0f;
        float sx = fy * uz - fz * uy;
        float sy = fz * ux - fx * uz;
        float sz = fx * uy - fy * ux;
        float sl = std::sqrt(sx * sx + sy * sy + sz * sz);
        sx /= sl; sy /= sl; sz /= sl;

        float nux = sy * fz - sz * fy;
        float nuy = sz * fx - sx * fz;
        float nuz = sx * fy - sy * fx;

        Mat4 r = Identity();
        r.m[0] = sx;  r.m[4] = sy;  r.m[8] = sz;
        r.m[1] = nux; r.m[5] = nuy; r.m[9] = nuz;
        r.m[2] = -fx; r.m[6] = -fy; r.m[10] = -fz;
        r.m[12] = -(sx * ex + sy * ey + sz * ez);
        r.m[13] = -(nux * ex + nuy * ey + nuz * ez);
        r.m[14] = (fx * ex + fy * ey + fz * ez);
        return r;
    }
};

const char* kSkyVs = R"(#version 330 core
layout(location = 0) in vec2 aPos;
out vec2 vUv;
void main() {
    vUv = vec2(aPos.x * 0.5 + 0.5, 0.5 - aPos.y * 0.5);
    gl_Position = vec4(aPos, 0.999, 1.0);
}
)";

const char* kSkyFs = R"(#version 330 core
in vec2 vUv;
uniform float uTime;
uniform float uAspect;
uniform int uStudioMode;
out vec4 FragColor;
void main() {
    if (uStudioMode == 1) {
        // Seamless #111318 (rgb 17,19,24) studio backdrop — zero visible border seam!
        vec3 baseBg = vec3(17.0 / 255.0, 19.0 / 255.0, 24.0 / 255.0);
        vec2 centered = (vUv - vec2(0.5, 0.44)) * vec2(uAspect * 1.35, 1.0);
        float glow = exp(-dot(centered, centered) * 7.5);
        vec3 bg = baseBg + vec3(0.032, 0.026, 0.022) * glow;

        // Soft elliptical floor contact shadow beneath boots
        vec2 footDelta = (vUv - vec2(0.5, 0.835)) / vec2(0.22, 0.028);
        float shadow = exp(-dot(footDelta, footDelta) * 1.8);
        bg *= (1.0 - shadow * 0.55);
        FragColor = vec4(bg, 1.0);
        return;
    }

    float t = clamp(vUv.y, 0.0, 1.0);
    // Warm Volcanic Blaze Sunset Sky
    vec3 cTop  = vec3(0.09, 0.10, 0.14);
    vec3 cMid  = vec3(0.24, 0.15, 0.14);
    vec3 cWarm = vec3(0.85, 0.42, 0.16);
    vec3 cLow  = vec3(1.00, 0.72, 0.34);

    vec3 col = mix(cTop, cMid, smoothstep(0.0, 0.42, t));
    col = mix(col, cWarm, smoothstep(0.35, 0.74, t));
    col = mix(col, cLow, smoothstep(0.70, 1.0, t));

    vec2 sunPos = vec2(0.24, 0.44);
    vec2 d = (vUv - sunPos) * vec2(max(uAspect, 1.0), 1.0);
    float dist = length(d);
    col += vec3(1.0, 0.76, 0.38) * exp(-dist * 4.0) * 0.62;
    if (abs(d.x) < 0.10 && abs(d.y) < 0.10) {
        col = mix(col, vec3(1.0, 0.95, 0.82), 0.94);
    }

    col *= mix(1.0, 0.55, smoothstep(0.76, 1.0, t));
    FragColor = vec4(col, 1.0);
}
)";

const char* kBlockVs = R"(#version 330 core
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec3 aColor;
uniform mat4 uMVP;
out vec3 vNormal;
out vec3 vColor;
void main() {
    vNormal = aNormal;
    vColor = aColor;
    gl_Position = uMVP * vec4(aPos, 1.0);
}
)";

const char* kBlockFs = R"(#version 330 core
in vec3 vNormal;
in vec3 vColor;
out vec4 FragColor;
void main() {
    vec3 sunDir = normalize(vec3(-0.65, 0.72, 0.45));
    float ndl = max(dot(normalize(vNormal), sunDir), 0.0);
    vec3 ambient = mix(vec3(0.32, 0.30, 0.36), vec3(0.62, 0.56, 0.50), vNormal.y * 0.5 + 0.5);
    vec3 lit = vColor * (ambient + vec3(0.98, 0.82, 0.60) * ndl * 0.68);
    FragColor = vec4(lit, 1.0);
}
)";

const char* kSkinVs = R"(#version 330 core
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aUv;
uniform mat4 uMVP;
uniform mat4 uModel;
out vec3 vNormal;
out vec2 vUv;
void main() {
    vNormal = mat3(uModel) * aNormal;
    vUv = aUv;
    gl_Position = uMVP * vec4(aPos, 1.0);
}
)";

const char* kSkinFs = R"(#version 330 core
in vec3 vNormal;
in vec2 vUv;
uniform sampler2D uSkin;
uniform int uUseCapeColor;
out vec4 FragColor;
void main() {
    vec4 tex = vec4(1.0);
    vec3 baseColor;
    if (uUseCapeColor == 1) {
        vec2 capeUv = fract(vUv);
        vec3 topC = vec3(0.98, 0.54, 0.16);
        vec3 botC = vec3(0.72, 0.20, 0.10);
        baseColor = mix(topC, botC, capeUv.y);
        float border = step(capeUv.x, 0.11) + step(0.89, capeUv.x) + step(capeUv.y, 0.07) + step(0.93, capeUv.y);
        if (border > 0.5) baseColor = vec3(0.18, 0.10, 0.08);
        vec2 p = abs(capeUv - vec2(0.5, 0.48)) * vec2(1.0, 1.5);
        if (p.x + p.y < 0.24) baseColor = vec3(1.0, 0.88, 0.45);
    } else {
        tex = texture(uSkin, vUv);
        if (tex.a < 0.08) discard;
        baseColor = tex.rgb;
    }
    vec3 n = normalize(vNormal);
    // Crisp Minecraft directional face contrast so front, side, and top voxel planes pop cleanly
    float axial = 0.84
                + max(n.y, 0.0) * 0.18
                - max(-n.y, 0.0) * 0.28
                + max(n.z, 0.0) * 0.14
                - abs(n.x) * 0.12;
    vec3 keyLight = normalize(vec3(0.22, 0.65, 0.72));
    float ndl = max(dot(n, keyLight), 0.0);
    vec3 lit = baseColor * clamp(axial * 0.82 + 0.24 * ndl, 0.45, 1.08);
    FragColor = vec4(lit, tex.a);
}
)";

struct ColorVertex {
    float x, y, z;
    float nx, ny, nz;
    float r, g, b;
};

struct SkinVertex {
    float x, y, z;
    float nx, ny, nz;
    float u, v;
};

void PushColoredBox(std::vector<ColorVertex>& out,
                    float cx, float cy, float cz,
                    float sx, float sy, float sz,
                    std::array<float, 3> top_c,
                    std::array<float, 3> side_c,
                    std::array<float, 3> bot_c) {
    float hx = sx * 0.5f, hy = sy * 0.5f, hz = sz * 0.5f;
    float x0 = cx - hx, x1 = cx + hx;
    float y0 = cy - hy, y1 = cy + hy;
    float z0 = cz - hz, z1 = cz + hz;

    auto quad = [&](float ax, float ay, float az,
                    float bx, float by, float bz,
                    float dx, float dy, float dz,
                    float ex, float ey, float ez,
                    float nx, float ny, float nz,
                    std::array<float, 3> c) {
        out.push_back({ax, ay, az, nx, ny, nz, c[0], c[1], c[2]});
        out.push_back({bx, by, bz, nx, ny, nz, c[0], c[1], c[2]});
        out.push_back({dx, dy, dz, nx, ny, nz, c[0], c[1], c[2]});
        out.push_back({ax, ay, az, nx, ny, nz, c[0], c[1], c[2]});
        out.push_back({dx, dy, dz, nx, ny, nz, c[0], c[1], c[2]});
        out.push_back({ex, ey, ez, nx, ny, nz, c[0], c[1], c[2]});
    };

    quad(x0, y1, z0, x0, y1, z1, x1, y1, z1, x1, y1, z0, 0, 1, 0, top_c);
    quad(x0, y0, z1, x0, y0, z0, x1, y0, z0, x1, y0, z1, 0, -1, 0, bot_c);
    quad(x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1, 0, 0, 1, side_c);
    quad(x1, y0, z0, x0, y0, z0, x0, y1, z0, x1, y1, z0, 0, 0, -1, side_c);
    quad(x1, y0, z1, x1, y0, z0, x1, y1, z0, x1, y1, z1, 1, 0, 0, side_c);
    quad(x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0, -1, 0, 0, side_c);
}

std::vector<SkinVertex> BuildMinecraftPartBox(float x0, float y0, float z0,
                                              float x1, float y1, float z1,
                                              int tex_u, int tex_v,
                                              int pw, int ph, int pd,
                                              float tex_w = 64.0f, float tex_h = 64.0f) {
    std::vector<SkinVertex> out;
    out.reserve(36);

    auto face = [&](float ax, float ay, float az, float au, float av,
                    float bx, float by, float bz, float bu, float bv,
                    float cx, float cy, float cz, float cu, float cv,
                    float dx, float dy, float dz, float du, float dv,
                    float nx, float ny, float nz) {
        out.push_back({ax, ay, az, nx, ny, nz, au / tex_w, av / tex_h});
        out.push_back({bx, by, bz, nx, ny, nz, bu / tex_w, bv / tex_h});
        out.push_back({cx, cy, cz, nx, ny, nz, cu / tex_w, cv / tex_h});
        out.push_back({ax, ay, az, nx, ny, nz, au / tex_w, av / tex_h});
        out.push_back({cx, cy, cz, nx, ny, nz, cu / tex_w, cv / tex_h});
        out.push_back({dx, dy, dz, nx, ny, nz, du / tex_w, dv / tex_h});
    };

    float u = static_cast<float>(tex_u);
    float v = static_cast<float>(tex_v);
    float w = static_cast<float>(pw);
    float h = static_cast<float>(ph);
    float d = static_cast<float>(pd);

    // Front (+Z)
    face(x0, y1, z1, u + d, v + d,
         x1, y1, z1, u + d + w, v + d,
         x1, y0, z1, u + d + w, v + d + h,
         x0, y0, z1, u + d, v + d + h, 0, 0, 1);

    // Back (-Z)
    face(x1, y1, z0, u + d + w + d, v + d,
         x0, y1, z0, u + d + w + d + w, v + d,
         x0, y0, z0, u + d + w + d + w, v + d + h,
         x1, y0, z0, u + d + w + d, v + d + h, 0, 0, -1);

    // Left (-X)
    face(x0, y1, z0, u, v + d,
         x0, y1, z1, u + d, v + d,
         x0, y0, z1, u + d, v + d + h,
         x0, y0, z0, u, v + d + h, -1, 0, 0);

    // Right (+X)
    face(x1, y1, z1, u + d + w, v + d,
         x1, y1, z0, u + d + w + d, v + d,
         x1, y0, z0, u + d + w + d, v + d + h,
         x1, y0, z1, u + d + w, v + d + h, 1, 0, 0);

    // Top (+Y)
    face(x0, y1, z0, u + d, v,
         x1, y1, z0, u + d + w, v,
         x1, y1, z1, u + d + w, v + d,
         x0, y1, z1, u + d, v + d, 0, 1, 0);

    // Bottom (-Y)
    face(x0, y0, z1, u + d + w, v,
         x1, y0, z1, u + d + w + w, v,
         x1, y0, z0, u + d + w + w, v + d,
         x0, y0, z0, u + d + w, v + d, 0, -1, 0);

    return out;
}

// Part indices (Base + Full 2nd Overlay Layer + Slim Arms + Capes = 18 parts):
//  0: Head Base (0,0)         10: Hat Overlay (32,0)
//  1: Body Base (16,16)       11: Jacket Overlay (16,32)
//  2: RArm 4px (40,16)        12: RSleeve 4px (40,32)
//  3: LArm 4px (32,48)        13: LSleeve 4px (48,48)
//  4: RLeg (0,16)             14: RPants (0,32)
//  5: LLeg (16,48)            15: LPants (0,48)
//  6: Procedural Cape
//  7: RArm 3px (40,16)        16: RSleeve 3px (40,32)
//  8: LArm 3px (32,48)        17: LSleeve 3px (48,48)
//  9: Textured 64x32 Cape
constexpr int kNumParts = 18;

class HeroRenderer : public QQuickFramebufferObject::Renderer, protected QOpenGLFunctions_3_3_Core {
public:
    HeroRenderer() {
        gl_ready_ = initializeOpenGLFunctions();
        if (gl_ready_) {
            InitResources();
        }
    }

    ~HeroRenderer() override {
        if (!gl_ready_) return;
        if (skin_tex_) glDeleteTextures(1, &skin_tex_);
        if (cape_tex_) glDeleteTextures(1, &cape_tex_);
        if (sky_prog_) glDeleteProgram(sky_prog_);
        if (block_prog_) glDeleteProgram(block_prog_);
        if (skin_prog_) glDeleteProgram(skin_prog_);
        if (sky_vao_) glDeleteVertexArrays(1, &sky_vao_);
        if (sky_vbo_) glDeleteBuffers(1, &sky_vbo_);
        if (world_vao_) glDeleteVertexArrays(1, &world_vao_);
        if (world_vbo_) glDeleteBuffers(1, &world_vbo_);
        for (int i = 0; i < kNumParts; ++i) {
            if (part_vao_[i]) glDeleteVertexArrays(1, &part_vao_[i]);
            if (part_vbo_[i]) glDeleteBuffers(1, &part_vbo_[i]);
        }
    }

    QOpenGLFramebufferObject* createFramebufferObject(const QSize& size) override {
        QOpenGLFramebufferObjectFormat fmt;
        fmt.setAttachment(QOpenGLFramebufferObject::CombinedDepthStencil);
        fmt.setSamples(4);
        return new QOpenGLFramebufferObject(size, fmt);
    }

    void synchronize(QQuickFramebufferObject* item) override {
        auto* hero = static_cast<HeroViewportItem*>(item);
        if (!hero) return;
        time_sec_ = hero->ElapsedSeconds();
        slim_arms_ = hero->slimArms();
        show_cape_ = hero->showCape();
        studio_mode_ = hero->studioMode();
        yaw_rad_ = hero->yawOffset() * kPi / 180.0f;
        window_ = hero->window();

        bool dirty = false;
        QImage img = hero->TakePendingSkin(dirty);
        if (dirty && !img.isNull()) {
            pending_skin_ = img;
            has_pending_skin_ = true;
        }

        bool c_dirty = false;
        bool has_ctex = false;
        QImage cimg = hero->TakePendingCape(c_dirty, has_ctex);
        has_real_cape_tex_ = has_ctex;
        if (c_dirty && !cimg.isNull()) {
            pending_cape_ = cimg;
            has_pending_cape_ = true;
        }
    }

    void render() override {
        if (!gl_ready_ || !sky_prog_ || !block_prog_ || !skin_prog_) return;

        if (has_pending_skin_) {
            UploadTexture(skin_tex_, pending_skin_);
            pending_skin_ = QImage();
            has_pending_skin_ = false;
        }
        if (has_pending_cape_) {
            UploadTexture(cape_tex_, pending_cape_);
            pending_cape_ = QImage();
            has_pending_cape_ = false;
        }

        const QSize sz = framebufferObject()->size();
        const int w = std::max(1, sz.width());
        const int h = std::max(1, sz.height());
        const float aspect = static_cast<float>(w) / static_cast<float>(h);

        glViewport(0, 0, w, h);
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_STENCIL_TEST);
        glDisable(GL_BLEND);
        glDisable(GL_CULL_FACE);

        glClearColor(0.071f, 0.075f, 0.090f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        // 1. Backdrop (Studio spotlight+shadow OR Sunset sky)
        glDisable(GL_DEPTH_TEST);
        glUseProgram(sky_prog_);
        glUniform1f(glGetUniformLocation(sky_prog_, "uTime"), time_sec_);
        glUniform1f(glGetUniformLocation(sky_prog_, "uAspect"), aspect);
        glUniform1i(glGetUniformLocation(sky_prog_, "uStudioMode"), studio_mode_ ? 1 : 0);
        glBindVertexArray(sky_vao_);
        glDrawArrays(GL_TRIANGLES, 0, 6);

        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);

        Mat4 proj = Mat4::Perspective((studio_mode_ ? 26.0f : 35.0f) * kPi / 180.0f, aspect, 0.1f, 60.0f);
        Mat4 view;
        if (studio_mode_) {
            // Sleek Modrinth-proportioned head-to-toe studio framing
            view = Mat4::LookAt(0.0f, 1.12f, 6.25f, 0.0f, 0.98f, 0.0f);
        } else {
            float cam_x = std::sin(time_sec_ * 0.35f) * 0.22f;
            float cam_y = 2.25f + std::sin(time_sec_ * 0.6f) * 0.03f;
            view = Mat4::LookAt(cam_x, cam_y, 6.2f, 0.0f, 1.48f, 0.0f);
        }
        Mat4 vp = Mat4::Multiply(proj, view);

        // 2. Voxel meadow only when NOT in studio mode
        if (!studio_mode_) {
            glUseProgram(block_prog_);
            glUniformMatrix4fv(glGetUniformLocation(block_prog_, "uMVP"), 1, GL_FALSE, vp.m);
            glBindVertexArray(world_vao_);
            glDrawArrays(GL_TRIANGLES, 0, world_vertex_count_);
        }

        // 3. Full 2-Layer 3D Minecraft Character + Cape
        glUseProgram(skin_prog_);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, skin_tex_);
        glUniform1i(glGetUniformLocation(skin_prog_, "uSkin"), 0);

        GLint loc_mvp = glGetUniformLocation(skin_prog_, "uMVP");
        GLint loc_model = glGetUniformLocation(skin_prog_, "uModel");
        GLint loc_cape = glGetUniformLocation(skin_prog_, "uUseCapeColor");

        constexpr float p = 0.0625f;
        float idle_sway = studio_mode_ ? (std::sin(time_sec_ * 0.9f) * 0.05f - 0.26f)
                                       : (std::sin(time_sec_ * 0.7f) * 0.16f);
        float body_yaw = yaw_rad_ + idle_sway;
        float base_y = studio_mode_ ? 0.0f : 1.0f;
        float bob = std::sin(time_sec_ * 2.0f) * (studio_mode_ ? 0.008f : 0.015f);
        Mat4 root = Mat4::Multiply(Mat4::Translate(0.0f, base_y + bob, 0.0f), Mat4::RotateY(body_yaw));

        auto draw_part = [&](int idx, const Mat4& local, bool use_procedural_cape = false) {
            Mat4 model = Mat4::Multiply(root, local);
            Mat4 mvp = Mat4::Multiply(vp, model);
            glUniformMatrix4fv(loc_mvp, 1, GL_FALSE, mvp.m);
            glUniformMatrix4fv(loc_model, 1, GL_FALSE, model.m);
            glUniform1i(loc_cape, use_procedural_cape ? 1 : 0);
            glBindVertexArray(part_vao_[idx]);
            glDrawArrays(GL_TRIANGLES, 0, 36);
        };

        float leg_sway = std::sin(time_sec_ * 1.4f) * (studio_mode_ ? 0.025f : 0.04f);
        Mat4 r_leg_xf = Mat4::Multiply(Mat4::Translate(-2 * p, 12 * p, 0), Mat4::RotateX(leg_sway));
        Mat4 l_leg_xf = Mat4::Multiply(Mat4::Translate(2 * p, 12 * p, 0), Mat4::RotateX(-leg_sway));
        Mat4 body_xf  = Mat4::Translate(0, 12 * p, 0);

        float head_yaw = std::sin(time_sec_ * 1.0f) * (studio_mode_ ? 0.10f : 0.18f);
        float head_pitch = std::sin(time_sec_ * 0.8f) * 0.04f;
        Mat4 head_xf = Mat4::Multiply(Mat4::Translate(0, 24 * p, 0),
                                      Mat4::Multiply(Mat4::RotateY(head_yaw), Mat4::RotateX(head_pitch)));

        float arm_breath = std::sin(time_sec_ * 1.8f) * 0.045f;
        Mat4 r_arm_xf = Mat4::Multiply(Mat4::Translate(-4 * p, 22 * p, 0),
                                       Mat4::Multiply(Mat4::RotateZ(-0.06f - arm_breath * 0.4f), Mat4::RotateX(arm_breath)));
        Mat4 l_arm_xf;
        if (studio_mode_) {
            // Relaxed natural studio stance (both arms resting naturally at sides)
            l_arm_xf = Mat4::Multiply(Mat4::Translate(4 * p, 22 * p, 0),
                                      Mat4::Multiply(Mat4::RotateZ(0.06f + arm_breath * 0.4f), Mat4::RotateX(-arm_breath)));
        } else {
            float wave_z = 2.45f + std::sin(time_sec_ * 4.2f) * 0.28f;
            l_arm_xf = Mat4::Multiply(Mat4::Translate(4 * p, 22 * p, 0),
                                      Mat4::Multiply(Mat4::RotateZ(wave_z), Mat4::RotateX(0.18f)));
        }

        const int r_arm_base = slim_arms_ ? 7 : 2;
        const int l_arm_base = slim_arms_ ? 8 : 3;
        const int r_arm_ovl  = slim_arms_ ? 16 : 12;
        const int l_arm_ovl  = slim_arms_ ? 17 : 13;

        // Pass A: Opaque inner base boxes
        draw_part(4, r_leg_xf);
        draw_part(5, l_leg_xf);
        draw_part(1, body_xf);
        draw_part(0, head_xf);
        draw_part(r_arm_base, r_arm_xf);
        draw_part(l_arm_base, l_arm_xf);

        // Cape (rotated 180 deg around Y so the outer cape face u=1..11 faces outward away from the back,
        // matching official Minecraft's PlayerCapeModel orientation)
        if (show_cape_) {
            float cape_pitch = 0.18f + std::sin(time_sec_ * 2.4f) * 0.07f;
            Mat4 cape_xform = Mat4::Multiply(
                Mat4::Translate(0, 24 * p, -2.2f * p),
                Mat4::Multiply(Mat4::RotateX(cape_pitch), Mat4::RotateY(kPi)));
            if (has_real_cape_tex_ && cape_tex_) {
                glBindTexture(GL_TEXTURE_2D, cape_tex_);
                draw_part(9, cape_xform, false);
                glBindTexture(GL_TEXTURE_2D, skin_tex_);
            } else {
                draw_part(6, cape_xform, true);
            }
        }

        // Pass B: Alpha-tested / Blended 2nd Skin Layer (Hat/Crown, Jacket, Sleeves, Pants!)
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        draw_part(14, r_leg_xf);
        draw_part(15, l_leg_xf);
        draw_part(11, body_xf);
        draw_part(r_arm_ovl, r_arm_xf);
        draw_part(l_arm_ovl, l_arm_xf);
        draw_part(10, head_xf);
        glDisable(GL_BLEND);

        glBindVertexArray(0);
        glUseProgram(0);
        glBindTexture(GL_TEXTURE_2D, 0);
        glDisable(GL_DEPTH_TEST);

        if (window_) {
            QQuickOpenGLUtils::resetOpenGLState();
        }
    }

private:
    GLuint CompileProgram(const char* vs_src, const char* fs_src) {
        auto compile = [&](GLenum type, const char* src) -> GLuint {
            GLuint s = glCreateShader(type);
            glShaderSource(s, 1, &src, nullptr);
            glCompileShader(s);
            GLint ok = 0;
            glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
            if (!ok) {
                glDeleteShader(s);
                return 0;
            }
            return s;
        };
        GLuint vs = compile(GL_VERTEX_SHADER, vs_src);
        GLuint fs = compile(GL_FRAGMENT_SHADER, fs_src);
        if (!vs || !fs) {
            if (vs) glDeleteShader(vs);
            if (fs) glDeleteShader(fs);
            return 0;
        }
        GLuint prog = glCreateProgram();
        glAttachShader(prog, vs);
        glAttachShader(prog, fs);
        glLinkProgram(prog);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint ok = 0;
        glGetProgramiv(prog, GL_LINK_STATUS, &ok);
        if (!ok) {
            glDeleteProgram(prog);
            return 0;
        }
        return prog;
    }

    void UploadTexture(GLuint& tex_id, const QImage& img) {
        QImage rgba = img.convertToFormat(QImage::Format_RGBA8888);
        if (!tex_id) glGenTextures(1, &tex_id);
        glBindTexture(GL_TEXTURE_2D, tex_id);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, rgba.width(), rgba.height(), 0,
                     GL_RGBA, GL_UNSIGNED_BYTE, rgba.constBits());
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glBindTexture(GL_TEXTURE_2D, 0);
    }

    void InitResources() {
        sky_prog_ = CompileProgram(kSkyVs, kSkyFs);
        block_prog_ = CompileProgram(kBlockVs, kBlockFs);
        skin_prog_ = CompileProgram(kSkinVs, kSkinFs);

        static constexpr float kQuad[12] = {
            -1.f, -1.f,  1.f, -1.f,  1.f,  1.f,
            -1.f, -1.f,  1.f,  1.f, -1.f,  1.f
        };
        glGenVertexArrays(1, &sky_vao_);
        glGenBuffers(1, &sky_vbo_);
        glBindVertexArray(sky_vao_);
        glBindBuffer(GL_ARRAY_BUFFER, sky_vbo_);
        glBufferData(GL_ARRAY_BUFFER, sizeof(kQuad), kQuad, GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);

        std::vector<ColorVertex> world;
        const std::array<float, 3> grass_top = {0.42f, 0.74f, 0.28f};
        const std::array<float, 3> grass_side = {0.50f, 0.36f, 0.24f};
        const std::array<float, 3> dirt_c = {0.44f, 0.31f, 0.21f};
        const std::array<float, 3> grass_cap = {0.38f, 0.68f, 0.25f};
        const std::array<float, 3> wood_c = {0.42f, 0.30f, 0.19f};
        const std::array<float, 3> leaf_top = {0.31f, 0.60f, 0.22f};
        const std::array<float, 3> leaf_side = {0.25f, 0.50f, 0.19f};

        auto add_grass_block = [&](int gx, int gy, int gz) {
            float x = static_cast<float>(gx);
            float y = static_cast<float>(gy);
            float z = static_cast<float>(gz);
            PushColoredBox(world, x, y - 0.58f, z, 1.0f, 0.84f, 1.0f, dirt_c, grass_side, dirt_c);
            PushColoredBox(world, x, y - 0.08f, z, 1.002f, 0.17f, 1.002f, grass_top, grass_cap, dirt_c);
        };

        for (int gz = -5; gz <= 2; ++gz) {
            for (int gx = -8; gx <= 8; ++gx) {
                int gy = 0;
                if (gx <= -4 && gz <= -1) gy = 1;
                if (gx >= 4 && gz <= -1) gy = 1;
                if (gz <= -4 && (gx <= -3 || gx >= 3)) gy = 2;
                add_grass_block(gx, gy, gz);
                if (gy >= 1) add_grass_block(gx, gy - 1, gz);
            }
        }
        add_grass_block(0, 1, 0);
        add_grass_block(-1, 1, 0);
        add_grass_block(1, 1, 0);
        add_grass_block(0, 1, -1);

        for (int ty = 1; ty <= 2; ++ty) {
            PushColoredBox(world, -4.4f, static_cast<float>(ty) + 0.5f, -2.5f, 0.72f, 0.95f, 0.72f, wood_c, wood_c, wood_c);
        }
        PushColoredBox(world, -4.4f, 3.05f, -2.5f, 2.2f, 0.88f, 2.2f, leaf_top, leaf_side, leaf_side);
        PushColoredBox(world, -4.4f, 3.85f, -2.5f, 1.35f, 0.75f, 1.35f, leaf_top, leaf_side, leaf_side);

        for (int ty = 1; ty <= 2; ++ty) {
            PushColoredBox(world, 4.6f, static_cast<float>(ty) + 0.5f, -2.6f, 0.68f, 0.90f, 0.68f, wood_c, wood_c, wood_c);
        }
        PushColoredBox(world, 4.6f, 2.95f, -2.6f, 2.0f, 0.82f, 2.0f, leaf_top, leaf_side, leaf_side);
        PushColoredBox(world, 4.6f, 3.70f, -2.6f, 1.15f, 0.70f, 1.15f, leaf_top, leaf_side, leaf_side);

        world_vertex_count_ = static_cast<int>(world.size());
        glGenVertexArrays(1, &world_vao_);
        glGenBuffers(1, &world_vbo_);
        glBindVertexArray(world_vao_);
        glBindBuffer(GL_ARRAY_BUFFER, world_vbo_);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(world.size() * sizeof(ColorVertex)), world.data(), GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, sizeof(ColorVertex), reinterpret_cast<void*>(0));
        glEnableVertexAttribArray(1);
        glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, sizeof(ColorVertex), reinterpret_cast<void*>(3 * sizeof(float)));
        glEnableVertexAttribArray(2);
        glVertexAttribPointer(2, 3, GL_FLOAT, GL_FALSE, sizeof(ColorVertex), reinterpret_cast<void*>(6 * sizeof(float)));

        constexpr float p = 0.0625f;
        constexpr float h_inf = 0.50f * p; // Vanilla Minecraft Hat inflation (0.5 px)
        constexpr float b_inf = 0.25f * p; // Vanilla Body/Limb overlay inflation (0.25 px)

        std::array<std::vector<SkinVertex>, kNumParts> parts;
        // Base layer
        parts[0] = BuildMinecraftPartBox(-4 * p, 0, -4 * p, 4 * p, 8 * p, 4 * p, 0, 0, 8, 8, 8);
        parts[1] = BuildMinecraftPartBox(-4 * p, 0, -2 * p, 4 * p, 12 * p, 2 * p, 16, 16, 8, 12, 4);
        parts[2] = BuildMinecraftPartBox(-4 * p, -10 * p, -2 * p, 0, 2 * p, 2 * p, 40, 16, 4, 12, 4);
        parts[3] = BuildMinecraftPartBox(0, -10 * p, -2 * p, 4 * p, 2 * p, 2 * p, 32, 48, 4, 12, 4);
        parts[4] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 0, 16, 4, 12, 4);
        parts[5] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 16, 48, 4, 12, 4);
        parts[6] = BuildMinecraftPartBox(-5 * p, -16 * p, 0, 5 * p, 0, 1 * p, 0, 0, 1, 1, 0, 1.0f, 1.0f);
        parts[7] = BuildMinecraftPartBox(-3 * p, -10 * p, -2 * p, 0, 2 * p, 2 * p, 40, 16, 3, 12, 4);
        parts[8] = BuildMinecraftPartBox(0, -10 * p, -2 * p, 3 * p, 2 * p, 2 * p, 32, 48, 3, 12, 4);
        parts[9] = BuildMinecraftPartBox(-5 * p, -16 * p, 0, 5 * p, 0, 1 * p, 0, 0, 10, 16, 1, 64.0f, 32.0f);

        // Outer 2nd Layer (Hat/Crown, Jacket, Sleeves, Pants)
        parts[10] = BuildMinecraftPartBox(-4 * p - h_inf, -h_inf, -4 * p - h_inf, 4 * p + h_inf, 8 * p + h_inf, 4 * p + h_inf, 32, 0, 8, 8, 8);
        parts[11] = BuildMinecraftPartBox(-4 * p - b_inf, -b_inf, -2 * p - b_inf, 4 * p + b_inf, 12 * p + b_inf, 2 * p + b_inf, 16, 32, 8, 12, 4);
        parts[12] = BuildMinecraftPartBox(-4 * p - b_inf, -10 * p - b_inf, -2 * p - b_inf, b_inf, 2 * p + b_inf, 2 * p + b_inf, 40, 32, 4, 12, 4);
        parts[13] = BuildMinecraftPartBox(-b_inf, -10 * p - b_inf, -2 * p - b_inf, 4 * p + b_inf, 2 * p + b_inf, 2 * p + b_inf, 48, 48, 4, 12, 4);
        parts[14] = BuildMinecraftPartBox(-2 * p - b_inf, -12 * p - b_inf, -2 * p - b_inf, 2 * p + b_inf, b_inf, 2 * p + b_inf, 0, 32, 4, 12, 4);
        parts[15] = BuildMinecraftPartBox(-2 * p - b_inf, -12 * p - b_inf, -2 * p - b_inf, 2 * p + b_inf, b_inf, 2 * p + b_inf, 0, 48, 4, 12, 4);
        parts[16] = BuildMinecraftPartBox(-3 * p - b_inf, -10 * p - b_inf, -2 * p - b_inf, b_inf, 2 * p + b_inf, 2 * p + b_inf, 40, 32, 3, 12, 4);
        parts[17] = BuildMinecraftPartBox(-b_inf, -10 * p - b_inf, -2 * p - b_inf, 3 * p + b_inf, 2 * p + b_inf, 2 * p + b_inf, 48, 48, 3, 12, 4);

        glGenVertexArrays(kNumParts, part_vao_);
        glGenBuffers(kNumParts, part_vbo_);
        for (int i = 0; i < kNumParts; ++i) {
            glBindVertexArray(part_vao_[i]);
            glBindBuffer(GL_ARRAY_BUFFER, part_vbo_[i]);
            glBufferData(GL_ARRAY_BUFFER,
                         static_cast<GLsizeiptr>(parts[i].size() * sizeof(SkinVertex)),
                         parts[i].data(),
                         GL_STATIC_DRAW);
            glEnableVertexAttribArray(0);
            glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, sizeof(SkinVertex), reinterpret_cast<void*>(0));
            glEnableVertexAttribArray(1);
            glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, sizeof(SkinVertex), reinterpret_cast<void*>(3 * sizeof(float)));
            glEnableVertexAttribArray(2);
            glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, sizeof(SkinVertex), reinterpret_cast<void*>(6 * sizeof(float)));
        }

        UploadTexture(skin_tex_, BuildDefaultSkinImage());
        glBindVertexArray(0);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
    }

    bool gl_ready_ = false;
    QQuickWindow* window_ = nullptr;
    float time_sec_ = 0.0f;
    bool slim_arms_ = false;
    bool show_cape_ = true;
    bool studio_mode_ = false;
    float yaw_rad_ = 0.0f;
    QImage pending_skin_;
    QImage pending_cape_;
    bool has_pending_skin_ = false;
    bool has_pending_cape_ = false;
    bool has_real_cape_tex_ = false;

    GLuint skin_tex_ = 0;
    GLuint cape_tex_ = 0;
    GLuint sky_prog_ = 0;
    GLuint block_prog_ = 0;
    GLuint skin_prog_ = 0;
    GLuint sky_vao_ = 0;
    GLuint sky_vbo_ = 0;
    GLuint world_vao_ = 0;
    GLuint world_vbo_ = 0;
    int world_vertex_count_ = 0;
    GLuint part_vao_[kNumParts]{};
    GLuint part_vbo_[kNumParts]{};
};

} // namespace

QImage BuildPresetSkinImage(const QString& preset_id) {
    QString id = preset_id.trimmed().toLower();
    static const QStringList kOfficialIds = {
        QStringLiteral("steve"),  QStringLiteral("alex"), QStringLiteral("ari"),
        QStringLiteral("efe"),    QStringLiteral("kai"),  QStringLiteral("makena"),
        QStringLiteral("noor"),   QStringLiteral("sunny"), QStringLiteral("zuri")
    };
    if (!kOfficialIds.contains(id)) {
        id = QStringLiteral("steve");
    }
    QImage official(QStringLiteral(":/qt/qml/BlazeLauncher/assets/skins/%1.png").arg(id));
    if (!official.isNull()) {
        return official.convertToFormat(QImage::Format_RGBA8888);
    }
    QImage fallback(64, 64, QImage::Format_RGBA8888);
    fallback.fill(QColor(180, 140, 110, 255));
    return fallback;
}

QImage BuildDefaultSkinImage() {
    return BuildPresetSkinImage(QStringLiteral("steve"));
}

QImage LoadNormalizedSkinImage(const QString& png_path) {
    if (png_path.isEmpty()) return BuildDefaultSkinImage();
    if (png_path.startsWith(QStringLiteral("preset:"))) {
        return BuildPresetSkinImage(png_path.mid(7));
    }
    QImage loaded(png_path);
    if (loaded.isNull()) {
        return BuildDefaultSkinImage();
    }
    const int w = loaded.width();
    const int h = loaded.height();
    const bool valid_dims = (w == 64 && (h == 64 || h == 32)) || (w == 128 && (h == 128 || h == 64));
    if (!valid_dims) {
        return BuildDefaultSkinImage();
    }
    QImage rgba = loaded.convertToFormat(QImage::Format_RGBA8888);
    if (rgba.height() == 32 && rgba.width() == 64) {
        QImage up(64, 64, QImage::Format_RGBA8888);
        up.fill(Qt::transparent);
        for (int y = 0; y < 32; ++y) {
            std::memcpy(up.scanLine(y), rgba.constScanLine(y), 64 * 4);
        }
        for (int y = 0; y < 16; ++y) {
            std::memcpy(up.scanLine(48 + y) + 16 * 4, rgba.constScanLine(16 + y) + 0 * 4, 16 * 4);
            std::memcpy(up.scanLine(48 + y) + 32 * 4, rgba.constScanLine(16 + y) + 40 * 4, 16 * 4);
        }
        return up;
    }
    return rgba;
}

QImage ExtractHeadAvatar(const QImage& skin) {
    QImage head(64, 64, QImage::Format_RGBA8888);
    const int scale = std::max(1, skin.width() / 64);
    for (int py = 0; py < 64; ++py) {
        int sy = std::min((8 + (py / 8)) * scale, skin.height() - 1);
        for (int px = 0; px < 64; ++px) {
            int sx = std::min((8 + (px / 8)) * scale, skin.width() - 1);
            int hx = std::min((40 + (px / 8)) * scale, skin.width() - 1);
            QColor base = skin.pixelColor(sx, sy);
            QColor hat = skin.pixelColor(hx, sy);
            float ha = hat.alphaF();
            int r = static_cast<int>(base.red() * (1.0f - ha) + hat.red() * ha);
            int g = static_cast<int>(base.green() * (1.0f - ha) + hat.green() * ha);
            int b = static_cast<int>(base.blue() * (1.0f - ha) + hat.blue() * ha);
            head.setPixelColor(px, py, QColor(r, g, b, 255));
        }
    }
    return head;
}

// =============================================================================
// Fast Analytical Ray-Box 3D Upper-Body Portrait Renderer (for Modrinth-style cards!)
// =============================================================================
QImage RenderSkinPortrait3D(const QImage& raw_skin, bool slim_arms) {
    QImage skin = raw_skin.width() >= 64 ? raw_skin : BuildDefaultSkinImage();
    const int scale = std::max(1, skin.width() / 64);

    constexpr int out_w = 180;
    constexpr int out_h = 220;
    QImage out(out_w, out_h, QImage::Format_RGBA8888);
    out.fill(Qt::transparent);

    struct BoxPart {
        float x0, y0, z0, x1, y1, z1;
        int u, v, pw, ph, pd;
        bool overlay;
    };

    const float aw = slim_arms ? 3.0f : 4.0f;
    const std::array<BoxPart, 8> boxes = {{
        // Inner opaque parts (in Minecraft pixel units: head is y=24..32, torso y=12..24)
        {-4.0f, 24.0f, -4.0f,  4.0f, 32.0f, 4.0f,   0,  0, 8,  8, 8, false}, // Head
        {-4.0f, 12.0f, -2.0f,  4.0f, 24.0f, 2.0f,  16, 16, 8, 12, 4, false}, // Body
        {-4.0f - aw, 12.0f, -2.0f, -4.0f, 24.0f, 2.0f, 40, 16, static_cast<int>(aw), 12, 4, false}, // Right Arm
        { 4.0f, 12.0f, -2.0f,  4.0f + aw, 24.0f, 2.0f, 32, 48, static_cast<int>(aw), 12, 4, false}, // Left Arm
        // Outer 2nd layer parts (Hat/Crown, Jacket, Sleeves)
        {-4.5f, 23.5f, -4.5f,  4.5f, 32.5f, 4.5f,  32,  0, 8,  8, 8, true},  // Hat / Crown
        {-4.25f, 11.75f, -2.25f, 4.25f, 24.25f, 2.25f, 16, 32, 8, 12, 4, true}, // Jacket
        {-4.25f - aw, 11.75f, -2.25f, -3.75f, 24.25f, 2.25f, 40, 32, static_cast<int>(aw), 12, 4, true},
        { 3.75f, 11.75f, -2.25f, 4.25f + aw, 24.25f, 2.25f, 48, 48, static_cast<int>(aw), 12, 4, true},
    }};

    // Camera looking at upper body center (0, 23.2, 0), rotated slightly (-18 deg yaw, +9 deg pitch)
    const float yaw = -18.0f * kPi / 180.0f;
    const float pitch = 9.0f * kPi / 180.0f;
    const float cy = std::cos(yaw), sy = std::sin(yaw);
    const float cp = std::cos(pitch), sp = std::sin(pitch);

    auto rot_cam_to_model = [&](float x, float y, float z, float& ox, float& oy, float& oz) {
        // Pitch around X, then Yaw around Y
        float y1 = y * cp - z * sp;
        float z1 = y * sp + z * cp;
        ox = x * cy + z1 * sy;
        oy = y1;
        oz = -x * sy + z1 * cy;
    };

    float cam_ox, cam_oy, cam_oz;
    rot_cam_to_model(0.0f, 0.0f, 38.0f, cam_ox, cam_oy, cam_oz);
    cam_oy += 23.1f;

    const float fov_scale = std::tan(20.5f * kPi / 180.0f);
    const float aspect = static_cast<float>(out_w) / static_cast<float>(out_h);

    struct Hit {
        float t;
        QColor color;
        float shade;
    };

    auto sample_box = [&](const BoxPart& b, float rox, float roy, float roz, float rdx, float rdy, float rdz, std::vector<Hit>& hits) {
        float inv_x = (std::abs(rdx) > 1e-6f) ? (1.0f / rdx) : 1e6f;
        float inv_y = (std::abs(rdy) > 1e-6f) ? (1.0f / rdy) : 1e6f;
        float inv_z = (std::abs(rdz) > 1e-6f) ? (1.0f / rdz) : 1e6f;

        float tx1 = (b.x0 - rox) * inv_x, tx2 = (b.x1 - rox) * inv_x;
        float ty1 = (b.y0 - roy) * inv_y, ty2 = (b.y1 - roy) * inv_y;
        float tz1 = (b.z0 - roz) * inv_z, tz2 = (b.z1 - roz) * inv_z;

        float tmin = std::max({std::min(tx1, tx2), std::min(ty1, ty2), std::min(tz1, tz2)});
        float tmax = std::min({std::max(tx1, tx2), std::max(ty1, ty2), std::max(tz1, tz2)});
        if (tmax < 0.0f || tmin > tmax) return;

        // Test both entry (tmin) and exit (tmax, for back of crown/hair visible through transparent front!)
        float candidates[2] = {tmin, tmax};
        int count = b.overlay ? 2 : 1;
        for (int ci = 0; ci < count; ++ci) {
            float t = candidates[ci];
            if (t <= 0.0f) continue;
            float hx = rox + rdx * t;
            float hy = roy + rdy * t;
            float hz = roz + rdz * t;

            float fx = (hx - b.x0) / (b.x1 - b.x0);
            float fy = (b.y1 - hy) / (b.y1 - b.y0); // 0 at top, 1 at bottom
            float fz = (hz - b.z0) / (b.z1 - b.z0);
            fx = std::clamp(fx, 0.0f, 0.9999f);
            fy = std::clamp(fy, 0.0f, 0.9999f);
            fz = std::clamp(fz, 0.0f, 0.9999f);

            float dx_min = std::min(std::abs(hx - b.x0), std::abs(hx - b.x1));
            float dy_min = std::min(std::abs(hy - b.y0), std::abs(hy - b.y1));
            float dz_min = std::min(std::abs(hz - b.z0), std::abs(hz - b.z1));

            int tx = 0, ty = 0;
            float shade = 1.0f;
            if (dz_min <= dx_min && dz_min <= dy_min) {
                if (std::abs(hz - b.z1) < std::abs(hz - b.z0)) {
                    // Front (+Z)
                    tx = b.u + b.pd + static_cast<int>(fx * b.pw);
                    ty = b.v + b.pd + static_cast<int>(fy * b.ph);
                    shade = 1.00f;
                } else {
                    // Back (-Z)
                    tx = b.u + b.pd + b.pw + b.pd + static_cast<int>((1.0f - fx) * b.pw);
                    ty = b.v + b.pd + static_cast<int>(fy * b.ph);
                    shade = 0.72f;
                }
            } else if (dx_min <= dy_min) {
                if (std::abs(hx - b.x0) < std::abs(hx - b.x1)) {
                    // Left (-X)
                    tx = b.u + static_cast<int>(fz * b.pd);
                    ty = b.v + b.pd + static_cast<int>(fy * b.ph);
                    shade = 0.84f;
                } else {
                    // Right (+X)
                    tx = b.u + b.pd + b.pw + static_cast<int>((1.0f - fz) * b.pd);
                    ty = b.v + b.pd + static_cast<int>(fy * b.ph);
                    shade = 0.78f;
                }
            } else {
                if (std::abs(hy - b.y1) < std::abs(hy - b.y0)) {
                    // Top (+Y)
                    tx = b.u + b.pd + static_cast<int>(fx * b.pw);
                    ty = b.v + static_cast<int>(fz * b.pd);
                    shade = 1.06f;
                } else {
                    // Bottom (-Y)
                    tx = b.u + b.pd + b.pw + static_cast<int>(fx * b.pw);
                    ty = b.v + static_cast<int>((1.0f - fz) * b.pd);
                    shade = 0.65f;
                }
            }

            int sx = std::clamp(tx * scale, 0, skin.width() - 1);
            int sy_px = std::clamp(ty * scale, 0, skin.height() - 1);
            QColor c = skin.pixelColor(sx, sy_px);
            if (b.overlay && c.alpha() < 20) continue;
            if (!b.overlay) c.setAlpha(255);
            hits.push_back({t, c, shade});
        }
    };

    std::vector<Hit> hits;
    hits.reserve(12);

    for (int py = 0; py < out_h; ++py) {
        float ndc_y = 1.0f - 2.0f * (static_cast<float>(py) + 0.5f) / static_cast<float>(out_h);
        auto* scan = reinterpret_cast<uint8_t*>(out.scanLine(py));
        for (int px = 0; px < out_w; ++px) {
            float ndc_x = (2.0f * (static_cast<float>(px) + 0.5f) / static_cast<float>(out_w) - 1.0f) * aspect;
            float rdx, rdy, rdz;
            rot_cam_to_model(ndc_x * fov_scale, ndc_y * fov_scale, -1.0f, rdx, rdy, rdz);
            float rl = std::sqrt(rdx * rdx + rdy * rdy + rdz * rdz);
            rdx /= rl; rdy /= rl; rdz /= rl;

            hits.clear();
            for (const auto& b : boxes) {
                sample_box(b, cam_ox, cam_oy, cam_oz, rdx, rdy, rdz, hits);
            }
            if (hits.empty()) continue;

            std::sort(hits.begin(), hits.end(), [](const Hit& a, const Hit& b) { return a.t < b.t; });

            float acc_r = 0.0f, acc_g = 0.0f, acc_b = 0.0f, acc_a = 0.0f;
            for (const auto& h : hits) {
                float a = h.color.alphaF();
                float sr = std::clamp(h.color.redF() * h.shade, 0.0f, 1.0f);
                float sg = std::clamp(h.color.greenF() * h.shade, 0.0f, 1.0f);
                float sb = std::clamp(h.color.blueF() * h.shade, 0.0f, 1.0f);
                float rem = 1.0f - acc_a;
                acc_r += sr * a * rem;
                acc_g += sg * a * rem;
                acc_b += sb * a * rem;
                acc_a += a * rem;
                if (acc_a >= 0.995f) break;
            }

            if (acc_a > 0.01f) {
                scan[px * 4 + 0] = static_cast<uint8_t>(std::clamp(acc_r / acc_a, 0.0f, 1.0f) * 255.0f);
                scan[px * 4 + 1] = static_cast<uint8_t>(std::clamp(acc_g / acc_a, 0.0f, 1.0f) * 255.0f);
                scan[px * 4 + 2] = static_cast<uint8_t>(std::clamp(acc_b / acc_a, 0.0f, 1.0f) * 255.0f);
                scan[px * 4 + 3] = static_cast<uint8_t>(std::clamp(acc_a, 0.0f, 1.0f) * 255.0f);
            }
        }
    }

    return out;
}

QImage RenderCapePortrait3D(const QImage& raw_cape) {
    constexpr int out_w = 180;
    constexpr int out_h = 220;
    QImage out(out_w, out_h, QImage::Format_RGBA8888);
    out.fill(Qt::transparent);

    if (raw_cape.isNull() || raw_cape.width() < 22 || raw_cape.height() < 17) {
        return out;
    }

    QImage cape = raw_cape.convertToFormat(QImage::Format_RGBA8888);
    const float scale_x = static_cast<float>(cape.width()) / 64.0f;
    const float scale_y = static_cast<float>(cape.height()) / 32.0f;

    // 10x16x1 Minecraft cape voxel box centered at origin
    constexpr float x0 = -5.0f, x1 = 5.0f;
    constexpr float y0 = -8.0f, y1 = 8.0f;
    constexpr float z0 = -0.5f, z1 = 0.5f;

    const float yaw = -16.0f * kPi / 180.0f;
    const float pitch = 6.5f * kPi / 180.0f;
    const float cy = std::cos(yaw), sy = std::sin(yaw);
    const float cp = std::cos(pitch), sp = std::sin(pitch);

    auto rot_cam_to_model = [&](float x, float y, float z, float& ox, float& oy, float& oz) {
        float y1r = y * cp - z * sp;
        float z1r = y * sp + z * cp;
        ox = x * cy + z1r * sy;
        oy = y1r;
        oz = -x * sy + z1r * cy;
    };

    float cam_ox, cam_oy, cam_oz;
    rot_cam_to_model(0.0f, 0.0f, 30.5f, cam_ox, cam_oy, cam_oz);

    const float fov_scale = std::tan(20.5f * kPi / 180.0f);
    const float aspect = static_cast<float>(out_w) / static_cast<float>(out_h);

    for (int py = 0; py < out_h; ++py) {
        float ndc_y = 1.0f - 2.0f * (static_cast<float>(py) + 0.5f) / static_cast<float>(out_h);
        auto* scan = reinterpret_cast<uint8_t*>(out.scanLine(py));
        for (int px = 0; px < out_w; ++px) {
            float ndc_x = (2.0f * (static_cast<float>(px) + 0.5f) / static_cast<float>(out_w) - 1.0f) * aspect;
            float rdx, rdy, rdz;
            rot_cam_to_model(ndc_x * fov_scale, ndc_y * fov_scale, -1.0f, rdx, rdy, rdz);
            float rl = std::sqrt(rdx * rdx + rdy * rdy + rdz * rdz);
            rdx /= rl; rdy /= rl; rdz /= rl;

            float inv_x = (std::abs(rdx) > 1e-6f) ? (1.0f / rdx) : 1e6f;
            float inv_y = (std::abs(rdy) > 1e-6f) ? (1.0f / rdy) : 1e6f;
            float inv_z = (std::abs(rdz) > 1e-6f) ? (1.0f / rdz) : 1e6f;

            float tx1 = (x0 - cam_ox) * inv_x, tx2 = (x1 - cam_ox) * inv_x;
            float ty1 = (y0 - cam_oy) * inv_y, ty2 = (y1 - cam_oy) * inv_y;
            float tz1 = (z0 - cam_oz) * inv_z, tz2 = (z1 - cam_oz) * inv_z;

            float tmin = std::max({std::min(tx1, tx2), std::min(ty1, ty2), std::min(tz1, tz2)});
            float tmax = std::min({std::max(tx1, tx2), std::max(ty1, ty2), std::max(tz1, tz2)});
            if (tmax < 0.0f || tmin > tmax || tmin <= 0.0f) continue;

            float hx = cam_ox + rdx * tmin;
            float hy = cam_oy + rdy * tmin;
            float hz = cam_oz + rdz * tmin;

            float fx = std::clamp((hx - x0) / (x1 - x0), 0.0f, 0.9999f);
            float fy = std::clamp((y1 - hy) / (y1 - y0), 0.0f, 0.9999f);
            float fz = std::clamp((hz - z0) / (z1 - z0), 0.0f, 0.9999f);

            float dx_min = std::min(std::abs(hx - x0), std::abs(hx - x1));
            float dy_min = std::min(std::abs(hy - y0), std::abs(hy - y1));
            float dz_min = std::min(std::abs(hz - z0), std::abs(hz - z1));

            float tu = 1.0f, tv = 1.0f;
            float shade = 1.0f;
            if (dz_min <= dx_min && dz_min <= dy_min) {
                if (std::abs(hz - z1) < std::abs(hz - z0)) {
                    // Outer front face (u=1..11, v=1..17)
                    tu = 1.0f + fx * 10.0f;
                    tv = 1.0f + fy * 16.0f;
                    shade = 1.00f;
                } else {
                    // Inner back face (u=12..22, v=1..17)
                    tu = 12.0f + (1.0f - fx) * 10.0f;
                    tv = 1.0f + fy * 16.0f;
                    shade = 0.72f;
                }
            } else if (dx_min <= dy_min) {
                if (std::abs(hx - x0) < std::abs(hx - x1)) {
                    // Left edge (u=0..1, v=1..17)
                    tu = fz * 1.0f;
                    tv = 1.0f + fy * 16.0f;
                    shade = 0.80f;
                } else {
                    // Right edge (u=11..12, v=1..17)
                    tu = 11.0f + (1.0f - fz) * 1.0f;
                    tv = 1.0f + fy * 16.0f;
                    shade = 0.76f;
                }
            } else {
                if (std::abs(hy - y1) < std::abs(hy - y0)) {
                    // Top edge (u=1..11, v=0..1)
                    tu = 1.0f + fx * 10.0f;
                    tv = fz * 1.0f;
                    shade = 1.06f;
                } else {
                    // Bottom edge (u=11..21, v=0..1)
                    tu = 11.0f + fx * 10.0f;
                    tv = (1.0f - fz) * 1.0f;
                    shade = 0.65f;
                }
            }

            int sx = std::clamp(static_cast<int>(tu * scale_x), 0, cape.width() - 1);
            int sy_px = std::clamp(static_cast<int>(tv * scale_y), 0, cape.height() - 1);
            QColor c = cape.pixelColor(sx, sy_px);
            if (c.alpha() < 20) continue;

            scan[px * 4 + 0] = static_cast<uint8_t>(std::clamp(c.redF() * shade, 0.0f, 1.0f) * 255.0f);
            scan[px * 4 + 1] = static_cast<uint8_t>(std::clamp(c.greenF() * shade, 0.0f, 1.0f) * 255.0f);
            scan[px * 4 + 2] = static_cast<uint8_t>(std::clamp(c.blueF() * shade, 0.0f, 1.0f) * 255.0f);
            scan[px * 4 + 3] = 255;
        }
    }

    return out;
}

// -----------------------------------------------------------------------------
// PlayerHeadProvider
// -----------------------------------------------------------------------------

PlayerHeadProvider::PlayerHeadProvider()
    : QQuickImageProvider(QQuickImageProvider::Image) {
    head_image_ = ExtractHeadAvatar(BuildDefaultSkinImage());
}

void PlayerHeadProvider::SetSkinPath(const QString& png_path) {
    QImage next = ExtractHeadAvatar(LoadNormalizedSkinImage(png_path));
    QMutexLocker lk(&mutex_);
    head_image_ = std::move(next);
}

void PlayerHeadProvider::ClearPortraitCache() {
    QMutexLocker lk(&mutex_);
    portrait_cache_.clear();
}

QImage PlayerHeadProvider::requestImage(const QString& id, QSize* size, const QSize&) {
    if (id.startsWith(QStringLiteral("cape/"))) {
        QString spec = id.mid(5);
        QString cache_key = QStringLiteral("cape:") + spec;
        {
            QMutexLocker lk(&mutex_);
            auto it = portrait_cache_.find(cache_key);
            if (it != portrait_cache_.end()) {
                if (size) *size = it->size();
                return *it;
            }
        }

        QByteArray decoded = QByteArray::fromBase64(spec.toUtf8(), QByteArray::Base64UrlEncoding);
        QString file_path = QString::fromUtf8(decoded);
        QImage cape_img(file_path);
        QImage rendered = RenderCapePortrait3D(cape_img);
        if (!cape_img.isNull()) {
            QMutexLocker lk(&mutex_);
            if (portrait_cache_.size() > 24) portrait_cache_.clear();
            portrait_cache_.insert(cache_key, rendered);
        }
        if (size) *size = rendered.size();
        return rendered;
    }

    if (id.startsWith(QStringLiteral("portrait/"))) {
        QString spec = id.mid(9);
        {
            QMutexLocker lk(&mutex_);
            auto it = portrait_cache_.find(spec);
            if (it != portrait_cache_.end()) {
                if (size) *size = it->size();
                return *it;
            }
        }

        QImage skin_img;
        bool slim = false;
        if (spec.startsWith(QStringLiteral("preset:"))) {
            QString pid = spec.mid(7);
            slim = (pid == "alex" || pid == "efe" || pid == "makena" || pid == "noor");
            skin_img = BuildPresetSkinImage(pid);
        } else if (spec.startsWith(QStringLiteral("file:"))) {
            // Format: file:<0|1>:<hex_or_b64_path>
            QString rest = spec.mid(5);
            int colon = rest.indexOf(':');
            if (colon > 0) {
                slim = (rest.left(colon) == QStringLiteral("1"));
                QByteArray decoded = QByteArray::fromBase64(rest.mid(colon + 1).toUtf8(), QByteArray::Base64UrlEncoding);
                QString file_path = QString::fromUtf8(decoded);
                skin_img = LoadNormalizedSkinImage(file_path);
            } else {
                skin_img = BuildDefaultSkinImage();
            }
        } else {
            skin_img = BuildDefaultSkinImage();
        }

        QImage rendered = RenderSkinPortrait3D(skin_img, slim);
        {
            QMutexLocker lk(&mutex_);
            if (portrait_cache_.size() > 24) portrait_cache_.clear();
            portrait_cache_.insert(spec, rendered);
        }
        if (size) *size = rendered.size();
        return rendered;
    }

    QMutexLocker lk(&mutex_);
    if (size) *size = head_image_.size();
    return head_image_;
}

// -----------------------------------------------------------------------------
// HeroViewportItem
// -----------------------------------------------------------------------------

HeroViewportItem::HeroViewportItem(QQuickItem* parent)
    : QQuickFramebufferObject(parent) {
    setMirrorVertically(true);
    current_skin_ = BuildDefaultSkinImage();
    clock_.start();

    frame_timer_.setInterval(16);
    connect(&frame_timer_, &QTimer::timeout, this, &QQuickItem::update);
    connect(this, &QQuickItem::visibleChanged, this, &HeroViewportItem::UpdateAnimationTimer);
}

void HeroViewportItem::itemChange(ItemChange change, const ItemChangeData& value) {
    QQuickFramebufferObject::itemChange(change, value);
    if (change == ItemSceneChange) {
        if (win_vis_conn_) disconnect(win_vis_conn_);
        if (win_state_conn_) disconnect(win_state_conn_);
        if (QQuickWindow* win = value.window) {
            win_vis_conn_ = connect(win, &QWindow::visibleChanged, this, &HeroViewportItem::UpdateAnimationTimer);
            win_state_conn_ = connect(win, &QWindow::visibilityChanged, this, &HeroViewportItem::UpdateAnimationTimer);
        }
        UpdateAnimationTimer();
    } else if (change == ItemVisibleHasChanged) {
        UpdateAnimationTimer();
    }
}

void HeroViewportItem::UpdateAnimationTimer() {
    QQuickWindow* win = window();
    const bool should_run = isVisible() && win && win->isVisible() &&
                            win->visibility() != QWindow::Minimized;
    if (should_run) {
        if (!frame_timer_.isActive()) {
            frame_timer_.start();
            update();
        }
    } else {
        if (frame_timer_.isActive()) {
            frame_timer_.stop();
        }
    }
}

QQuickFramebufferObject::Renderer* HeroViewportItem::createRenderer() const {
    return new HeroRenderer();
}

void HeroViewportItem::setSkinPath(const QString& path) {
    if (skin_path_ == path) return;
    skin_path_ = path;
    QImage loaded = LoadNormalizedSkinImage(path);
    {
        QMutexLocker lk(&skin_mutex_);
        current_skin_ = std::move(loaded);
        skin_dirty_ = true;
    }
    emit skinPathChanged();
    update();
}

void HeroViewportItem::setCapePath(const QString& path) {
    if (cape_path_ == path) return;
    cape_path_ = path;
    QImage loaded;
    bool valid = false;
    if (!path.isEmpty()) {
        loaded = QImage(path);
        valid = !loaded.isNull();
    }
    {
        QMutexLocker lk(&skin_mutex_);
        current_cape_ = std::move(loaded);
        has_cape_tex_ = valid;
        cape_dirty_ = valid;
    }
    emit capePathChanged();
    update();
}

void HeroViewportItem::setSlimArms(bool slim) {
    if (slim_arms_ == slim) return;
    slim_arms_ = slim;
    emit slimArmsChanged();
    update();
}

void HeroViewportItem::setShowCape(bool show) {
    if (show_cape_ == show) return;
    show_cape_ = show;
    emit showCapeChanged();
    update();
}

void HeroViewportItem::setStudioMode(bool studio) {
    if (studio_mode_ == studio) return;
    studio_mode_ = studio;
    emit studioModeChanged();
    update();
}

void HeroViewportItem::setYawOffset(float yaw_deg) {
    if (std::abs(yaw_offset_ - yaw_deg) < 0.01f) return;
    yaw_offset_ = yaw_deg;
    emit yawOffsetChanged();
    update();
}

QImage HeroViewportItem::TakePendingSkin(bool& out_dirty) {
    QMutexLocker lk(&skin_mutex_);
    out_dirty = skin_dirty_;
    skin_dirty_ = false;
    return current_skin_;
}

QImage HeroViewportItem::TakePendingCape(bool& out_dirty, bool& out_has_cape_tex) {
    QMutexLocker lk(&skin_mutex_);
    out_dirty = cape_dirty_;
    cape_dirty_ = false;
    out_has_cape_tex = has_cape_tex_;
    return current_cape_;
}

float HeroViewportItem::ElapsedSeconds() const {
    return static_cast<float>(clock_.elapsed()) * 0.001f;
}

} // namespace blaze::ui
