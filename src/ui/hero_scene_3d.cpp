#include "ui/hero_scene_3d.h"

#include "RmlUi_Include_GL3.h"
#include <stb_image.h>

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

    static Mat4 Scale(float x, float y, float z) {
        Mat4 r;
        r.m[0] = x;
        r.m[5] = y;
        r.m[10] = z;
        r.m[15] = 1.0f;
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

    static Mat4 PerspectiveFlipY(float fov_rad, float aspect, float znear, float zfar) {
        Mat4 r;
        float f = 1.0f / std::tan(fov_rad * 0.5f);
        r.m[0] = f / aspect;
        // Negate Y so FBO v=0 corresponds to the top of the image in RmlUi
        r.m[5] = -f;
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

GLuint CompileProgram(const char* vs_src, const char* fs_src) {
    auto compile = [](GLenum type, const char* src) -> GLuint {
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

// Sky gradient + warm voxel sunset sun
const char* kSkyVs = R"(#version 330 core
layout(location = 0) in vec2 aPos;
out vec2 vUv;
void main() {
    // Flip Y so vUv.y = 0 at visual top, 1 at visual bottom when displayed by RmlUi
    vUv = vec2(aPos.x * 0.5 + 0.5, aPos.y * 0.5 + 0.5);
    gl_Position = vec4(aPos, 0.999, 1.0);
}
)";

const char* kSkyFs = R"(#version 330 core
in vec2 vUv;
uniform float uTime;
out vec4 FragColor;
void main() {
    float t = clamp(vUv.y, 0.0, 1.0);
    // Warm creamy Minecraft sunset sky: twilight zenith -> peach -> golden horizon -> warm amber haze
    vec3 cTop = vec3(0.16, 0.21, 0.36);
    vec3 cMid = vec3(0.50, 0.38, 0.54);
    vec3 cWarm = vec3(0.96, 0.58, 0.40);
    vec3 cLow = vec3(1.00, 0.82, 0.56);

    vec3 col = mix(cTop, cMid, smoothstep(0.0, 0.42, t));
    col = mix(col, cWarm, smoothstep(0.35, 0.72, t));
    col = mix(col, cLow, smoothstep(0.68, 1.0, t));

    // Soft glowing sun + subtle blocky Minecraft sun core
    vec2 sunPos = vec2(0.24, 0.44);
    vec2 d = (vUv - sunPos) * vec2(2.7, 1.0);
    float dist = length(d);
    col += vec3(1.0, 0.85, 0.55) * exp(-dist * 4.5) * 0.65;
    if (abs(d.x) < 0.095 && abs(d.y) < 0.095) {
        col = mix(col, vec3(1.0, 0.97, 0.86), 0.92);
    }

    // Subtle drifting voxel clouds in upper sky
    float cloudBand = smoothstep(0.10, 0.16, t) * (1.0 - smoothstep(0.32, 0.38, t));
    float cx = fract(vUv.x * 2.2 + uTime * 0.008);
    float cloudMask = step(0.12, cx) * step(cx, 0.36) + step(0.62, cx) * step(cx, 0.82);
    col = mix(col, vec3(1.0, 0.93, 0.84), clamp(cloudMask, 0.0, 1.0) * cloudBand * 0.28);

    // Subtle dark vignette at bottom edge for crisp floating pill contrast
    col *= mix(1.0, 0.55, smoothstep(0.76, 1.0, t));

    FragColor = vec4(col, 1.0);
}
)";

// Colored voxel blocks shader (sunlit directional + warm hemisphere ambient)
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
    vec3 ambient = mix(vec3(0.34, 0.30, 0.42), vec3(0.62, 0.56, 0.52), vNormal.y * 0.5 + 0.5);
    vec3 lit = vColor * (ambient + vec3(0.95, 0.82, 0.64) * ndl * 0.68);
    FragColor = vec4(lit, 1.0);
}
)";

