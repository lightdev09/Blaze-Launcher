#include "ui/hero_scene_3d.h"

#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QOpenGLFunctions_3_3_Core>
#include <QQuickOpenGLUtils>
#include <QQuickWindow>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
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
    // OpenGL standard: y = +1 is top of screen (vUv.y = 0), y = -1 is bottom (vUv.y = 1)
    vUv = vec2(aPos.x * 0.5 + 0.5, 0.5 - aPos.y * 0.5);
    gl_Position = vec4(aPos, 0.999, 1.0);
}
)";

const char* kSkyFs = R"(#version 330 core
in vec2 vUv;
uniform float uTime;
uniform float uAspect;
out vec4 FragColor;
void main() {
    float t = clamp(vUv.y, 0.0, 1.0);
    // Creamy Minecraft golden-hour sunset sky
    vec3 cTop  = vec3(0.15, 0.21, 0.37);
    vec3 cMid  = vec3(0.51, 0.37, 0.55);
    vec3 cWarm = vec3(0.97, 0.58, 0.38);
    vec3 cLow  = vec3(1.00, 0.83, 0.57);

    vec3 col = mix(cTop, cMid, smoothstep(0.0, 0.40, t));
    col = mix(col, cWarm, smoothstep(0.32, 0.70, t));
    col = mix(col, cLow, smoothstep(0.66, 1.0, t));

    // Square blocky Minecraft sun + soft warm sunset halo
    vec2 sunPos = vec2(0.22, 0.42);
    vec2 d = (vUv - sunPos) * vec2(max(uAspect, 1.0), 1.0);
    float dist = length(d);
    col += vec3(1.0, 0.84, 0.52) * exp(-dist * 3.8) * 0.68;
    if (abs(d.x) < 0.11 && abs(d.y) < 0.11) {
        col = mix(col, vec3(1.0, 0.97, 0.88), 0.94);
    }

    // Soft drifting voxel clouds
    float cloudBand = smoothstep(0.09, 0.14, t) * (1.0 - smoothstep(0.29, 0.35, t));
    float cx = fract(vUv.x * 2.1 + uTime * 0.007);
    float cloudMask = step(0.10, cx) * step(cx, 0.34) + step(0.58, cx) * step(cx, 0.80);
    col = mix(col, vec3(1.0, 0.94, 0.85), clamp(cloudMask, 0.0, 1.0) * cloudBand * 0.28);

    // Gentle bottom vignette behind the floating glass footer
    col *= mix(1.0, 0.58, smoothstep(0.75, 1.0, t));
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
    vec3 ambient = mix(vec3(0.35, 0.31, 0.43), vec3(0.63, 0.57, 0.52), vNormal.y * 0.5 + 0.5);
    vec3 lit = vColor * (ambient + vec3(0.96, 0.83, 0.65) * ndl * 0.68);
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
    vec3 baseColor;
    if (uUseCapeColor == 1) {
        vec2 capeUv = fract(vUv);
        vec3 topC = vec3(0.45, 0.30, 0.95);
        vec3 botC = vec3(0.22, 0.14, 0.56);
        baseColor = mix(topC, botC, capeUv.y);
        float border = step(capeUv.x, 0.11) + step(0.89, capeUv.x) + step(capeUv.y, 0.07) + step(0.93, capeUv.y);
        if (border > 0.5) baseColor = vec3(0.12, 0.09, 0.24);
        vec2 p = abs(capeUv - vec2(0.5, 0.48)) * vec2(1.0, 1.5);
        if (p.x + p.y < 0.24) baseColor = vec3(1.0, 0.84, 0.42);
    } else {
        vec4 tex = texture(uSkin, vUv);
        if (tex.a < 0.1) discard;
        baseColor = tex.rgb;
    }
    vec3 sunDir = normalize(vec3(-0.55, 0.70, 0.58));
    float ndl = max(dot(normalize(vNormal), sunDir), 0.0);
    vec3 lit = baseColor * (0.60 + 0.48 * ndl);
    FragColor = vec4(lit, 1.0);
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

    face(x0, y1, z1, u + d, v + d,
         x1, y1, z1, u + d + w, v + d,
         x1, y0, z1, u + d + w, v + d + h,
         x0, y0, z1, u + d, v + d + h, 0, 0, 1);

    face(x1, y1, z0, u + d + w + d, v + d,
         x0, y1, z0, u + d + w + d + w, v + d,
         x0, y0, z0, u + d + w + d + w, v + d + h,
         x1, y0, z0, u + d + w + d, v + d + h, 0, 0, -1);

    face(x0, y1, z0, u, v + d,
         x0, y1, z1, u + d, v + d,
         x0, y0, z1, u + d, v + d + h,
         x0, y0, z0, u, v + d + h, -1, 0, 0);

    face(x1, y1, z1, u + d + w, v + d,
         x1, y1, z0, u + d + w + d, v + d,
         x1, y0, z0, u + d + w + d, v + d + h,
         x1, y0, z1, u + d + w, v + d + h, 1, 0, 0);

    face(x0, y1, z0, u + d, v,
         x1, y1, z0, u + d + w, v,
         x1, y1, z1, u + d + w, v + d,
         x0, y1, z1, u + d, v + d, 0, 1, 0);

    face(x0, y0, z1, u + d + w, v,
         x1, y0, z1, u + d + w + w, v,
         x1, y0, z0, u + d + w + w, v + d,
         x0, y0, z0, u + d + w, v + d, 0, -1, 0);

    return out;
}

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
        for (int i = 0; i < 10; ++i) {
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
            has_pending_skin_ = false;
        }
        if (has_pending_cape_) {
            UploadTexture(cape_tex_, pending_cape_);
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

        glClearColor(0.10f, 0.12f, 0.18f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        // 1. Creamy sunset sky backdrop
        glDisable(GL_DEPTH_TEST);
        glUseProgram(sky_prog_);
        glUniform1f(glGetUniformLocation(sky_prog_, "uTime"), time_sec_);
        glUniform1f(glGetUniformLocation(sky_prog_, "uAspect"), aspect);
        glBindVertexArray(sky_vao_);
        glDrawArrays(GL_TRIANGLES, 0, 6);

        // 2. Camera (true 1:1 square voxel proportions at any window width!)
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);

        Mat4 proj = Mat4::Perspective(35.0f * kPi / 180.0f, aspect, 0.1f, 60.0f);
        float cam_x = std::sin(time_sec_ * 0.35f) * 0.24f;
        float cam_y = 2.25f + std::sin(time_sec_ * 0.6f) * 0.03f;
        Mat4 view = Mat4::LookAt(cam_x, cam_y, 6.2f, 0.0f, 1.48f, 0.0f);
        Mat4 vp = Mat4::Multiply(proj, view);

        // 3. Sunlit voxel meadow & trees
        glUseProgram(block_prog_);
        glUniformMatrix4fv(glGetUniformLocation(block_prog_, "uMVP"), 1, GL_FALSE, vp.m);
        glBindVertexArray(world_vao_);
        glDrawArrays(GL_TRIANGLES, 0, world_vertex_count_);

        // 4. Animated 3D Minecraft character + billowing Blaze Cape
        glUseProgram(skin_prog_);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, skin_tex_);
        glUniform1i(glGetUniformLocation(skin_prog_, "uSkin"), 0);

        GLint loc_mvp = glGetUniformLocation(skin_prog_, "uMVP");
        GLint loc_model = glGetUniformLocation(skin_prog_, "uModel");
        GLint loc_cape = glGetUniformLocation(skin_prog_, "uUseCapeColor");

        constexpr float p = 0.0625f;
        float body_yaw = yaw_rad_ + std::sin(time_sec_ * 0.7f) * 0.16f;
        float bob = std::sin(time_sec_ * 2.2f) * 0.015f;
        Mat4 root = Mat4::Multiply(Mat4::Translate(0.0f, 1.0f + bob, 0.0f), Mat4::RotateY(body_yaw));

        auto draw_part = [&](int idx, const Mat4& local, bool use_procedural_cape = false) {
            Mat4 model = Mat4::Multiply(root, local);
            Mat4 mvp = Mat4::Multiply(vp, model);
            glUniformMatrix4fv(loc_mvp, 1, GL_FALSE, mvp.m);
            glUniformMatrix4fv(loc_model, 1, GL_FALSE, model.m);
            glUniform1i(loc_cape, use_procedural_cape ? 1 : 0);
            glBindVertexArray(part_vao_[idx]);
            glDrawArrays(GL_TRIANGLES, 0, 36);
        };

        float leg_sway = std::sin(time_sec_ * 1.4f) * 0.04f;
        draw_part(4, Mat4::Multiply(Mat4::Translate(-2 * p, 12 * p, 0), Mat4::RotateX(leg_sway)));
        draw_part(5, Mat4::Multiply(Mat4::Translate(2 * p, 12 * p, 0), Mat4::RotateX(-leg_sway)));
        draw_part(1, Mat4::Translate(0, 12 * p, 0));

        float head_yaw = std::sin(time_sec_ * 1.05f) * 0.18f;
        float head_pitch = std::sin(time_sec_ * 0.8f) * 0.05f;
        draw_part(0, Mat4::Multiply(Mat4::Translate(0, 24 * p, 0),
                                    Mat4::Multiply(Mat4::RotateY(head_yaw), Mat4::RotateX(head_pitch))));

        float r_arm = std::sin(time_sec_ * 1.8f) * 0.08f;
        int r_arm_idx = slim_arms_ ? 7 : 2;
        int l_arm_idx = slim_arms_ ? 8 : 3;
        draw_part(r_arm_idx, Mat4::Multiply(Mat4::Translate(-4 * p, 22 * p, 0),
                                            Mat4::Multiply(Mat4::RotateZ(-0.08f), Mat4::RotateX(r_arm))));

        float wave_z = 2.45f + std::sin(time_sec_ * 4.2f) * 0.28f;
        draw_part(l_arm_idx, Mat4::Multiply(Mat4::Translate(4 * p, 22 * p, 0),
                                            Mat4::Multiply(Mat4::RotateZ(wave_z), Mat4::RotateX(0.18f))));

        if (show_cape_) {
            float cape_pitch = 0.22f + std::sin(time_sec_ * 2.8f) * 0.10f;
            Mat4 cape_xform = Mat4::Multiply(Mat4::Translate(0, 24 * p, -2.1f * p), Mat4::RotateX(cape_pitch));
            if (has_real_cape_tex_ && cape_tex_) {
                glBindTexture(GL_TEXTURE_2D, cape_tex_);
                draw_part(9, cape_xform, false);
                glBindTexture(GL_TEXTURE_2D, skin_tex_);
            } else {
                draw_part(6, cape_xform, true);
            }
        }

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

        // Raised grass pedestal so boots sit cleanly above the hero footer bar
        add_grass_block(0, 1, 0);
        add_grass_block(-1, 1, 0);
        add_grass_block(1, 1, 0);
        add_grass_block(0, 1, -1);

        // Voxel oak trees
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

        // Poppy & dandelion flowers
        PushColoredBox(world, -2.1f, 0.16f, 0.4f, 0.11f, 0.32f, 0.11f, {0.22f, 0.55f, 0.20f}, {0.22f, 0.55f, 0.20f}, {0.22f, 0.55f, 0.20f});
        PushColoredBox(world, -2.1f, 0.36f, 0.4f, 0.22f, 0.15f, 0.22f, {0.95f, 0.25f, 0.22f}, {0.85f, 0.18f, 0.18f}, {0.85f, 0.18f, 0.18f});
        PushColoredBox(world, 2.2f, 0.14f, 0.3f, 0.11f, 0.28f, 0.11f, {0.22f, 0.55f, 0.20f}, {0.22f, 0.55f, 0.20f}, {0.22f, 0.55f, 0.20f});
        PushColoredBox(world, 2.2f, 0.32f, 0.3f, 0.20f, 0.15f, 0.20f, {1.0f, 0.84f, 0.22f}, {0.92f, 0.72f, 0.16f}, {0.92f, 0.72f, 0.16f});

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
        std::array<std::vector<SkinVertex>, 10> parts;
        parts[0] = BuildMinecraftPartBox(-4 * p, 0, -4 * p, 4 * p, 8 * p, 4 * p, 0, 0, 8, 8, 8);
        parts[1] = BuildMinecraftPartBox(-4 * p, 0, -2 * p, 4 * p, 12 * p, 2 * p, 16, 16, 8, 12, 4);
        parts[2] = BuildMinecraftPartBox(-4 * p, -10 * p, -2 * p, 0, 2 * p, 2 * p, 40, 16, 4, 12, 4);
        parts[3] = BuildMinecraftPartBox(0, -10 * p, -2 * p, 4 * p, 2 * p, 2 * p, 32, 48, 4, 12, 4);
        parts[4] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 0, 16, 4, 12, 4);
        parts[5] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 16, 48, 4, 12, 4);
        parts[6] = BuildMinecraftPartBox(-5 * p, -16 * p, -1 * p, 5 * p, 0, 0, 0, 0, 1, 1, 0, 1.0f, 1.0f);
        // Slim 3px Alex arms (indices 7 & 8)
        parts[7] = BuildMinecraftPartBox(-3 * p, -10 * p, -2 * p, 0, 2 * p, 2 * p, 40, 16, 3, 12, 4);
        parts[8] = BuildMinecraftPartBox(0, -10 * p, -2 * p, 3 * p, 2 * p, 2 * p, 32, 48, 3, 12, 4);
        // Authentic Mojang 64x32 Cape UV box (index 9: 10x16x1 at u=0, v=0; outer cape face is -Z back!)
        // Flip X/Z UV orientation so outer cape design faces -Z cleanly when viewing character's back
        parts[9] = BuildMinecraftPartBox(-5 * p, -16 * p, -1 * p, 5 * p, 0, 0, 0, 0, 10, 16, 1, 64.0f, 32.0f);

        glGenVertexArrays(10, part_vao_);
        glGenBuffers(10, part_vbo_);
        for (int i = 0; i < 10; ++i) {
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
    GLuint part_vao_[10]{};
    GLuint part_vbo_[10]{};
};

} // namespace

QImage BuildDefaultSkinImage() {
    QImage img(64, 64, QImage::Format_RGBA8888);
    img.fill(Qt::transparent);

    auto fill = [&](int x0, int y0, int w, int h, int r, int g, int b, int a = 255) {
        QColor c(r, g, b, a);
        for (int y = y0; y < y0 + h; ++y) {
            for (int x = x0; x < x0 + w; ++x) {
                if (x >= 0 && x < 64 && y >= 0 && y < 64) {
                    img.setPixelColor(x, y, c);
                }
            }
        }
    };

    fill(0, 0, 32, 16, 206, 162, 128);
    fill(8, 0, 8, 8, 68, 45, 29);
    fill(24, 8, 8, 8, 60, 39, 25);
    fill(0, 8, 8, 4, 64, 42, 27);
    fill(16, 8, 8, 4, 64, 42, 27);
    fill(8, 8, 8, 2, 68, 45, 29);
    fill(8, 10, 1, 1, 68, 45, 29);
    fill(15, 10, 1, 1, 68, 45, 29);

    fill(9, 12, 1, 1, 245, 245, 245);
    fill(10, 12, 1, 1, 56, 72, 138);
    fill(13, 12, 1, 1, 56, 72, 138);
    fill(14, 12, 1, 1, 245, 245, 245);
    fill(11, 13, 2, 1, 174, 128, 96);
    fill(10, 14, 4, 1, 122, 74, 52);

    fill(16, 16, 24, 16, 32, 148, 146);
    fill(20, 20, 8, 12, 36, 162, 158);
    fill(22, 20, 4, 2, 238, 138, 52);
    fill(20, 30, 8, 2, 26, 114, 118);

    fill(40, 16, 16, 16, 204, 158, 124);
    fill(40, 16, 16, 8, 32, 148, 146);
    fill(32, 48, 16, 16, 204, 158, 124);
    fill(32, 48, 16, 8, 32, 148, 146);

    fill(0, 16, 16, 16, 54, 62, 118);
    fill(0, 28, 16, 4, 56, 56, 62);
    fill(16, 48, 16, 16, 54, 62, 118);
    fill(16, 60, 16, 4, 56, 56, 62);
    return img;
}

QImage LoadNormalizedSkinImage(const QString& png_path) {
    if (png_path.isEmpty()) return BuildDefaultSkinImage();
    QImage loaded(png_path);
    if (loaded.isNull() || loaded.width() < 64 || loaded.height() < 32) {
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

QImage PlayerHeadProvider::requestImage(const QString&, QSize* size, const QSize&) {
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

    connect(&frame_timer_, &QTimer::timeout, this, &QQuickItem::update);
    frame_timer_.start(16);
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