// Textured player skin shader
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
        // Creamy Blaze-ember animated cape gradient with subtle geometric emblem
        vec2 capeUv = fract(vUv);
        vec3 topC = vec3(1.0, 0.62, 0.20);
        vec3 botC = vec3(0.84, 0.23, 0.14);
        baseColor = mix(topC, botC, capeUv.y);
        float border = step(capeUv.x, 0.11) + step(0.89, capeUv.x) + step(capeUv.y, 0.07) + step(0.93, capeUv.y);
        if (border > 0.5) baseColor = vec3(0.24, 0.12, 0.10);
        // Diamond ember icon in center
        vec2 p = abs(capeUv - vec2(0.5, 0.48)) * vec2(1.0, 1.5);
        if (p.x + p.y < 0.24) baseColor = vec3(1.0, 0.90, 0.48);
    } else {
        vec4 tex = texture(uSkin, vUv);
        if (tex.a < 0.1) discard;
        baseColor = tex.rgb;
    }
    vec3 sunDir = normalize(vec3(-0.55, 0.70, 0.58));
    float ndl = max(dot(normalize(vNormal), sunDir), 0.0);
    vec3 lit = baseColor * (0.58 + 0.50 * ndl);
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

    // +Y Top
    quad(x0, y1, z0, x0, y1, z1, x1, y1, z1, x1, y1, z0, 0, 1, 0, top_c);
    // -Y Bottom
    quad(x0, y0, z1, x0, y0, z0, x1, y0, z0, x1, y0, z1, 0, -1, 0, bot_c);
    // +Z Front
    quad(x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1, 0, 0, 1, side_c);
    // -Z Back
    quad(x1, y0, z0, x0, y0, z0, x0, y1, z0, x1, y1, z0, 0, 0, -1, side_c);
    // +X Right
    quad(x1, y0, z1, x1, y0, z0, x1, y1, z0, x1, y1, z1, 1, 0, 0, side_c);
    // -X Left
    quad(x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0, -1, 0, 0, side_c);
}

// Build a standard Minecraft UV-mapped box (64x64 pixel space) around a custom pivot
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

    // Front (+Z): [u+d, v+d] -> [u+d+w, v+d+h]
    face(x0, y1, z1, u + d, v + d,
         x1, y1, z1, u + d + w, v + d,
         x1, y0, z1, u + d + w, v + d + h,
         x0, y0, z1, u + d, v + d + h, 0, 0, 1);

    // Back (-Z): [u+d+w+d, v+d] -> [u+d+w+d+w, v+d+h]
    face(x1, y1, z0, u + d + w + d, v + d,
         x0, y1, z0, u + d + w + d + w, v + d,
         x0, y0, z0, u + d + w + d + w, v + d + h,
         x1, y0, z0, u + d + w + d, v + d + h, 0, 0, -1);

    // Right (-X from viewer's left): [u, v+d] -> [u+d, v+d+h]
    face(x0, y1, z0, u, v + d,
         x0, y1, z1, u + d, v + d,
         x0, y0, z1, u + d, v + d + h,
         x0, y0, z0, u, v + d + h, -1, 0, 0);

    // Left (+X): [u+d+w, v+d] -> [u+d+w+d, v+d+h]
    face(x1, y1, z1, u + d + w, v + d,
         x1, y1, z0, u + d + w + d, v + d,
         x1, y0, z0, u + d + w + d, v + d + h,
         x1, y0, z1, u + d + w, v + d + h, 1, 0, 0);

    // Top (+Y): [u+d, v] -> [u+d+w, v+d]
    face(x0, y1, z0, u + d, v,
         x1, y1, z0, u + d + w, v,
         x1, y1, z1, u + d + w, v + d,
         x0, y1, z1, u + d, v + d, 0, 1, 0);

    // Bottom (-Y): [u+d+w, v] -> [u+d+w+w, v+d]
    face(x0, y0, z1, u + d + w, v,
         x1, y0, z1, u + d + w + w, v,
         x1, y0, z0, u + d + w + w, v + d,
         x0, y0, z0, u + d + w, v + d, 0, -1, 0);

    return out;
}

// Generate a crisp procedural 64x64 classic Minecraft-inspired skin so first launch looks awesome
std::vector<uint8_t> GenerateDefaultSkinRgba() {
    std::vector<uint8_t> px(64 * 64 * 4, 0);
    auto fill = [&](int x0, int y0, int w, int h, uint8_t r, uint8_t g, uint8_t b, uint8_t a = 255) {
        for (int y = y0; y < y0 + h; ++y) {
            for (int x = x0; x < x0 + w; ++x) {
                if (x < 0 || x >= 64 || y < 0 || y >= 64) continue;
                int idx = (y * 64 + x) * 4;
                px[idx + 0] = r;
                px[idx + 1] = g;
                px[idx + 2] = b;
                px[idx + 3] = a;
            }
        }
    };

    // Head base (skin tone)
    fill(0, 0, 32, 16, 206, 162, 128);
    // Hair top, back, sides, fringe
    fill(8, 0, 8, 8, 68, 45, 29);
    fill(24, 8, 8, 8, 60, 39, 25);
    fill(0, 8, 8, 4, 64, 42, 27);
    fill(16, 8, 8, 4, 64, 42, 27);
    fill(8, 8, 8, 2, 68, 45, 29);
    fill(8, 10, 1, 1, 68, 45, 29);
    fill(15, 10, 1, 1, 68, 45, 29);
    // Eyes (crisp white + deep blue-amber glint)
    fill(9, 12, 1, 1, 245, 245, 245);
    fill(10, 12, 1, 1, 56, 72, 138);
    fill(13, 12, 1, 1, 56, 72, 138);
    fill(14, 12, 1, 1, 245, 245, 245);
    // Nose & smile
    fill(11, 13, 2, 1, 174, 128, 96);
    fill(10, 14, 4, 1, 122, 74, 52);

    // Torso (warm emerald-teal jacket with ember collar accent)
    fill(16, 16, 24, 16, 32, 148, 146);
    fill(20, 20, 8, 12, 36, 162, 158);
    fill(22, 20, 4, 2, 238, 138, 52);  // Blaze ember V-neck accent
    fill(20, 30, 8, 2, 26, 114, 118);

    // Right arm & Left arm (sleeve + skin forearm)
    fill(40, 16, 16, 16, 204, 158, 124);
    fill(40, 16, 16, 8, 32, 148, 146);
    fill(32, 48, 16, 16, 204, 158, 124);
    fill(32, 48, 16, 8, 32, 148, 146);

    // Right leg & Left leg (deep indigo jeans + dark boots)
    fill(0, 16, 16, 16, 54, 62, 118);
    fill(0, 28, 16, 4, 56, 56, 62);
    fill(16, 48, 16, 16, 54, 62, 118);
    fill(16, 60, 16, 4, 56, 56, 62);

    return px;
}

} // namespace

HeroScene3D::~HeroScene3D() {
    Shutdown();
}

bool HeroScene3D::Initialize(int width, int height) {
    if (initialized_) return true;
    width_ = width;
    height_ = height;

    sky_prog_ = CompileProgram(kSkyVs, kSkyFs);
    block_prog_ = CompileProgram(kBlockVs, kBlockFs);
    skin_prog_ = CompileProgram(kSkinVs, kSkinFs);
    if (!sky_prog_ || !block_prog_ || !skin_prog_) return false;

    // Offscreen FBO
    glGenFramebuffers(1, &fbo_);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo_);

    glGenTextures(1, &fbo_color_tex_);
    glBindTexture(GL_TEXTURE_2D, fbo_color_tex_);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width_, height_, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, fbo_color_tex_, 0);

    glGenRenderbuffers(1, &fbo_depth_rbo_);
    glBindRenderbuffer(GL_RENDERBUFFER, fbo_depth_rbo_);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, width_, height_);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, fbo_depth_rbo_);

    bool complete = (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (!complete) return false;

    BuildMeshes();
    LoadDefaultSkin();

    initialized_ = true;
    return true;
}

void HeroScene3D::Shutdown() {
    if (!initialized_) return;
    if (fbo_) glDeleteFramebuffers(1, &fbo_);
    if (fbo_color_tex_) glDeleteTextures(1, &fbo_color_tex_);
    if (fbo_depth_rbo_) glDeleteRenderbuffers(1, &fbo_depth_rbo_);
    if (skin_tex_) glDeleteTextures(1, &skin_tex_);
    if (head_tex_) glDeleteTextures(1, &head_tex_);
    if (sky_prog_) glDeleteProgram(sky_prog_);
    if (block_prog_) glDeleteProgram(block_prog_);
    if (skin_prog_) glDeleteProgram(skin_prog_);
    if (sky_vao_) glDeleteVertexArrays(1, &sky_vao_);
    if (sky_vbo_) glDeleteBuffers(1, &sky_vbo_);
    if (world_vao_) glDeleteVertexArrays(1, &world_vao_);
    if (world_vbo_) glDeleteBuffers(1, &world_vbo_);
    for (int i = 0; i < 7; ++i) {
        if (part_vao_[i]) glDeleteVertexArrays(1, &part_vao_[i]);
        if (part_vbo_[i]) glDeleteBuffers(1, &part_vbo_[i]);
    }
    initialized_ = false;
}

void HeroScene3D::BuildMeshes() {
    // 1. Fullscreen sky quad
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

    // 2. Voxel grassy meadow terrain + voxel oak tree + warm flower accents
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
        // Dirt body
        PushColoredBox(world, x, y - 0.58f, z, 1.0f, 0.84f, 1.0f, dirt_c, grass_side, dirt_c);
        // Lush grass top cap
        PushColoredBox(world, x, y - 0.08f, z, 1.002f, 0.17f, 1.002f, grass_top, grass_cap, dirt_c);
    };

    // Foreground meadow & rolling hillsteps
    for (int gz = -5; gz <= 2; ++gz) {
        for (int gx = -7; gx <= 7; ++gx) {
            int gy = 0;
            if (gx <= -4 && gz <= -1) gy = 1;
            if (gx >= 4 && gz <= -1) gy = 1;
            if (gz <= -4 && (gx <= -3 || gx >= 3)) gy = 2;
            add_grass_block(gx, gy, gz);
            if (gy >= 1) add_grass_block(gx, gy - 1, gz);
        }
    }

    // Raised pedestal ledge for the player so boots sit cleanly above the hero glass footer
    add_grass_block(0, 1, 0);
    add_grass_block(-1, 1, 0);
    add_grass_block(1, 1, 0);
    add_grass_block(0, 1, -1);

    // Voxel oak tree on the left hill (scaled cleanly so the full canopy fits inside the hero frame)
    for (int ty = 1; ty <= 2; ++ty) {
        PushColoredBox(world, -4.4f, static_cast<float>(ty) + 0.5f, -2.5f, 0.72f, 0.95f, 0.72f, wood_c, wood_c, wood_c);
    }
    PushColoredBox(world, -4.4f, 3.05f, -2.5f, 2.2f, 0.88f, 2.2f, leaf_top, leaf_side, leaf_side);
    PushColoredBox(world, -4.4f, 3.85f, -2.5f, 1.35f, 0.75f, 1.35f, leaf_top, leaf_side, leaf_side);

    // Second voxel tree on the far right hill
    for (int ty = 1; ty <= 2; ++ty) {
        PushColoredBox(world, 4.6f, static_cast<float>(ty) + 0.5f, -2.6f, 0.68f, 0.90f, 0.68f, wood_c, wood_c, wood_c);
    }
    PushColoredBox(world, 4.6f, 2.95f, -2.6f, 2.0f, 0.82f, 2.0f, leaf_top, leaf_side, leaf_side);
    PushColoredBox(world, 4.6f, 3.70f, -2.6f, 1.15f, 0.70f, 1.15f, leaf_top, leaf_side, leaf_side);

    // Tiny voxel poppy & dandelion flowers flanking the player pedestal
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

    // 3. Minecraft character limb meshes (1 pixel = 1/16 block = 0.0625 units)
    constexpr float p = 0.0625f;
    std::array<std::vector<SkinVertex>, 7> parts;
    // 0: Head (pivot at neck bottom y=0, extends up 8px)
    parts[0] = BuildMinecraftPartBox(-4 * p, 0, -4 * p, 4 * p, 8 * p, 4 * p, 0, 0, 8, 8, 8);
    // 1: Torso (pivot at waist bottom y=0, extends up 12px)
    parts[1] = BuildMinecraftPartBox(-4 * p, 0, -2 * p, 4 * p, 12 * p, 2 * p, 16, 16, 8, 12, 4);
    // 2: Right Arm (pivot at shoulder y=0, extends down 12px)
    parts[2] = BuildMinecraftPartBox(-4 * p, -10 * p, -2 * p, 0, 2 * p, 2 * p, 40, 16, 4, 12, 4);
    // 3: Left Arm (pivot at shoulder y=0, extends down 12px)
    parts[3] = BuildMinecraftPartBox(0, -10 * p, -2 * p, 4 * p, 2 * p, 2 * p, 32, 48, 4, 12, 4);
    // 4: Right Leg (pivot at hip y=0, extends down 12px)
    parts[4] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 0, 16, 4, 12, 4);
    // 5: Left Leg (pivot at hip y=0, extends down 12px)
    parts[5] = BuildMinecraftPartBox(-2 * p, -12 * p, -2 * p, 2 * p, 0, 2 * p, 16, 48, 4, 12, 4);
    // 6: Blaze Cape (pivot at upper back y=0, 10px wide x 16px tall x 1px thick, normalized 0..1 UVs)
    parts[6] = BuildMinecraftPartBox(-5 * p, -16 * p, -1 * p, 5 * p, 0, 0, 0, 0, 1, 1, 0, 1.0f, 1.0f);

    glGenVertexArrays(7, part_vao_);
    glGenBuffers(7, part_vbo_);
    for (int i = 0; i < 7; ++i) {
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

    glBindVertexArray(0);
    glBindBuffer(GL_ARRAY_BUFFER, 0);
}

void HeroScene3D::LoadDefaultSkin() {
    auto rgba = GenerateDefaultSkinRgba();
    UploadSkinAndHead(rgba.data(), 64, 64, false);
}

void HeroScene3D::LoadSkinFromFile(const std::string& png_path, bool slim_arms) {
    if (png_path.empty()) {
        LoadDefaultSkin();
        return;
    }
    int w = 0, h = 0, ch = 0;
    unsigned char* pixels = stbi_load(png_path.c_str(), &w, &h, &ch, 4);
    if (!pixels || w < 64 || h < 32) {
        if (pixels) stbi_image_free(pixels);
        LoadDefaultSkin();
        return;
    }

    // Upgrade legacy 64x32 skins into 64x64 layout by copying right leg/arm to left leg/arm
    if (h == 32) {
        std::vector<uint8_t> upgraded(64 * 64 * 4, 0);
        std::memcpy(upgraded.data(), pixels, 64 * 32 * 4);
        // Copy right leg (0,16,16x16) -> left leg (16,48) and right arm (40,16) -> left arm (32,48)
        for (int y = 0; y < 16; ++y) {
            std::memcpy(&upgraded[((48 + y) * 64 + 16) * 4], &pixels[((16 + y) * 64 + 0) * 4], 16 * 4);
            std::memcpy(&upgraded[((48 + y) * 64 + 32) * 4], &pixels[((16 + y) * 64 + 40) * 4], 16 * 4);
        }
        UploadSkinAndHead(upgraded.data(), 64, 64, slim_arms);
    } else {
        UploadSkinAndHead(pixels, w, h, slim_arms);
    }
    stbi_image_free(pixels);
}

void HeroScene3D::UploadSkinAndHead(const uint8_t* rgba, int w, int h, bool slim_arms) {
    slim_arms_ = slim_arms;

    if (!skin_tex_) glGenTextures(1, &skin_tex_);
    glBindTexture(GL_TEXTURE_2D, skin_tex_);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    // Composite 8x8 face (8,8) + hat overlay (40,8) scaled up crisply to 64x64 premultiplied RGBA for RmlUi
    std::vector<uint8_t> head(64 * 64 * 4, 255);
    int scale = w / 64;
    if (scale < 1) scale = 1;
    for (int py = 0; py < 64; ++py) {
        int sy = (8 + (py / 8)) * scale;
        for (int px = 0; px < 64; ++px) {
            int sx = (8 + (px / 8)) * scale;
            int hx = (40 + (px / 8)) * scale;
            int b_idx = (std::min(sy, h - 1) * w + std::min(sx, w - 1)) * 4;
            int h_idx = (std::min(sy, h - 1) * w + std::min(hx, w - 1)) * 4;

            float br = rgba[b_idx + 0];
            float bg = rgba[b_idx + 1];
            float bb = rgba[b_idx + 2];
            float ha = rgba[h_idx + 3] / 255.0f;

            uint8_t fr = static_cast<uint8_t>(br * (1.0f - ha) + rgba[h_idx + 0] * ha);
            uint8_t fg = static_cast<uint8_t>(bg * (1.0f - ha) + rgba[h_idx + 1] * ha);
            uint8_t fb = static_cast<uint8_t>(bb * (1.0f - ha) + rgba[h_idx + 2] * ha);

            int dst = (py * 64 + px) * 4;
            head[dst + 0] = fr;
            head[dst + 1] = fg;
            head[dst + 2] = fb;
            head[dst + 3] = 255;
        }
    }

    if (!head_tex_) glGenTextures(1, &head_tex_);
    glBindTexture(GL_TEXTURE_2D, head_tex_);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 64, 64, 0, GL_RGBA, GL_UNSIGNED_BYTE, head.data());
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
}

void HeroScene3D::Render(float time_seconds, float display_aspect) {
    if (!initialized_) return;

    GLint prev_fbo = 0;
    GLint prev_vp[4]{};
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prev_fbo);
    glGetIntegerv(GL_VIEWPORT, prev_vp);

    glBindFramebuffer(GL_FRAMEBUFFER, fbo_);
    glViewport(0, 0, width_, height_);
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_STENCIL_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_CULL_FACE);

    glClearColor(0.10f, 0.12f, 0.18f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

    // 1. Sky backdrop
    glDisable(GL_DEPTH_TEST);
    glUseProgram(sky_prog_);
    glUniform1f(glGetUniformLocation(sky_prog_, "uTime"), time_seconds);
    glBindVertexArray(sky_vao_);
    glDrawArrays(GL_TRIANGLES, 0, 6);

    // 2. Camera setup (subtle gentle breathing camera drift)
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);

    float aspect = (display_aspect > 0.2f)
                       ? display_aspect
                       : (static_cast<float>(width_) / static_cast<float>(height_));
    Mat4 proj = Mat4::PerspectiveFlipY(36.0f * kPi / 180.0f, aspect, 0.1f, 60.0f);
    float cam_x = std::sin(time_seconds * 0.35f) * 0.22f;
    float cam_y = 2.30f + std::sin(time_seconds * 0.6f) * 0.03f;
    Mat4 view = Mat4::LookAt(cam_x, cam_y, 6.4f, 0.0f, 1.55f, 0.0f);
    Mat4 vp = Mat4::Multiply(proj, view);

    // 3. Draw sunlit voxel world
    glUseProgram(block_prog_);
    glUniformMatrix4fv(glGetUniformLocation(block_prog_, "uMVP"), 1, GL_FALSE, vp.m);
    glBindVertexArray(world_vao_);
    glDrawArrays(GL_TRIANGLES, 0, world_vertex_count_);

    // 4. Draw animated 3D player + billowing Blaze Cape (standing on raised grass pedestal y=1.0)
    glUseProgram(skin_prog_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, skin_tex_);
    glUniform1i(glGetUniformLocation(skin_prog_, "uSkin"), 0);

    GLint loc_mvp = glGetUniformLocation(skin_prog_, "uMVP");
    GLint loc_model = glGetUniformLocation(skin_prog_, "uModel");
    GLint loc_cape = glGetUniformLocation(skin_prog_, "uUseCapeColor");

    constexpr float p = 0.0625f;
    float body_yaw = std::sin(time_seconds * 0.7f) * 0.24f - 0.12f;
    float bob = std::sin(time_seconds * 2.2f) * 0.015f;
    Mat4 root = Mat4::Multiply(Mat4::Translate(0.0f, 1.0f + bob, 0.0f), Mat4::RotateY(body_yaw));

    auto draw_part = [&](int idx, const Mat4& local, bool is_cape = false) {
        Mat4 model = Mat4::Multiply(root, local);
        Mat4 mvp = Mat4::Multiply(vp, model);
        glUniformMatrix4fv(loc_mvp, 1, GL_FALSE, mvp.m);
        glUniformMatrix4fv(loc_model, 1, GL_FALSE, model.m);
        glUniform1i(loc_cape, is_cape ? 1 : 0);
        glBindVertexArray(part_vao_[idx]);
        glDrawArrays(GL_TRIANGLES, 0, 36);
    };

    // Legs (hip at y = 12px)
    float leg_sway = std::sin(time_seconds * 1.4f) * 0.04f;
    draw_part(4, Mat4::Multiply(Mat4::Translate(-2 * p, 12 * p, 0), Mat4::RotateX(leg_sway)));
    draw_part(5, Mat4::Multiply(Mat4::Translate(2 * p, 12 * p, 0), Mat4::RotateX(-leg_sway)));

    // Torso (y = 12px -> 24px)
    draw_part(1, Mat4::Translate(0, 12 * p, 0));

    // Head (neck at y = 24px, gentle friendly look around)
    float head_yaw = std::sin(time_seconds * 1.05f) * 0.22f;
    float head_pitch = std::sin(time_seconds * 0.8f) * 0.06f;
    Mat4 head_m = Mat4::Multiply(
        Mat4::Translate(0, 24 * p, 0),
        Mat4::Multiply(Mat4::RotateY(head_yaw), Mat4::RotateX(head_pitch)));
    draw_part(0, head_m);

    // Right arm (relaxed subtle swing)
    float r_arm = std::sin(time_seconds * 1.8f) * 0.08f;
    draw_part(2, Mat4::Multiply(
                     Mat4::Translate(-4 * p, 22 * p, 0),
                     Mat4::Multiply(Mat4::RotateZ(-0.08f), Mat4::RotateX(r_arm))));

    // Left arm (cheerful Dawn-style wave!)
    float wave_z = 2.45f + std::sin(time_seconds * 4.2f) * 0.28f;
    draw_part(3, Mat4::Multiply(
                     Mat4::Translate(4 * p, 22 * p, 0),
                     Mat4::Multiply(Mat4::RotateZ(wave_z), Mat4::RotateX(0.18f))));

    // Animated Blaze Cape gently billowing on the back
    float cape_pitch = 0.22f + std::sin(time_seconds * 2.8f) * 0.10f;
    draw_part(6, Mat4::Multiply(
                     Mat4::Translate(0, 24 * p, -2.1f * p),
                     Mat4::RotateX(cape_pitch)),
              true);

    // Restore OpenGL state cleanly for RmlUi
    glDisable(GL_DEPTH_TEST);
    glBindVertexArray(0);
    glUseProgram(0);
    glBindTexture(GL_TEXTURE_2D, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prev_fbo));
    glViewport(prev_vp[0], prev_vp[1], prev_vp[2], prev_vp[3]);
}

} // namespace blaze::ui
