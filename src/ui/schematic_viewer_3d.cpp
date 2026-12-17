#include "ui/schematic_viewer_3d.h"
#include "ui/schematic_block_models.h"

#include "core/paths.h"

#include <QColor>
#include <QElapsedTimer>
#include <QBuffer>
#include <QPainter>
#include <QPainterPath>
#include <QMatrix4x4>
#include <QMetaObject>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QOpenGLFunctions_3_3_Core>
#include <QQuickOpenGLUtils>
#include <QQuickWindow>
#include <QVector3D>
#include <QtMath>

#include <QDir>

#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <unordered_map>
#include <unordered_set>

namespace blaze::ui {

namespace {

constexpr int kTileSize = 16;
constexpr size_t kMaxMeshVertices = 2'500'000;

struct TileRect {
    float u0 = 0.0f, v0 = 0.0f, u1 = 1.0f, v1 = 1.0f;
};

struct BlockFaceTextures {
    std::string top;
    std::string bottom;
    std::string side;
    std::string front;
    std::string extra; // secondary texture (e.g. plant inside potted_* flower pot)
    std::array<float, 3> top_tint = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> side_tint = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> bottom_tint = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> extra_tint = {1.0f, 1.0f, 1.0f};
};

enum class BlockShape : uint8_t {
    Air = 0,
    FullOpaque,
    FullCutout,       // leaves, mob_spawner, etc. (alpha cutout, double-sided)
    FullTranslucent,  // glass, stained_glass, ice, water, slime, honey
    SlabBottom,
    SlabTop,
    Stairs,
    FenceOrWall,
    PaneOrBars,
    ThinBottom,       // carpet, pressure plate, snow layer, rail, redstone, petals
    Door,             // thin oriented panel (alpha cutout)
    Trapdoor,         // horizontal or open vertical panel (alpha cutout)
    LadderOrVine,     // wall-hugging thin alpha-cutout sheet
    FlowerPot,        // small pot + optional crossed plant above
    Lantern,          // lantern body (standing or hanging)
    Chain,            // slim crossed chain planes
    Torch,
    Sign,             // slim wooden sign board
    Cross             // flowers, tall grass, saplings, cobweb, sugar cane, hanging roots
};

struct PaletteVisual {
    schematic::Model model;
    BlockShape shape = BlockShape::Air;
    bool culls_neighbors = false;
    bool cutout = false;
    bool translucent = false;
    bool is_water = false;
    bool is_open = false;
    bool is_hanging = false;
    bool has_pot_plant = false;
    uint8_t vine_mask = 0; // bit0=N, bit1=S, bit2=E, bit3=W, bit4=UP
    int facing = 0; // 0=north(-Z), 1=south(+Z), 2=east(+X), 3=west(-X)
    bool top_half = false;
    TileRect uv_top, uv_bottom, uv_side, uv_front, uv_extra;
    std::array<float, 3> tint_top = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> tint_side = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> tint_bottom = {1.0f, 1.0f, 1.0f};
    std::array<float, 3> tint_extra = {1.0f, 1.0f, 1.0f};
};

bool EndsWith(const std::string& s, const std::string& suffix) {
    return s.size() >= suffix.size() && s.compare(s.size() - suffix.size(), suffix.size(), suffix) == 0;
}

bool Contains(const std::string& s, const std::string& sub) {
    return s.find(sub) != std::string::npos;
}

void SplitNamespace(const std::string& full, std::string& ns, std::string& id) {
    const size_t colon = full.find(':');
    if (colon == std::string::npos) {
        ns = "minecraft";
        id = full;
    } else {
        ns = full.substr(0, colon);
        id = full.substr(colon + 1);
    }
}

std::string PrettyBlockDisplayName(const std::string& full_id) {
    std::string ns, id;
    SplitNamespace(full_id, ns, id);
    std::string out;
    bool cap = true;
    for (char c : id) {
        if (c == '_') {
            out.push_back(' ');
            cap = true;
        } else {
            out.push_back(cap ? static_cast<char>(std::toupper(static_cast<unsigned char>(c))) : c);
            cap = false;
        }
    }
    if (ns != "minecraft" && !ns.empty()) {
        out += " (" + ns + ")";
    }
    return out;
}

// Draw a small orthographic inventory view using the same resolved geometry
// and UVs as the preview. Bake once per material on the loading thread.
QImage MaterialIcon(const schematic::Model& model, const BlockFaceTextures& ft,
                     const std::unordered_map<std::string, QImage>& tiles) {
    QImage image(40, 40, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    // Orthogonal unit axes keep the inventory view at the same scale in
    // every direction (45 degrees around the block, 30 degrees down).
    const QVector3D right = QVector3D(1, 0, -1).normalized();
    const QVector3D eye = QVector3D(std::sqrt(0.375f), .5f, std::sqrt(0.375f));
    const QVector3D up = QVector3D::crossProduct(eye, right);
    struct Surface { const schematic::Face* face; float depth; QPolygonF polygon; };
    std::vector<Surface> visible;
    QRectF bounds;
    for (const auto& face : model.faces) {
        if (QVector3D::dotProduct(face.normal, eye) <= .001f || !tiles.contains(face.texture)) continue;
        Surface surface{&face, 0, {}};
        for (const auto& p : face.corners) {
            surface.depth += QVector3D::dotProduct(p, eye);
            surface.polygon << QPointF(QVector3D::dotProduct(p, right), -QVector3D::dotProduct(p, up));
        }
        bounds |= surface.polygon.boundingRect();
        visible.push_back(std::move(surface));
    }
    std::stable_sort(visible.begin(), visible.end(), [](const auto& a, const auto& b) {
        return a.depth < b.depth;
    });
    if (bounds.isEmpty()) {
        if (!tiles.contains(ft.side)) return {};
        return tiles.at(ft.side).scaled(40, 40, Qt::KeepAspectRatio);
    } else {
        QPainter painter(&image);
        const auto scale = 38.0 / std::max(bounds.width(), bounds.height());
        for (auto& surface : visible) {
            const auto& face = *surface.face;
            QPolygonF uv;
            for (const auto& point : face.uv) uv << point.toPointF();
            for (auto& point : surface.polygon) point = (point - bounds.center()) * scale + QPointF(20,20);
            QTransform mapping;
            if (!QTransform::quadToQuad(uv, surface.polygon, mapping)) continue;
            auto tile = tiles.at(face.texture).scaled(32, 32);
            const auto tint = face.tinted ? ft.side_tint : std::array<float,3>{1,1,1};
            const float light = .73f + .27f * face.normal.y() + .12f * face.normal.z();
            for (int y = 0; y < tile.height(); ++y) {
                auto* pixel = tile.scanLine(y);
                for (int x = 0; x < tile.width(); ++x, pixel += 4)
                    for (int c = 0; c < 3; ++c)
                        pixel[c] = static_cast<uchar>(std::min(255.f, pixel[c] * tint[c] * light));
            }
            painter.save();
            QPainterPath clip;
            clip.addPolygon(surface.polygon);
            painter.setClipPath(clip);
            painter.setTransform(mapping);
            painter.drawImage(QRectF(0, 0, 16, 16), tile);
            painter.restore();
        }
    }
    return image;
}

QString IconData(const QImage& image) {
    if (image.isNull()) return {};
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "PNG");
    return "data:image/png;base64," + QString::fromLatin1(bytes.toBase64());
}

// Resolve derived material base texture for stairs, slabs, walls, fences, etc.
std::string BaseTextureCandidate(const std::string& id) {
    auto strip = [&](const std::string& suffix) -> std::string {
        return id.substr(0, id.size() - suffix.size());
    };

    if (EndsWith(id, "_stairs")) {
        std::string b = strip("_stairs");
        if (b == "oak" || b == "spruce" || b == "birch" || b == "jungle" || b == "acacia" ||
            b == "dark_oak" || b == "mangrove" || b == "cherry" || b == "crimson" || b == "warped" || b == "bamboo" || b == "pale_oak") {
            return b + "_planks";
        }
        if (b == "brick") return "bricks";
        if (b == "stone_brick") return "stone_bricks";
        if (b == "mossy_stone_brick") return "mossy_stone_bricks";
        if (b == "nether_brick") return "nether_bricks";
        if (b == "red_nether_brick") return "red_nether_bricks";
        if (b == "end_stone_brick") return "end_stone_bricks";
        if (b == "deepslate_brick") return "deepslate_bricks";
        if (b == "deepslate_tile") return "deepslate_tiles";
        if (b == "polished_blackstone_brick") return "polished_blackstone_bricks";
        if (b == "mud_brick") return "mud_bricks";
        if (b == "prismarine_brick") return "prismarine_bricks";
        if (b == "quartz") return "quartz_block_side";
        if (b == "smooth_quartz") return "quartz_block_bottom";
        if (b == "sandstone" || b == "smooth_sandstone") return "sandstone_top";
        if (b == "red_sandstone" || b == "smooth_red_sandstone") return "red_sandstone_top";
        if (b == "purpur") return "purpur_block";
        if (b == "tuff_brick") return "tuff_bricks";
        if (b == "resin_brick") return "resin_bricks";
        return b;
    }
    if (EndsWith(id, "_slab")) {
        std::string b = strip("_slab");
        if (b == "oak" || b == "spruce" || b == "birch" || b == "jungle" || b == "acacia" ||
            b == "dark_oak" || b == "mangrove" || b == "cherry" || b == "crimson" || b == "warped" || b == "bamboo" || b == "pale_oak") {
            return b + "_planks";
        }
        if (b == "brick") return "bricks";
        if (b == "stone_brick") return "stone_bricks";
        if (b == "mossy_stone_brick") return "mossy_stone_bricks";
        if (b == "nether_brick") return "nether_bricks";
        if (b == "red_nether_brick") return "red_nether_bricks";
        if (b == "end_stone_brick") return "end_stone_bricks";
        if (b == "deepslate_brick") return "deepslate_bricks";
        if (b == "deepslate_tile") return "deepslate_tiles";
        if (b == "polished_blackstone_brick") return "polished_blackstone_bricks";
        if (b == "mud_brick") return "mud_bricks";
        if (b == "prismarine_brick") return "prismarine_bricks";
        if (b == "quartz") return "quartz_block_side";
        if (b == "smooth_quartz") return "quartz_block_bottom";
        if (b == "sandstone" || b == "smooth_sandstone") return "sandstone_top";
        if (b == "red_sandstone" || b == "smooth_red_sandstone") return "red_sandstone_top";
        if (b == "purpur") return "purpur_block";
        if (b == "tuff_brick") return "tuff_bricks";
        if (b == "resin_brick") return "resin_bricks";
        return b;
    }
    if (EndsWith(id, "_fence_gate")) return strip("_fence_gate") + "_planks";
    if (EndsWith(id, "_fence")) {
        std::string b = strip("_fence");
        if (b == "nether_brick") return "nether_bricks";
        return b + "_planks";
    }
    if (EndsWith(id, "_wall")) {
        std::string b = strip("_wall");
        if (b == "brick") return "bricks";
        if (b == "stone_brick") return "stone_bricks";
        if (b == "mossy_stone_brick") return "mossy_stone_bricks";
        if (b == "nether_brick") return "nether_bricks";
        if (b == "red_nether_brick") return "red_nether_bricks";
        if (b == "end_stone_brick") return "end_stone_bricks";
        if (b == "deepslate_brick") return "deepslate_bricks";
        if (b == "deepslate_tile") return "deepslate_tiles";
        if (b == "polished_blackstone_brick") return "polished_blackstone_bricks";
        if (b == "mud_brick") return "mud_bricks";
        if (b == "tuff_brick") return "tuff_bricks";
        return b;
    }
    if (EndsWith(id, "_carpet")) return strip("_carpet") + "_wool";
    if (EndsWith(id, "_pressure_plate")) {
        std::string b = strip("_pressure_plate");
        if (b == "stone" || b == "polished_blackstone") return b;
        if (b == "light_weighted") return "gold_block";
        if (b == "heavy_weighted") return "iron_block";
        return b + "_planks";
    }
    if (EndsWith(id, "_button")) {
        std::string b = strip("_button");
        if (b == "stone" || b == "polished_blackstone") return b;
        return b + "_planks";
    }
    if (EndsWith(id, "_stained_glass_pane")) return strip("_pane");
    if (id == "glass_pane") return "glass";
    if (EndsWith(id, "_wood") && !EndsWith(id, "stripped_")) {
        return strip("_wood") + "_log";
    }
    if (EndsWith(id, "_wood") && id.rfind("stripped_", 0) == 0) {
        return strip("_wood") + "_log";
    }
    if (EndsWith(id, "_hyphae")) return strip("_hyphae") + "_stem";
    if (id == "snow" || id == "snow_block") return "snow";
    if (id == "water") return "water_still";
    if (id == "lava") return "lava_still";
    if (id == "chest" || id == "trapped_chest") return "oak_planks";
    if (id == "ender_chest") return "obsidian";
    if (id == "smooth_stone") return "smooth_stone";
    if (id == "smooth_quartz") return "quartz_block_bottom";
    if (id == "smooth_sandstone") return "sandstone_top";
    if (id == "smooth_red_sandstone") return "red_sandstone_top";
    if (id == "infested_stone") return "stone";
    if (id == "infested_cobblestone") return "cobblestone";
    if (id == "infested_stone_bricks") return "stone_bricks";
    if (id == "wall_torch") return "torch";
    if (id == "soul_wall_torch") return "soul_torch";
    if (id == "redstone_wall_torch") return "redstone_torch";
    if (id == "short_grass" || id == "grass") return "short_grass";
    if (id == "tall_grass") return "tall_grass_top";
    return id;
}

BlockFaceTextures ResolveFaceTextures(const core::SchematicBlockState& st) {
    std::string ns, id;
    SplitNamespace(st.name, ns, id);
    const std::string base = BaseTextureCandidate(id);
    const std::string prefix = ns + ":";

    auto prop = [&](const std::string& k) -> std::string {
        auto it = st.props.find(k);
        return it == st.props.end() ? std::string{} : it->second;
    };
    const bool is_upper = (prop("half") == "upper");

    BlockFaceTextures ft;
    ft.top = prefix + base;
    ft.bottom = prefix + base;
    ft.side = prefix + base;
    ft.front = prefix + base;

    if (ns == "minecraft") {
        // Potted plants: terracotta pot + plant texture in `extra`
        if (id == "flower_pot" || id.rfind("potted_", 0) == 0) {
            ft.top = "minecraft:flower_pot";
            ft.bottom = "minecraft:flower_pot";
            ft.side = "minecraft:flower_pot";
            ft.front = "minecraft:flower_pot";
            if (id.rfind("potted_", 0) == 0) {
                std::string plant = id.substr(7);
                if (plant == "azalea_bush") plant = "azalea_plant";
                else if (plant == "flowering_azalea_bush") plant = "flowering_azalea_plant";
                else if (plant == "cactus") plant = "cactus_side";
                ft.extra = "minecraft:" + plant;
                if (plant == "fern" || plant == "short_grass" || plant == "grass") {
                    ft.extra_tint = {0.48f, 0.78f, 0.30f};
                }
            }
            return ft;
        }

        // Doors: top vs bottom texture by `half`
        if (EndsWith(id, "_door")) {
            const std::string part = "minecraft:" + id + (is_upper ? "_top" : "_bottom");
            ft.top = part; ft.bottom = part; ft.side = part; ft.front = part;
            return ft;
        }

        // Double-tall flowers & plants: top vs bottom texture by `half`
        if (id == "rose_bush" || id == "peony" || id == "lilac" ||
            id == "tall_grass" || id == "large_fern" || id == "pitcher_plant") {
            const std::string part = "minecraft:" + id + (is_upper ? "_top" : "_bottom");
            ft.top = part; ft.bottom = part; ft.side = part; ft.front = part;
            if (id == "tall_grass" || id == "large_fern") {
                ft.top_tint = {0.48f, 0.78f, 0.30f};
                ft.side_tint = ft.top_tint;
                ft.bottom_tint = ft.top_tint;
            }
            return ft;
        }
        if (id == "sunflower") {
            const std::string part = is_upper ? "minecraft:sunflower_front" : "minecraft:sunflower_bottom";
            ft.top = part; ft.bottom = part; ft.side = part; ft.front = part;
            return ft;
        }

        // Signs: use matching wood planks texture
        if (EndsWith(id, "_sign")) {
            std::string b = id;
            auto strip_s = [&](const std::string& suf) {
                if (EndsWith(b, suf)) b = b.substr(0, b.size() - suf.size());
            };
            strip_s("_wall_hanging_sign");
            strip_s("_hanging_sign");
            strip_s("_wall_sign");
            strip_s("_sign");
            const std::string plank = "minecraft:" + (b.empty() ? "oak" : b) + "_planks";
            ft.top = plank; ft.bottom = plank; ft.side = plank; ft.front = plank;
            return ft;
        }

        // Crops & berries (use mature/readable stage textures)
        if (id == "wheat") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:wheat_stage7"; return ft; }
        if (id == "carrots") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:carrots_stage3"; return ft; }
        if (id == "potatoes") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:potatoes_stage3"; return ft; }
        if (id == "beetroots") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:beetroots_stage3"; return ft; }
        if (id == "sweet_berry_bush") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:sweet_berry_bush_stage3"; return ft; }
        if (id == "nether_wart") { ft.side = ft.front = ft.top = ft.bottom = "minecraft:nether_wart_stage2"; return ft; }
        if (id == "cave_vines" || id == "cave_vines_plant") {
            const std::string tex = (prop("berries") == "true") ? ("minecraft:" + id + "_lit") : ("minecraft:" + id);
            ft.side = ft.front = ft.top = ft.bottom = tex;
            return ft;
        }
        if (id == "azalea" || id == "flowering_azalea") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = "minecraft:" + id + "_plant";
            ft.side = "minecraft:" + id + "_side";
            ft.front = ft.side;
            return ft;
        }
        if (id == "campfire" || id == "soul_campfire") {
            ft.top = "minecraft:" + id + "_fire";
            ft.bottom = "minecraft:campfire_log";
            ft.side = "minecraft:campfire_log_lit";
            ft.front = ft.side;
            return ft;
        }
        if (id == "cauldron" || id == "water_cauldron" || id == "lava_cauldron" || id == "powder_snow_cauldron") {
            ft.top = "minecraft:cauldron_top";
            ft.bottom = "minecraft:cauldron_bottom";
            ft.side = "minecraft:cauldron_side";
            ft.front = ft.side;
            return ft;
        }
        if (id == "composter") {
            ft.top = "minecraft:composter_top";
            ft.bottom = "minecraft:composter_bottom";
            ft.side = "minecraft:composter_side";
            ft.front = ft.side;
            return ft;
        }
        if (id == "anvil" || id == "chipped_anvil" || id == "damaged_anvil") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = "minecraft:anvil";
            ft.side = "minecraft:anvil";
            ft.front = ft.side;
            return ft;
        }
        if (id == "grindstone") {
            ft.top = "minecraft:grindstone_side";
            ft.bottom = "minecraft:grindstone_pivot";
            ft.side = "minecraft:grindstone_round";
            ft.front = ft.side;
            return ft;
        }
        if (id == "lectern") {
            ft.top = "minecraft:lectern_top";
            ft.bottom = "minecraft:oak_planks";
            ft.side = "minecraft:lectern_sides";
            ft.front = "minecraft:lectern_front";
            return ft;
        }
        if (id == "stonecutter") {
            ft.top = "minecraft:stonecutter_top";
            ft.bottom = "minecraft:stonecutter_bottom";
            ft.side = "minecraft:stonecutter_side";
            ft.front = ft.side;
            return ft;
        }
        if (id == "hopper") {
            ft.top = "minecraft:hopper_top";
            ft.bottom = "minecraft:hopper_outside";
            ft.side = "minecraft:hopper_outside";
            ft.front = ft.side;
            return ft;
        }
        if (id == "bamboo") {
            ft.top = ft.bottom = ft.side = ft.front = "minecraft:bamboo_stalk";
            return ft;
        }
        if (id == "grass_block") {
            ft.top = "minecraft:grass_block_top";
            ft.bottom = "minecraft:dirt";
            ft.side = "minecraft:grass_block_side";
            ft.front = ft.side;
            ft.extra = "minecraft:grass_block_side_overlay";
            ft.top_tint = {0.52f, 0.80f, 0.34f};
        } else if (id == "podzol") {
            ft.top = "minecraft:podzol_top";
            ft.bottom = "minecraft:dirt";
            ft.side = "minecraft:podzol_side";
            ft.front = ft.side;
        } else if (id == "mycelium") {
            ft.top = "minecraft:mycelium_top";
            ft.bottom = "minecraft:dirt";
            ft.side = "minecraft:mycelium_side";
            ft.front = ft.side;
        } else if (id == "dirt_path") {
            ft.top = "minecraft:dirt_path_top";
            ft.bottom = "minecraft:dirt";
            ft.side = "minecraft:dirt_path_side";
            ft.front = ft.side;
        } else if (EndsWith(id, "_log") || EndsWith(id, "_stem") || id == "bamboo_block" || id == "stripped_bamboo_block") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = ft.top;
            ft.side = "minecraft:" + id;
            ft.front = ft.side;
        } else if (id == "crafting_table") {
            ft.top = "minecraft:crafting_table_top";
            ft.bottom = "minecraft:oak_planks";
            ft.side = "minecraft:crafting_table_side";
            ft.front = "minecraft:crafting_table_front";
        } else if (id == "furnace" || id == "blast_furnace" || id == "smoker") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = ft.top;
            ft.side = "minecraft:" + id + "_side";
            ft.front = "minecraft:" + id + "_front";
        } else if (id == "bookshelf" || id == "chiseled_bookshelf") {
            ft.top = "minecraft:oak_planks";
            ft.bottom = "minecraft:oak_planks";
            ft.side = (id == "bookshelf") ? "minecraft:bookshelf" : "minecraft:chiseled_bookshelf_side";
            ft.front = (id == "bookshelf") ? "minecraft:bookshelf" : "minecraft:chiseled_bookshelf_occupied";
        } else if (id == "tnt") {
            ft.top = "minecraft:tnt_top";
            ft.bottom = "minecraft:tnt_bottom";
            ft.side = "minecraft:tnt_side";
            ft.front = ft.side;
        } else if (id == "sandstone" || id == "red_sandstone") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = "minecraft:" + id + "_bottom";
            ft.side = "minecraft:" + id;
            ft.front = ft.side;
        } else if (id == "quartz_block") {
            ft.top = "minecraft:quartz_block_top";
            ft.bottom = "minecraft:quartz_block_bottom";
            ft.side = "minecraft:quartz_block_side";
            ft.front = ft.side;
        } else if (id == "quartz_pillar" || id == "purpur_pillar" || id == "hay_block" ||
                   id == "bone_block" || id == "basalt" || id == "polished_basalt" || id == "deepslate") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = ft.top;
            ft.side = "minecraft:" + id + (id == "deepslate" ? "" : "_side");
            if (id == "quartz_pillar" || id == "purpur_pillar") ft.side = "minecraft:" + id;
            ft.front = ft.side;
        } else if (id == "pumpkin" || id == "carved_pumpkin" || id == "jack_o_lantern") {
            ft.top = "minecraft:pumpkin_top";
            ft.bottom = "minecraft:pumpkin_top";
            ft.side = "minecraft:pumpkin_side";
            ft.front = (id == "pumpkin") ? "minecraft:pumpkin_side" : ("minecraft:" + id);
        } else if (id == "melon") {
            ft.top = "minecraft:melon_top";
            ft.bottom = "minecraft:melon_top";
            ft.side = "minecraft:melon_side";
            ft.front = ft.side;
        } else if (id == "barrel") {
            ft.top = "minecraft:barrel_top";
            ft.bottom = "minecraft:barrel_bottom";
            ft.side = "minecraft:barrel_side";
            ft.front = ft.side;
        } else if (id == "piston" || id == "sticky_piston") {
            ft.top = (id == "sticky_piston") ? "minecraft:piston_top_sticky" : "minecraft:piston_top";
            ft.bottom = "minecraft:piston_bottom";
            ft.side = "minecraft:piston_side";
            ft.front = ft.side;
        } else if (id == "observer") {
            ft.top = "minecraft:observer_top";
            ft.bottom = "minecraft:observer_top";
            ft.side = "minecraft:observer_side";
            ft.front = "minecraft:observer_front";
        } else if (id == "dispenser" || id == "dropper") {
            ft.top = "minecraft:furnace_top";
            ft.bottom = "minecraft:furnace_top";
            ft.side = "minecraft:furnace_side";
            ft.front = "minecraft:" + id + "_front";
        } else if (id == "smithing_table" || id == "fletching_table" || id == "cartography_table" || id == "loom") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = "minecraft:oak_planks";
            ft.side = "minecraft:" + id + "_side";
            ft.front = "minecraft:" + id + "_front";
        } else if (id == "ancient_debris" || id == "lodestone" || id == "target" || id == "cactus") {
            ft.top = "minecraft:" + id + "_top";
            ft.bottom = (id == "cactus") ? "minecraft:cactus_bottom" : ft.top;
            ft.side = "minecraft:" + id + "_side";
            ft.front = ft.side;
        } else if (id == "jukebox") {
            ft.top = "minecraft:jukebox_top";
            ft.bottom = "minecraft:jukebox_side";
            ft.side = "minecraft:jukebox_side";
            ft.front = ft.side;
        } else if (id == "beehive" || id == "bee_nest") {
            ft.top = "minecraft:" + id + (id == "beehive" ? "_end" : "_top");
            ft.bottom = ft.top;
            ft.side = "minecraft:" + id + "_side";
            ft.front = "minecraft:" + id + "_front";
        } else if (id == "water") {
            ft.top_tint = {0.24f, 0.48f, 0.90f};
            ft.side_tint = ft.top_tint;
            ft.bottom_tint = ft.top_tint;
        } else if (EndsWith(id, "_leaves")) {
            if (id != "cherry_leaves" && id != "azalea_leaves" && id != "flowering_azalea_leaves" && id != "pale_oak_leaves") {
                std::array<float, 3> leaf_tint = {0.42f, 0.72f, 0.28f};
                if (id == "spruce_leaves") leaf_tint = {0.38f, 0.60f, 0.38f};
                else if (id == "birch_leaves") leaf_tint = {0.50f, 0.66f, 0.33f};
                ft.top_tint = leaf_tint;
                ft.side_tint = leaf_tint;
                ft.bottom_tint = leaf_tint;
            }
        } else if (id == "short_grass" || id == "grass" || id == "fern" ||
                   id == "vine" || id == "lily_pad" || id == "sugar_cane" || id == "bush") {
            ft.top_tint = {0.48f, 0.78f, 0.30f};
            ft.side_tint = ft.top_tint;
            ft.bottom_tint = ft.top_tint;
        }
    }
    return ft;
}

BlockShape ClassifyBlockShape(const core::SchematicBlockState& st,
                              bool& out_cutout,
                              bool& out_translucent,
                              bool& out_water) {
    out_cutout = false;
    out_translucent = false;
    out_water = false;
    if (st.IsAir()) return BlockShape::Air;

    std::string ns, id;
    SplitNamespace(st.name, ns, id);

    if (id == "water") {
        out_translucent = true;
        out_water = true;
        return BlockShape::FullTranslucent;
    }
    if (id == "glass" || EndsWith(id, "_stained_glass") || id == "tinted_glass" ||
        id == "ice" || id == "slime_block" || id == "honey_block" || id == "nether_portal") {
        out_translucent = true;
        return BlockShape::FullTranslucent;
    }
    if (EndsWith(id, "_leaves") || id == "spawner" || id == "mangrove_roots" ||
        id == "scaffolding" || id == "azalea" || id == "flowering_azalea") {
        out_cutout = true;
        return BlockShape::FullCutout;
    }
    if (id == "flower_pot" || id.rfind("potted_", 0) == 0) {
        out_cutout = true;
        return BlockShape::FlowerPot;
    }
    if (EndsWith(id, "_door")) {
        out_cutout = true;
        return BlockShape::Door;
    }
    if (EndsWith(id, "_trapdoor")) {
        out_cutout = true;
        return BlockShape::Trapdoor;
    }
    if (id == "lantern" || id == "soul_lantern" || EndsWith(id, "copper_lantern")) {
        out_cutout = true;
        return BlockShape::Lantern;
    }
    if (id == "chain" || EndsWith(id, "_chain")) {
        out_cutout = true;
        return BlockShape::Chain;
    }
    if (id == "ladder" || id == "vine" || id == "glow_lichen" || id == "sculk_vein") {
        out_cutout = true;
        return BlockShape::LadderOrVine;
    }
    if (EndsWith(id, "_sign")) {
        return BlockShape::Sign;
    }
    if (EndsWith(id, "_slab")) {
        auto it = st.props.find("type");
        if (it != st.props.end()) {
            if (it->second == "double") return BlockShape::FullOpaque;
            if (it->second == "top") return BlockShape::SlabTop;
        }
        return BlockShape::SlabBottom;
    }
    if (EndsWith(id, "_stairs")) {
        return BlockShape::Stairs;
    }
    if (EndsWith(id, "_fence") || EndsWith(id, "_wall") || EndsWith(id, "_fence_gate")) {
        return BlockShape::FenceOrWall;
    }
    if (EndsWith(id, "_pane") || id == "iron_bars") {
        if (Contains(id, "glass_pane")) out_translucent = true;
        else out_cutout = true;
        return BlockShape::PaneOrBars;
    }
    if (EndsWith(id, "_carpet") || EndsWith(id, "_pressure_plate") || id == "snow" ||
        EndsWith(id, "rail") || id == "redstone_wire" || id == "repeater" || id == "comparator" ||
        EndsWith(id, "_button") || id == "moss_carpet" || id == "lily_pad" ||
        id == "pink_petals" || id == "wildflowers" || id == "leaf_litter") {
        out_cutout = (id == "lily_pad" || id == "pink_petals" || id == "wildflowers" ||
                      id == "leaf_litter" || EndsWith(id, "rail") || id == "redstone_wire");
        return BlockShape::ThinBottom;
    }
    if (EndsWith(id, "torch") || id == "end_rod" || id == "lightning_rod" || id == "candle" || EndsWith(id, "_candle")) {
        out_cutout = true;
        return BlockShape::Torch;
    }
    if (id == "short_grass" || id == "grass" || id == "tall_grass" || id == "fern" || id == "large_fern" ||
        id == "dead_bush" || id == "bush" || id == "firefly_bush" || id == "cobweb" || id == "sugar_cane" ||
        EndsWith(id, "_sapling") || EndsWith(id, "_roots") || EndsWith(id, "_fungus") || EndsWith(id, "_coral") ||
        EndsWith(id, "_coral_fan") || id == "nether_sprouts" || id == "spore_blossom" ||
        id == "cave_vines" || id == "cave_vines_plant" || id == "weeping_vines" || id == "weeping_vines_plant" ||
        id == "twisting_vines" || id == "twisting_vines_plant" || id == "kelp" || id == "kelp_plant" ||
        id == "seagrass" || id == "tall_seagrass" || id == "dandelion" || id == "poppy" ||
        id == "blue_orchid" || id == "allium" || id == "azure_bluet" || EndsWith(id, "_tulip") ||
        id == "oxeye_daisy" || id == "cornflower" || id == "lily_of_the_valley" || id == "wither_rose" ||
        id == "torchflower" || id == "cactus_flower" || id == "closed_eyeblossom" || id == "open_eyeblossom" ||
        id == "sunflower" || id == "lilac" || id == "rose_bush" || id == "peony" || id == "pitcher_plant" ||
        id == "brown_mushroom" || id == "red_mushroom" || id == "sweet_berry_bush" || id == "wheat" ||
        id == "carrots" || id == "potatoes" || id == "beetroots" || id == "nether_wart" || id == "bamboo") {
        out_cutout = true;
        return BlockShape::Cross;
    }

    return BlockShape::FullOpaque;
}

int ParseFacing(const core::SchematicBlockState& st) {
    auto it = st.props.find("facing");
    if (it == st.props.end()) return 0;
    if (it->second == "south") return 1;
    if (it->second == "east") return 2;
    if (it->second == "west") return 3;
    return 0; // north
}

// Generate deterministic pleasant 16x16 textured fallback tile for unknown / modded blocks
QImage MakeFallbackTile(const std::string& key) {
    uint32_t h = 2166136261u;
    for (char c : key) {
        h ^= static_cast<uint8_t>(c);
        h *= 16777619u;
    }
    const int hue = static_cast<int>(h % 360u);
    const QColor base = QColor::fromHsl(hue, 78, 118);
    QImage img(kTileSize, kTileSize, QImage::Format_RGBA8888);
    for (int y = 0; y < kTileSize; ++y) {
        for (int x = 0; x < kTileSize; ++x) {
            uint32_t ph = h ^ static_cast<uint32_t>(x * 374761393u + y * 668265263u);
            ph = (ph ^ (ph >> 13)) * 1274126177u;
            const int delta = static_cast<int>((ph & 15u)) - 7;
            const bool border = (x == 0 || y == 0 || x == kTileSize - 1 || y == kTileSize - 1);
            const int bdelta = border ? -16 : delta;
            const int r = std::clamp(base.red() + bdelta, 20, 240);
            const int g = std::clamp(base.green() + bdelta, 20, 240);
            const int b = std::clamp(base.blue() + bdelta, 20, 240);
            img.setPixelColor(x, y, QColor(r, g, b, 255));
        }
    }
    return img;
}

// Push a single oriented textured quad (2 triangles, CCW front-facing)
void PushQuad(std::vector<SchematicMeshVertex>& dst,
              const std::array<float, 3>& p0,
              const std::array<float, 3>& p1,
              const std::array<float, 3>& p2,
              const std::array<float, 3>& p3,
              const std::array<float, 3>& n,
              const TileRect& uv,
              const std::array<float, 3>& tint) {
    if (dst.size() + 6 > kMaxMeshVertices) return;
    const SchematicMeshVertex v0{p0[0], p0[1], p0[2], n[0], n[1], n[2], uv.u0, uv.v1, tint[0], tint[1], tint[2]};
    const SchematicMeshVertex v1{p1[0], p1[1], p1[2], n[0], n[1], n[2], uv.u1, uv.v1, tint[0], tint[1], tint[2]};
    const SchematicMeshVertex v2{p2[0], p2[1], p2[2], n[0], n[1], n[2], uv.u1, uv.v0, tint[0], tint[1], tint[2]};
    const SchematicMeshVertex v3{p3[0], p3[1], p3[2], n[0], n[1], n[2], uv.u0, uv.v0, tint[0], tint[1], tint[2]};
    dst.push_back(v0); dst.push_back(v1); dst.push_back(v2);
    dst.push_back(v0); dst.push_back(v2); dst.push_back(v3);
}

void PushBox(std::vector<SchematicMeshVertex>& dst,
             float x0, float y0, float z0,
             float x1, float y1, float z1,
             const PaletteVisual& pv,
             uint8_t face_mask = 0x3F) {
    // Bit 0: +Y, Bit 1: -Y, Bit 2: +Z, Bit 3: -Z, Bit 4: +X, Bit 5: -X
    if (face_mask & 0x01) { // +Y (top)
        PushQuad(dst, {x0, y1, z1}, {x1, y1, z1}, {x1, y1, z0}, {x0, y1, z0}, {0, 1, 0}, pv.uv_top, pv.tint_top);
    }
    if (face_mask & 0x02) { // -Y (bottom)
        PushQuad(dst, {x0, y0, z0}, {x1, y0, z0}, {x1, y0, z1}, {x0, y0, z1}, {0, -1, 0}, pv.uv_bottom, pv.tint_bottom);
    }
    if (face_mask & 0x04) { // +Z (south)
        const TileRect& uv = (pv.facing == 1) ? pv.uv_front : pv.uv_side;
        PushQuad(dst, {x0, y0, z1}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z1}, {0, 0, 1}, uv, pv.tint_side);
    }
    if (face_mask & 0x08) { // -Z (north)
        const TileRect& uv = (pv.facing == 0) ? pv.uv_front : pv.uv_side;
        PushQuad(dst, {x1, y0, z0}, {x0, y0, z0}, {x0, y1, z0}, {x1, y1, z0}, {0, 0, -1}, uv, pv.tint_side);
    }
    if (face_mask & 0x10) { // +X (east)
        const TileRect& uv = (pv.facing == 2) ? pv.uv_front : pv.uv_side;
        PushQuad(dst, {x1, y0, z1}, {x1, y0, z0}, {x1, y1, z0}, {x1, y1, z1}, {1, 0, 0}, uv, pv.tint_side);
    }
    if (face_mask & 0x20) { // -X (west)
        const TileRect& uv = (pv.facing == 3) ? pv.uv_front : pv.uv_side;
        PushQuad(dst, {x0, y0, z0}, {x0, y0, z1}, {x0, y1, z1}, {x0, y1, z0}, {-1, 0, 0}, uv, pv.tint_side);
    }
}

void PushCrossRect(std::vector<SchematicMeshVertex>& dst,
                   float x0, float y0, float z0,
                   float x1, float y1, float z1,
                   const TileRect& uv,
                   const std::array<float, 3>& tint) {
    PushQuad(dst, {x0, y0, z0}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z0}, {0, 1, 0}, uv, tint);
    PushQuad(dst, {x1, y0, z0}, {x0, y0, z1}, {x0, y1, z1}, {x1, y1, z0}, {0, 1, 0}, uv, tint);
}

void PushCross(std::vector<SchematicMeshVertex>& dst, float bx, float by, float bz, const PaletteVisual& pv) {
    const float o = 0.14f;
    PushCrossRect(dst, bx + o, by, bz + o, bx + 1.0f - o, by + 0.94f, bz + 1.0f - o, pv.uv_side, pv.tint_side);
}

// =============================================================================
// OpenGL 3.3 Shaders (Background Gradient + Textured Voxel + Ground Grid)
// =============================================================================
constexpr const char* kBgVs = R"(#version 330 core
layout(location = 0) in vec2 aPos;
out vec2 vUv;
void main() {
    vUv = aPos * 0.5 + 0.5;
    gl_Position = vec4(aPos, 0.999, 1.0);
})";

constexpr const char* kBgFs = R"(#version 330 core
in vec2 vUv;
out vec4 FragColor;
void main() {
    vec3 bottomCol = vec3(0.043, 0.055, 0.082);
    vec3 topCol    = vec3(0.082, 0.106, 0.156);
    float d = length((vUv - vec2(0.5, 0.52)) * vec2(1.15, 1.0));
    vec3 col = mix(bottomCol, topCol, clamp(vUv.y, 0.0, 1.0));
    col += vec3(0.045, 0.032, 0.018) * max(0.0, 1.0 - d * 1.45);
    FragColor = vec4(col, 1.0);
})";

constexpr const char* kVoxelVs = R"(#version 330 core
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNorm;
layout(location = 2) in vec2 aUv;
layout(location = 3) in vec3 aTint;

uniform mat4 uMvp;

out vec3 vNorm;
// With MSAA the pixel center can fall outside a thin face and sample a neighboring tile.
centroid out vec2 vUv;
out vec3 vTint;

void main() {
    vNorm = aNorm;
    vUv = aUv;
    vTint = aTint;
    gl_Position = uMvp * vec4(aPos, 1.0);
})";

constexpr const char* kVoxelFs = R"(#version 330 core
in vec3 vNorm;
centroid in vec2 vUv;
in vec3 vTint;

uniform sampler2D uAtlas;
uniform int uPass; // 0 = opaque/cutout, 1 = translucent

out vec4 FragColor;

void main() {
    vec4 tex = texture(uAtlas, vUv);
    if (uPass == 0) {
        if (tex.a < 0.30) discard;
    } else {
        if (tex.a < 0.04) discard;
    }

    // Crisp Minecraft-style directional + hemisphere shading
    vec3 sunDir = normalize(vec3(0.55, 0.85, 0.42));
    float ndl = max(dot(normalize(vNorm), sunDir), 0.0);
    float faceShade = 0.78;
    if (vNorm.y > 0.5) faceShade = 1.00;
    else if (vNorm.y < -0.5) faceShade = 0.58;
    else if (abs(vNorm.x) > 0.5) faceShade = 0.84;
    else faceShade = 0.72;

    float light = clamp(faceShade * (0.76 + 0.30 * ndl), 0.50, 1.10);
    vec3 rgb = tex.rgb * vTint * light;
    float alpha = (uPass == 0) ? 1.0 : clamp(tex.a, 0.22, 0.92);
    FragColor = vec4(rgb, alpha);
})";

constexpr const char* kGridVs = R"(#version 330 core
layout(location = 0) in vec3 aPos;
uniform mat4 uMvp;
void main() {
    gl_Position = uMvp * vec4(aPos, 1.0);
})";

constexpr const char* kGridFs = R"(#version 330 core
uniform vec4 uColor;
out vec4 FragColor;
void main() {
    FragColor = uColor;
})";

} // namespace

// Cached atlas + resolved palette so Y-slice re-meshing is instant without re-reading JARs
struct SchematicViewportItem::CachedAtlasData {
    QImage atlas_image;
    std::vector<AnimatedTile> animations;
    std::vector<PaletteVisual> visuals;
    std::vector<float> grid_lines;
};

namespace {

std::shared_ptr<SchematicRenderPayload> BuildMeshFromCached(
    const core::SchematicData& data,
    const SchematicViewportItem::CachedAtlasData& atlas,
    int max_slice_y,
    uint64_t revision) {
    auto out = std::make_shared<SchematicRenderPayload>();
    out->revision = revision;
    out->grid_lines = atlas.grid_lines;
    out->atlas_image = atlas.atlas_image;
    out->animations = atlas.animations;

    const int W = data.width;
    const int H = data.height;
    const int L = data.length;
    const int eff_max_y = (max_slice_y <= 0 || max_slice_y >= H) ? H : max_slice_y;

    const float cx = static_cast<float>(W) * 0.5f;
    const float cz = static_cast<float>(L) * 0.5f;

    auto at_sliced = [&](int x, int y, int z) -> uint16_t {
        if (x < 0 || y < 0 || z < 0 || x >= W || y >= eff_max_y || z >= L) return 0;
        return data.At(x, y, z);
    };

    auto is_opaque_culler = [&](int x, int y, int z) -> bool {
        const uint16_t pid = at_sliced(x, y, z);
        if (pid == 0 || pid >= atlas.visuals.size()) return false;
        return atlas.visuals[pid].culls_neighbors;
    };

    auto is_same_or_opaque = [&](int x, int y, int z, uint16_t self_pid) -> bool {
        const uint16_t pid = at_sliced(x, y, z);
        if (pid == 0 || pid >= atlas.visuals.size()) return false;
        if (pid == self_pid) return true;
        return atlas.visuals[pid].culls_neighbors;
    };

    auto connects_side = [&](int x, int y, int z) -> bool {
        const uint16_t pid = at_sliced(x, y, z);
        if (pid == 0 || pid >= atlas.visuals.size()) return false;
        const BlockShape sh = atlas.visuals[pid].shape;
        return sh == BlockShape::FullOpaque || sh == BlockShape::FullCutout ||
               sh == BlockShape::FullTranslucent || sh == BlockShape::FenceOrWall ||
               sh == BlockShape::PaneOrBars;
    };

    out->opaque_verts.reserve(std::min<size_t>(static_cast<size_t>(data.total_blocks) * 12, 500'000));

    for (int y = 0; y < eff_max_y; ++y) {
        const float fy = static_cast<float>(y);
        for (int z = 0; z < L; ++z) {
            const float fz = static_cast<float>(z) - cz;
            for (int x = 0; x < W; ++x) {
                const uint16_t pid = data.At(x, y, z);
                if (pid == 0 || pid >= atlas.visuals.size()) continue;
                const PaletteVisual& pv = atlas.visuals[pid];
                if (pv.shape == BlockShape::Air) continue;

                const float fx = static_cast<float>(x) - cx;
                auto& dst = pv.translucent
                                ? out->translucent_verts
                                : (pv.cutout ? out->cutout_verts : out->opaque_verts);
                if (dst.size() + 64 >= kMaxMeshVertices) continue;

                if (!pv.model.faces.empty()) {
                    for (const auto& face : pv.model.faces) {
                        if (!face.cull.isNull()) {
                            const int nx = x + qRound(face.cull.x());
                            const int ny = y + qRound(face.cull.y());
                            const int nz = z + qRound(face.cull.z());
                            if (is_opaque_culler(nx, ny, nz) ||
                                (pv.translucent && at_sliced(nx, ny, nz) == pid)) continue;
                        }
                        if (dst.size() + 6 > kMaxMeshVertices) break;
                        const auto& n = face.normal;
                        const auto tint = face.tinted ? pv.tint_side : std::array<float,3>{1,1,1};
                        for (int i : {0,1,2,0,2,3}) {
                            const auto& p = face.corners[i];
                            const auto& uv = face.uv[i];
                            dst.push_back({fx+p.x(), fy+p.y(), fz+p.z(), n.x(), n.y(), n.z(),
                                           uv.x(), uv.y(), tint[0], tint[1], tint[2]});
                        }
                    }
                    continue;
                }

                switch (pv.shape) {
                    case BlockShape::FullOpaque:
                    case BlockShape::FullCutout: {
                        uint8_t mask = 0;
                        if (!is_opaque_culler(x, y + 1, z)) mask |= 0x01;
                        if (!is_opaque_culler(x, y - 1, z)) mask |= 0x02;
                        if (!is_opaque_culler(x, y, z + 1)) mask |= 0x04;
                        if (!is_opaque_culler(x, y, z - 1)) mask |= 0x08;
                        if (!is_opaque_culler(x + 1, y, z)) mask |= 0x10;
                        if (!is_opaque_culler(x - 1, y, z)) mask |= 0x20;
                        if (mask != 0) {
                            PushBox(dst, fx, fy, fz, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, mask);
                        }
                        break;
                    }
                    case BlockShape::FullTranslucent: {
                        uint8_t mask = 0;
                        if (!is_same_or_opaque(x, y + 1, z, pid)) mask |= 0x01;
                        if (!is_same_or_opaque(x, y - 1, z, pid)) mask |= 0x02;
                        if (!is_same_or_opaque(x, y, z + 1, pid)) mask |= 0x04;
                        if (!is_same_or_opaque(x, y, z - 1, pid)) mask |= 0x08;
                        if (!is_same_or_opaque(x + 1, y, z, pid)) mask |= 0x10;
                        if (!is_same_or_opaque(x - 1, y, z, pid)) mask |= 0x20;
                        if (mask != 0) {
                            const float top_y = (pv.is_water && (mask & 0x01)) ? (fy + 0.88f) : (fy + 1.0f);
                            PushBox(dst, fx, fy, fz, fx + 1.0f, top_y, fz + 1.0f, pv, mask);
                        }
                        break;
                    }
                    case BlockShape::SlabBottom:
                        PushBox(dst, fx, fy, fz, fx + 1.0f, fy + 0.5f, fz + 1.0f, pv, 0x3F);
                        break;
                    case BlockShape::SlabTop:
                        PushBox(dst, fx, fy + 0.5f, fz, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                        break;
                    case BlockShape::Stairs: {
                        const float base_y0 = pv.top_half ? (fy + 0.5f) : fy;
                        const float base_y1 = pv.top_half ? (fy + 1.0f) : (fy + 0.5f);
                        const float step_y0 = pv.top_half ? fy : (fy + 0.5f);
                        const float step_y1 = pv.top_half ? (fy + 0.5f) : (fy + 1.0f);
                        PushBox(dst, fx, base_y0, fz, fx + 1.0f, base_y1, fz + 1.0f, pv, 0x3F);
                        if (pv.facing == 0) { // north (-Z)
                            PushBox(dst, fx, step_y0, fz, fx + 1.0f, step_y1, fz + 0.5f, pv, 0x3F);
                        } else if (pv.facing == 1) { // south (+Z)
                            PushBox(dst, fx, step_y0, fz + 0.5f, fx + 1.0f, step_y1, fz + 1.0f, pv, 0x3F);
                        } else if (pv.facing == 2) { // east (+X)
                            PushBox(dst, fx + 0.5f, step_y0, fz, fx + 1.0f, step_y1, fz + 1.0f, pv, 0x3F);
                        } else { // west (-X)
                            PushBox(dst, fx, step_y0, fz, fx + 0.5f, step_y1, fz + 1.0f, pv, 0x3F);
                        }
                        break;
                    }
                    case BlockShape::FenceOrWall: {
                        PushBox(dst, fx + 0.375f, fy, fz + 0.375f, fx + 0.625f, fy + 1.0f, fz + 0.625f, pv, 0x3F);
                        if (connects_side(x, y, z - 1)) PushBox(dst, fx + 0.42f, fy + 0.25f, fz, fx + 0.58f, fy + 0.85f, fz + 0.375f, pv, 0x3F);
                        if (connects_side(x, y, z + 1)) PushBox(dst, fx + 0.42f, fy + 0.25f, fz + 0.625f, fx + 0.58f, fy + 0.85f, fz + 1.0f, pv, 0x3F);
                        if (connects_side(x + 1, y, z)) PushBox(dst, fx + 0.625f, fy + 0.25f, fz + 0.42f, fx + 1.0f, fy + 0.85f, fz + 0.58f, pv, 0x3F);
                        if (connects_side(x - 1, y, z)) PushBox(dst, fx, fy + 0.25f, fz + 0.42f, fx + 0.375f, fy + 0.85f, fz + 0.58f, pv, 0x3F);
                        break;
                    }
                    case BlockShape::PaneOrBars: {
                        const bool cN = connects_side(x, y, z - 1);
                        const bool cS = connects_side(x, y, z + 1);
                        const bool cE = connects_side(x + 1, y, z);
                        const bool cW = connects_side(x - 1, y, z);
                        if (!cN && !cS && !cE && !cW) {
                            PushBox(dst, fx + 0.44f, fy, fz + 0.44f, fx + 0.56f, fy + 1.0f, fz + 0.56f, pv, 0x3F);
                        } else {
                            if (cN || cS) {
                                const float z0 = cN ? fz : (fz + 0.46f);
                                const float z1 = cS ? (fz + 1.0f) : (fz + 0.54f);
                                PushQuad(dst, {fx + 0.5f, fy, z1}, {fx + 0.5f, fy, z0}, {fx + 0.5f, fy + 1.0f, z0}, {fx + 0.5f, fy + 1.0f, z1}, {1, 0, 0}, pv.uv_side, pv.tint_side);
                            }
                            if (cE || cW) {
                                const float x0 = cW ? fx : (fx + 0.46f);
                                const float x1 = cE ? (fx + 1.0f) : (fx + 0.54f);
                                PushQuad(dst, {x0, fy, fz + 0.5f}, {x1, fy, fz + 0.5f}, {x1, fy + 1.0f, fz + 0.5f}, {x0, fy + 1.0f, fz + 0.5f}, {0, 0, 1}, pv.uv_side, pv.tint_side);
                            }
                        }
                        break;
                    }
                    case BlockShape::ThinBottom:
                        PushBox(dst, fx, fy, fz, fx + 1.0f, fy + 0.0625f, fz + 1.0f, pv, 0x01);
                        break;
                    case BlockShape::Door: {
                        const float t = 0.1875f;
                        if (pv.facing == 0) PushBox(dst, fx, fy, fz + 1.0f - t, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                        else if (pv.facing == 1) PushBox(dst, fx, fy, fz, fx + 1.0f, fy + 1.0f, fz + t, pv, 0x3F);
                        else if (pv.facing == 2) PushBox(dst, fx, fy, fz, fx + t, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                        else PushBox(dst, fx + 1.0f - t, fy, fz, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                        break;
                    }
                    case BlockShape::Trapdoor: {
                        const float t = 0.1875f;
                        if (pv.is_open) {
                            // Open trapdoor stands vertically against the side opposite `facing`
                            if (pv.facing == 0) PushBox(dst, fx, fy, fz + 1.0f - t, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                            else if (pv.facing == 1) PushBox(dst, fx, fy, fz, fx + 1.0f, fy + 1.0f, fz + t, pv, 0x3F);
                            else if (pv.facing == 2) PushBox(dst, fx, fy, fz, fx + t, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                            else PushBox(dst, fx + 1.0f - t, fy, fz, fx + 1.0f, fy + 1.0f, fz + 1.0f, pv, 0x3F);
                        } else {
                            const float y0 = pv.top_half ? (fy + 1.0f - t) : fy;
                            const float y1 = pv.top_half ? (fy + 1.0f) : (fy + t);
                            PushBox(dst, fx, y0, fz, fx + 1.0f, y1, fz + 1.0f, pv, 0x3F);
                        }
                        break;
                    }
                    case BlockShape::LadderOrVine: {
                        const float o = 0.04f;
                        if (pv.vine_mask != 0) {
                            if (pv.vine_mask & 0x01) PushQuad(dst, {fx, fy, fz + o}, {fx + 1.0f, fy, fz + o}, {fx + 1.0f, fy + 1.0f, fz + o}, {fx, fy + 1.0f, fz + o}, {0, 0, 1}, pv.uv_side, pv.tint_side);
                            if (pv.vine_mask & 0x02) PushQuad(dst, {fx + 1.0f, fy, fz + 1.0f - o}, {fx, fy, fz + 1.0f - o}, {fx, fy + 1.0f, fz + 1.0f - o}, {fx + 1.0f, fy + 1.0f, fz + 1.0f - o}, {0, 0, -1}, pv.uv_side, pv.tint_side);
                            if (pv.vine_mask & 0x04) PushQuad(dst, {fx + 1.0f - o, fy, fz}, {fx + 1.0f - o, fy, fz + 1.0f}, {fx + 1.0f - o, fy + 1.0f, fz + 1.0f}, {fx + 1.0f - o, fy + 1.0f, fz}, {-1, 0, 0}, pv.uv_side, pv.tint_side);
                            if (pv.vine_mask & 0x08) PushQuad(dst, {fx + o, fy, fz + 1.0f}, {fx + o, fy, fz}, {fx + o, fy + 1.0f, fz}, {fx + o, fy + 1.0f, fz + 1.0f}, {1, 0, 0}, pv.uv_side, pv.tint_side);
                            if (pv.vine_mask & 0x10) PushQuad(dst, {fx, fy + 1.0f - o, fz + 1.0f}, {fx + 1.0f, fy + 1.0f - o, fz + 1.0f}, {fx + 1.0f, fy + 1.0f - o, fz}, {fx, fy + 1.0f - o, fz}, {0, -1, 0}, pv.uv_top, pv.tint_top);
                        } else {
                            // Ladder facing direction
                            if (pv.facing == 0) PushQuad(dst, {fx + 1.0f, fy, fz + 1.0f - o}, {fx, fy, fz + 1.0f - o}, {fx, fy + 1.0f, fz + 1.0f - o}, {fx + 1.0f, fy + 1.0f, fz + 1.0f - o}, {0, 0, -1}, pv.uv_side, pv.tint_side);
                            else if (pv.facing == 1) PushQuad(dst, {fx, fy, fz + o}, {fx + 1.0f, fy, fz + o}, {fx + 1.0f, fy + 1.0f, fz + o}, {fx, fy + 1.0f, fz + o}, {0, 0, 1}, pv.uv_side, pv.tint_side);
                            else if (pv.facing == 2) PushQuad(dst, {fx + o, fy, fz + 1.0f}, {fx + o, fy, fz}, {fx + o, fy + 1.0f, fz}, {fx + o, fy + 1.0f, fz + 1.0f}, {1, 0, 0}, pv.uv_side, pv.tint_side);
                            else PushQuad(dst, {fx + 1.0f - o, fy, fz}, {fx + 1.0f - o, fy, fz + 1.0f}, {fx + 1.0f - o, fy + 1.0f, fz + 1.0f}, {fx + 1.0f - o, fy + 1.0f, fz}, {-1, 0, 0}, pv.uv_side, pv.tint_side);
                        }
                        break;
                    }
                    case BlockShape::FlowerPot: {
                        // Small terracotta pot + crossed plant emerging above it
                        PushBox(dst, fx + 0.3125f, fy, fz + 0.3125f, fx + 0.6875f, fy + 0.375f, fz + 0.6875f, pv, 0x3F);
                        if (pv.has_pot_plant) {
                            PushCrossRect(dst, fx + 0.18f, fy + 0.25f, fz + 0.18f, fx + 0.82f, fy + 0.96f, fz + 0.82f, pv.uv_extra, pv.tint_extra);
                        }
                        break;
                    }
                    case BlockShape::Lantern: {
                        const float ly = pv.is_hanging ? (fy + 0.08f) : fy;
                        PushBox(dst, fx + 0.3125f, ly, fz + 0.3125f, fx + 0.6875f, ly + 0.4375f, fz + 0.6875f, pv, 0x3F);
                        PushBox(dst, fx + 0.375f, ly + 0.4375f, fz + 0.375f, fx + 0.625f, ly + 0.5625f, fz + 0.625f, pv, 0x3F);
                        break;
                    }
                    case BlockShape::Chain: {
                        PushCrossRect(dst, fx + 0.36f, fy, fz + 0.36f, fx + 0.64f, fy + 1.0f, fz + 0.64f, pv.uv_side, pv.tint_side);
                        break;
                    }
                    case BlockShape::Torch:
                        PushCrossRect(dst, fx + 0.22f, fy, fz + 0.22f, fx + 0.78f, fy + 0.85f, fz + 0.78f, pv.uv_side, pv.tint_side);
                        break;
                    case BlockShape::Sign:
                        PushBox(dst, fx + 0.08f, fy + 0.25f, fz + 0.44f, fx + 0.92f, fy + 0.78f, fz + 0.56f, pv, 0x3F);
                        break;
                    case BlockShape::Cross:
                        PushCross(dst, fx, fy, fz, pv);
                        break;
                    default:
                        break;
                }
            }
        }
    }

    return out;
}

// =============================================================================
// OpenGL 3.3 Core Renderer
// =============================================================================
class SchematicRenderer : public QQuickFramebufferObject::Renderer, protected QOpenGLFunctions_3_3_Core {
public:
    ~SchematicRenderer() override {
        if (!gl_ready_) return;
        if (atlas_tex_) glDeleteTextures(1, &atlas_tex_);
        if (opaque_vao_) glDeleteVertexArrays(1, &opaque_vao_);
        if (opaque_vbo_) glDeleteBuffers(1, &opaque_vbo_);
        if (cutout_vao_) glDeleteVertexArrays(1, &cutout_vao_);
        if (cutout_vbo_) glDeleteBuffers(1, &cutout_vbo_);
        if (trans_vao_) glDeleteVertexArrays(1, &trans_vao_);
        if (trans_vbo_) glDeleteBuffers(1, &trans_vbo_);
        if (grid_vao_) glDeleteVertexArrays(1, &grid_vao_);
        if (grid_vbo_) glDeleteBuffers(1, &grid_vbo_);
        if (bg_vao_) glDeleteVertexArrays(1, &bg_vao_);
        if (bg_vbo_) glDeleteBuffers(1, &bg_vbo_);
        if (bg_prog_) glDeleteProgram(bg_prog_);
        if (voxel_prog_) glDeleteProgram(voxel_prog_);
        if (grid_prog_) glDeleteProgram(grid_prog_);
    }

    QOpenGLFramebufferObject* createFramebufferObject(const QSize& size) override {
        QOpenGLFramebufferObjectFormat fmt;
        fmt.setAttachment(QOpenGLFramebufferObject::CombinedDepthStencil);
        fmt.setSamples(4);
        return new QOpenGLFramebufferObject(size, fmt);
    }

    void synchronize(QQuickFramebufferObject* item) override {
        auto* view = static_cast<SchematicViewportItem*>(item);
        window_ = view->window();
        cam_ = view->GetCameraState();

        bool changed = false;
        auto next = view->GetRenderPayload(uploaded_rev_, changed);
        if (changed && next) {
            pending_payload_ = std::move(next);
            payload_dirty_ = true;
        }
    }

    void render() override {
        if (!gl_ready_) {
            initializeOpenGLFunctions();
            InitResources();
            gl_ready_ = true;
        }

        if (payload_dirty_ && pending_payload_) {
            UploadPayload(*pending_payload_);
            uploaded_rev_ = pending_payload_->revision;
            pending_payload_.reset();
            payload_dirty_ = false;
        }

        if (!animations_.empty()) {
            const auto tick = animation_clock_.elapsed() / 50;
            glBindTexture(GL_TEXTURE_2D, atlas_tex_);
            for (auto& tile : animations_) {
                const int frame = tile.animation.FrameAt(tick);
                if (frame == tile.lastFrame) continue;
                const auto image = tile.animation.Image(frame, tile.size);
                glTexSubImage2D(GL_TEXTURE_2D, 0, tile.x, tile.y, tile.size, tile.size,
                                GL_RGBA, GL_UNSIGNED_BYTE, image.constBits());
                tile.lastFrame = frame;
            }
            glBindTexture(GL_TEXTURE_2D, 0);
        }

        const QSize fb = framebufferObject()->size();
        const int w = std::max(1, fb.width());
        const int h = std::max(1, fb.height());
        glViewport(0, 0, w, h);

        glDisable(GL_SCISSOR_TEST);
        glClearColor(0.05f, 0.065f, 0.095f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        // 1. Background Studio Gradient
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_CULL_FACE);
        glDisable(GL_BLEND);
        glUseProgram(bg_prog_);
        glBindVertexArray(bg_vao_);
        glDrawArrays(GL_TRIANGLES, 0, 6);

        // Build Camera Projection & View Matrices
        const float aspect = static_cast<float>(w) / static_cast<float>(h);
        QMatrix4x4 proj;
        const float far_plane = std::max(600.0f, cam_.distance * 8.0f);
        proj.perspective(42.0f, aspect, 0.25f, far_plane);

        const float yaw_rad = qDegreesToRadians(cam_.yaw_deg);
        const float pitch_rad = qDegreesToRadians(cam_.pitch_deg);
        const float cos_p = std::cos(pitch_rad);
        const QVector3D offset(
            std::sin(yaw_rad) * cos_p * cam_.distance,
            std::sin(pitch_rad) * cam_.distance,
            std::cos(yaw_rad) * cos_p * cam_.distance);
        const QVector3D eye = cam_.target + offset;

        QMatrix4x4 view_mat;
        view_mat.lookAt(eye, cam_.target, QVector3D(0.0f, 1.0f, 0.0f));
        const QMatrix4x4 mvp = proj * view_mat;

        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);
        glDepthMask(GL_TRUE);

        // 2. Subtle Ground Reference Grid (Y = -0.01)
        if (grid_vertex_count_ > 0) {
            glEnable(GL_BLEND);
            glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
            glUseProgram(grid_prog_);
            glUniformMatrix4fv(glGetUniformLocation(grid_prog_, "uMvp"), 1, GL_FALSE, mvp.constData());
            glUniform4f(glGetUniformLocation(grid_prog_, "uColor"), 0.55f, 0.64f, 0.80f, 0.22f);
            glBindVertexArray(grid_vao_);
            glDrawArrays(GL_LINES, 0, grid_vertex_count_);
            glDisable(GL_BLEND);
        }

        // 3. Solid Opaque Voxels (backface culled)
        if (opaque_count_ > 0 && atlas_tex_ != 0) {
            glEnable(GL_CULL_FACE);
            glCullFace(GL_BACK);
            glUseProgram(voxel_prog_);
            glUniformMatrix4fv(glGetUniformLocation(voxel_prog_, "uMvp"), 1, GL_FALSE, mvp.constData());
            glUniform1i(glGetUniformLocation(voxel_prog_, "uPass"), 0);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, atlas_tex_);
            glUniform1i(glGetUniformLocation(voxel_prog_, "uAtlas"), 0);
            glBindVertexArray(opaque_vao_);
            glDrawArrays(GL_TRIANGLES, 0, opaque_count_);
        }

        // 3B. Alpha-Cutout Voxels (Flowers, Leaves, Doors, Trapdoors, Vines, Chains, Pots — double-sided!)
        if (cutout_count_ > 0 && atlas_tex_ != 0) {
            glDisable(GL_CULL_FACE);
            glUseProgram(voxel_prog_);
            glUniformMatrix4fv(glGetUniformLocation(voxel_prog_, "uMvp"), 1, GL_FALSE, mvp.constData());
            glUniform1i(glGetUniformLocation(voxel_prog_, "uPass"), 0);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, atlas_tex_);
            glUniform1i(glGetUniformLocation(voxel_prog_, "uAtlas"), 0);
            glBindVertexArray(cutout_vao_);
            glDrawArrays(GL_TRIANGLES, 0, cutout_count_);
        }

        // 4. Translucent Pass (Glass, Water, Ice, Slime, Honey)
        if (trans_count_ > 0 && atlas_tex_ != 0) {
            glDisable(GL_CULL_FACE);
            glEnable(GL_BLEND);
            glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
            glDepthMask(GL_FALSE);
            glUseProgram(voxel_prog_);
            glUniformMatrix4fv(glGetUniformLocation(voxel_prog_, "uMvp"), 1, GL_FALSE, mvp.constData());
            glUniform1i(glGetUniformLocation(voxel_prog_, "uPass"), 1);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, atlas_tex_);
            glUniform1i(glGetUniformLocation(voxel_prog_, "uAtlas"), 0);
            glBindVertexArray(trans_vao_);
            glDrawArrays(GL_TRIANGLES, 0, trans_count_);
            glDepthMask(GL_TRUE);
            glDisable(GL_BLEND);
        }

        glBindVertexArray(0);
        glUseProgram(0);
        glBindTexture(GL_TEXTURE_2D, 0);
        glDisable(GL_CULL_FACE);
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

    void InitResources() {
        bg_prog_ = CompileProgram(kBgVs, kBgFs);
        voxel_prog_ = CompileProgram(kVoxelVs, kVoxelFs);
        grid_prog_ = CompileProgram(kGridVs, kGridFs);

        static constexpr float kQuad[12] = {
            -1.f, -1.f,  1.f, -1.f,  1.f,  1.f,
            -1.f, -1.f,  1.f,  1.f, -1.f,  1.f
        };
        glGenVertexArrays(1, &bg_vao_);
        glGenBuffers(1, &bg_vbo_);
        glBindVertexArray(bg_vao_);
        glBindBuffer(GL_ARRAY_BUFFER, bg_vbo_);
        glBufferData(GL_ARRAY_BUFFER, sizeof(kQuad), kQuad, GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), nullptr);

        auto setup_voxel_vao = [&](GLuint& vao, GLuint& vbo) {
            glGenVertexArrays(1, &vao);
            glGenBuffers(1, &vbo);
            glBindVertexArray(vao);
            glBindBuffer(GL_ARRAY_BUFFER, vbo);
            glEnableVertexAttribArray(0);
            glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, sizeof(SchematicMeshVertex),
                                  reinterpret_cast<const void*>(offsetof(SchematicMeshVertex, x)));
            glEnableVertexAttribArray(1);
            glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, sizeof(SchematicMeshVertex),
                                  reinterpret_cast<const void*>(offsetof(SchematicMeshVertex, nx)));
            glEnableVertexAttribArray(2);
            glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, sizeof(SchematicMeshVertex),
                                  reinterpret_cast<const void*>(offsetof(SchematicMeshVertex, u)));
            glEnableVertexAttribArray(3);
            glVertexAttribPointer(3, 3, GL_FLOAT, GL_FALSE, sizeof(SchematicMeshVertex),
                                  reinterpret_cast<const void*>(offsetof(SchematicMeshVertex, r)));
        };
        setup_voxel_vao(opaque_vao_, opaque_vbo_);
        setup_voxel_vao(cutout_vao_, cutout_vbo_);
        setup_voxel_vao(trans_vao_, trans_vbo_);

        glGenVertexArrays(1, &grid_vao_);
        glGenBuffers(1, &grid_vbo_);
        glBindVertexArray(grid_vao_);
        glBindBuffer(GL_ARRAY_BUFFER, grid_vbo_);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 3 * sizeof(float), nullptr);
        glBindVertexArray(0);
    }

    void UploadPayload(const SchematicRenderPayload& p) {
        if (p.atlas_image.isNull()) {
            animations_.clear();
            atlas_key_ = 0;
        } else if (p.atlas_image.cacheKey() != atlas_key_) {
            atlas_key_ = p.atlas_image.cacheKey();
            animations_ = p.animations;
            animation_clock_.start();
            QImage rgba = p.atlas_image.convertToFormat(QImage::Format_RGBA8888);
            if (!atlas_tex_) glGenTextures(1, &atlas_tex_);
            glBindTexture(GL_TEXTURE_2D, atlas_tex_);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, rgba.width(), rgba.height(), 0,
                         GL_RGBA, GL_UNSIGNED_BYTE, rgba.constBits());
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            glBindTexture(GL_TEXTURE_2D, 0);
        }

        opaque_count_ = static_cast<int>(p.opaque_verts.size());
        glBindBuffer(GL_ARRAY_BUFFER, opaque_vbo_);
        if (opaque_count_ > 0) {
            glBufferData(GL_ARRAY_BUFFER,
                         static_cast<GLsizeiptr>(p.opaque_verts.size() * sizeof(SchematicMeshVertex)),
                         p.opaque_verts.data(), GL_STATIC_DRAW);
        }

        cutout_count_ = static_cast<int>(p.cutout_verts.size());
        glBindBuffer(GL_ARRAY_BUFFER, cutout_vbo_);
        if (cutout_count_ > 0) {
            glBufferData(GL_ARRAY_BUFFER,
                         static_cast<GLsizeiptr>(p.cutout_verts.size() * sizeof(SchematicMeshVertex)),
                         p.cutout_verts.data(), GL_STATIC_DRAW);
        }

        trans_count_ = static_cast<int>(p.translucent_verts.size());
        glBindBuffer(GL_ARRAY_BUFFER, trans_vbo_);
        if (trans_count_ > 0) {
            glBufferData(GL_ARRAY_BUFFER,
                         static_cast<GLsizeiptr>(p.translucent_verts.size() * sizeof(SchematicMeshVertex)),
                         p.translucent_verts.data(), GL_STATIC_DRAW);
        }

        grid_vertex_count_ = static_cast<int>(p.grid_lines.size() / 3);
        glBindBuffer(GL_ARRAY_BUFFER, grid_vbo_);
        if (grid_vertex_count_ > 0) {
            glBufferData(GL_ARRAY_BUFFER,
                         static_cast<GLsizeiptr>(p.grid_lines.size() * sizeof(float)),
                         p.grid_lines.data(), GL_STATIC_DRAW);
        }
        glBindBuffer(GL_ARRAY_BUFFER, 0);
    }

    QQuickWindow* window_ = nullptr;
    bool gl_ready_ = false;
    GLuint bg_prog_ = 0, voxel_prog_ = 0, grid_prog_ = 0;
    GLuint bg_vao_ = 0, bg_vbo_ = 0;
    GLuint opaque_vao_ = 0, opaque_vbo_ = 0;
    GLuint cutout_vao_ = 0, cutout_vbo_ = 0;
    GLuint trans_vao_ = 0, trans_vbo_ = 0;
    GLuint grid_vao_ = 0, grid_vbo_ = 0;
    GLuint atlas_tex_ = 0;
    qint64 atlas_key_ = 0;
    QElapsedTimer animation_clock_;
    std::vector<AnimatedTile> animations_;

    int opaque_count_ = 0;
    int cutout_count_ = 0;
    int trans_count_ = 0;
    int grid_vertex_count_ = 0;

    SchematicViewportItem::CameraState cam_;
    uint64_t uploaded_rev_ = 0;
    bool payload_dirty_ = false;
    std::shared_ptr<SchematicRenderPayload> pending_payload_;
};

QImage UnitIcon(const core::SchematicResources& assets, const QString& unit) {
    // Chest and shulker inventory items use entity skins. Assemble the visible
    // faces in the skin's 64x64 UV space, then project them like an inventory cube.
    QImage top, front, side;
    if (unit == "Chests" || unit == "Shulkers") {
        const bool chest = unit == "Chests";
        auto skin = assets.Texture(chest ? "minecraft:@entity/chest/normal"
                                         : "minecraft:@entity/shulker/shulker", 256);
        if (skin.isNull()) return {};
        skin = skin.scaled(64, 64);
        if (chest) {
            top = skin.copy(28, 0, 14, 14);
            front = QImage(14, 14, QImage::Format_RGBA8888);
            side = QImage(14, 14, QImage::Format_RGBA8888);
            for (auto* face : {&front, &side}) {
                face->fill(Qt::transparent);
                QPainter painter(face);
                const int x = face == &front ? 14 : 0;
                painter.drawImage(0, 0, skin.copy(x, 14, 14, 5).mirrored(false, true));
                painter.drawImage(0, 5, skin.copy(x, 33, 14, 9).mirrored(false, true));
                if (face == &front) painter.drawImage(6, 3, skin.copy(1, 1, 2, 4).mirrored(false, true));
            }
        } else {
            top = skin.copy(16, 0, 16, 16);
            front = QImage(16, 16, QImage::Format_RGBA8888);
            side = QImage(16, 16, QImage::Format_RGBA8888);
            for (auto* face : {&front, &side}) {
                face->fill(Qt::transparent);
                QPainter painter(face);
                const int x = face == &front ? 16 : 0;
                painter.drawImage(0, 8, skin.copy(x, 44, 16, 8));
                painter.drawImage(0, 0, skin.copy(x, 16, 16, 12));
            }
        }
    } else if (unit == "Stacks") {
        top = assets.Texture("minecraft:grass_block_top", 64);
        front = assets.Texture("minecraft:grass_block_side", 64);
        auto grass = assets.Texture("minecraft:grass_block_side_overlay", 64);
        if (top.isNull() || front.isNull()) return {};
        for (auto* surface : {&top, &grass}) {
            if (surface->isNull()) continue;
            for (int y = 0; y < surface->height(); ++y) {
                auto* px = surface->scanLine(y);
                for (int x = 0; x < surface->width(); ++x, px += 4) {
                    px[0] = px[0] * 132 / 255;
                    px[1] = px[1] * 203 / 255;
                    px[2] = px[2] * 85 / 255;
                }
            }
        }
        if (!grass.isNull()) QPainter(&front).drawImage(front.rect(), grass);
        side = front;
    } else {
        return {};
    }

    QImage icon(48, 48, QImage::Format_ARGB32_Premultiplied);
    icon.fill(Qt::transparent);
    QPainter painter(&icon);
    auto face = [&](const QImage& texture, QTransform matrix, int shade) {
        painter.setTransform(matrix);
        painter.drawImage(QRect(0, 0, 1, 1), texture);
        if (shade) painter.fillRect(QRect(0, 0, 1, 1), QColor(0, 0, 0, shade));
    };
    face(top,   QTransform(23, 11, -23, 11, 24, 1), 0);
    face(front, QTransform(23, 11, 0, 24, 1, 12), 30);
    face(side,  QTransform(23, -11, 0, 24, 24, 23), 68);
    return icon;
}

// Use the same inventory artwork for standalone suggestions and schematic
// exports. The preview can reuse textures from the active pack's atlas.
QImage InventoryIcon(const core::SchematicResources& assets, schematic::BlockModels& reader,
                     const core::SchematicBlockState& state, const BlockFaceTextures& ft,
                     const schematic::Model* placed = nullptr,
                     const std::unordered_map<std::string, QImage>* atlas = nullptr) {
    const auto& id = state.name;
    if (id == "minecraft:chest" || id == "minecraft:shulker_box" || id == "minecraft:grass_block") {
        auto unit = UnitIcon(assets, id == "minecraft:chest" ? "Chests" :
                                      id == "minecraft:shulker_box" ? "Shulkers" : "Stacks");
        if (!unit.isNull()) return unit;
    }

    std::string sprite;
    auto model = reader.Inventory(id, &sprite);
    if (model.faces.empty()) {
        if (sprite.empty()) {
            const auto split = id.find(':');
            sprite = split == std::string::npos ? "minecraft:@item/" + id
                : id.substr(0, split + 1) + "@item/" + id.substr(split + 1);
        }
        auto image = assets.Texture(sprite, 64);
        if (!image.isNull()) return image;
        if (!placed) model = reader.Resolve(state);
    }
    const auto& geometry = model.faces.empty() && placed ? *placed : model;
    std::unordered_map<std::string, QImage> tiles;
    auto load = [&](const std::string& key) {
        if (key.empty() || tiles.contains(key)) return;
        auto tile = atlas && atlas->contains(key) ? atlas->at(key) : assets.Texture(key, 64);
        if (!tile.isNull()) tiles.emplace(key, std::move(tile));
    };
    for (const auto& face : geometry.faces) load(face.texture);
    load(ft.side);
    auto icon = MaterialIcon(geometry, ft, tiles);
    if (icon.isNull()) icon = assets.Texture(id, 64);
    return icon;
}

} // namespace

// =============================================================================
// SchematicViewportItem
// =============================================================================
QImage MaterialUnitProvider::requestImage(const QString& id, QSize* size, const QSize&) {
    const auto unit = id.section('/', 0, 0);
    const auto version = id.section('/', 1, 1);
    if (version.contains("..") || version.contains('\\') || version.contains(':')) return {};
    const auto jar = core::FindMinecraftClientJar(version.toStdString());
    // Reuse the archive index on the image loading thread while typing.
    thread_local std::filesystem::path cachedJar;
    thread_local core::SchematicResources assets;
    if (jar.empty()) return {};
    if (jar != cachedJar) {
        core::SchematicResources next;
        if (!next.Add(QString::fromStdWString(jar.wstring()))) return {};
        assets = std::move(next);
        cachedJar = jar;
    }
    if (unit == "block") {
        const auto name = id.section('/', 2, 2).toStdString();
        if (name.empty() || name.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_") != std::string::npos)
            return {};
        const core::SchematicBlockState state{"minecraft:" + name, {}};
        schematic::BlockModels reader(assets);
        auto icon = InventoryIcon(assets, reader, state, ResolveFaceTextures(state));
        if (icon.isNull()) icon = QImage(":/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png");
        if (size) *size = icon.size();
        return icon;
    }

    const auto icon = UnitIcon(assets, unit);
    if (size) *size = icon.size();
    return icon;
}

SchematicViewportItem::SchematicViewportItem(QQuickItem* parent)
    : QQuickFramebufferObject(parent) {
    setMirrorVertically(true);
    connect(&texture_timer_, &QTimer::timeout, this, [this]() {
        if (isVisible() && window() && window()->isExposed()) update();
    });
}

SchematicViewportItem::~SchematicViewportItem() {
    load_generation_.fetch_add(1);
    if (load_thread_.joinable()) {
        load_thread_.join();
    }
}

QQuickFramebufferObject::Renderer* SchematicViewportItem::createRenderer() const {
    return new SchematicRenderer();
}

void SchematicViewportItem::setSchematicPath(const QString& path) {
    if (schematic_path_ == path) return;
    schematic_path_ = path;
    if (!path.isEmpty()) refreshPacks();
    emit schematicPathChanged();
    StartLoadAsync();
}

void SchematicViewportItem::setInstanceGameDir(const QString& dir) {
    if (instance_game_dir_ == dir) return;
    instance_game_dir_ = dir;
    pack_mode_ = "instance";
    custom_packs_.clear();
    refreshPacks();
    if (!schematic_path_.isEmpty()) StartLoadAsync();
    emit contextChanged();
}

void SchematicViewportItem::setMcVersion(const QString& ver) {
    if (mc_version_ == ver) return;
    mc_version_ = ver;
    if (!schematic_path_.isEmpty()) StartLoadAsync();
    emit contextChanged();
}

QStringList SchematicViewportItem::selectedPacks() const {
    if (pack_mode_ == "instance") return packs_.active;
    return pack_mode_ == "custom" ? custom_packs_ : QStringList{};
}

QVariantMap SchematicViewportItem::packInfo(const QString& name) {
    if (!packs_.installed.contains(name)) return {};
    if (!pack_info_.contains(name)) {
        const auto path = QDir(instance_game_dir_ + "/resourcepacks").filePath(name);
        pack_info_.insert(name, core::SchematicResources::DescribePack(path));
    }
    return pack_info_.value(name);
}

void SchematicViewportItem::refreshPacks() {
    pack_info_.clear();
    packs_ = core::ResourcePacks::Scan(instance_game_dir_);
    custom_packs_.removeIf([&](const QString& name) { return !packs_.installed.contains(name); });
    emit packsChanged();
}

void SchematicViewportItem::applyPacks(const QString& mode, const QStringList& names) {
    if (mode != "instance" && mode != "vanilla" && mode != "custom") return;
    pack_mode_ = mode;
    custom_packs_.clear();
    for (const auto& name : names) {
        if (packs_.installed.contains(name) && !custom_packs_.contains(name)) custom_packs_.append(name);
    }
    emit packsChanged();
    StartLoadAsync(true);
}

void SchematicViewportItem::setMaxSliceY(int y) {
    if (max_slice_y_ == y) return;
    max_slice_y_ = y;
    emit maxSliceYChanged();
    RebuildMeshForSlice();
}

void SchematicViewportItem::resetCamera() {
    {
        QMutexLocker lk(&state_mutex_);
        camera_ = default_camera_;
    }
    update();
}

void SchematicViewportItem::orbitBy(float dx, float dy) {
    {
        QMutexLocker lk(&state_mutex_);
        camera_.yaw_deg -= dx * 0.42f;
        camera_.pitch_deg = std::clamp(camera_.pitch_deg + dy * 0.38f, -89.0f, 89.0f);
    }
    update();
}

void SchematicViewportItem::panBy(float dx, float dy) {
    {
        QMutexLocker lk(&state_mutex_);
        const float yaw_rad = qDegreesToRadians(camera_.yaw_deg);
        const float pitch_rad = qDegreesToRadians(camera_.pitch_deg);
        const float cos_p = std::cos(pitch_rad);
        const QVector3D forward(
            -std::sin(yaw_rad) * cos_p,
            -std::sin(pitch_rad),
            -std::cos(yaw_rad) * cos_p);
        const QVector3D world_up(0.0f, 1.0f, 0.0f);
        const QVector3D right = QVector3D::crossProduct(forward, world_up).normalized();
        const QVector3D cam_up = QVector3D::crossProduct(right, forward).normalized();
        const float scale = std::max(0.004f, camera_.distance * 0.00175f);
        camera_.target -= right * (dx * scale);
        camera_.target += cam_up * (dy * scale);
    }
    update();
}

void SchematicViewportItem::zoomBy(float wheelSteps) {
    if (std::abs(wheelSteps) < 0.001f) return;
    {
        QMutexLocker lk(&state_mutex_);
        const float max_dist = std::max(180.0f, scene_radius_ * 7.5f);
        camera_.distance = std::clamp(camera_.distance * std::pow(0.88f, wheelSteps), 1.8f, max_dist);
    }
    update();
}

SchematicViewportItem::CameraState SchematicViewportItem::GetCameraState() const {
    QMutexLocker lk(&state_mutex_);
    return camera_;
}

std::shared_ptr<SchematicRenderPayload> SchematicViewportItem::GetRenderPayload(
    uint64_t last_seen_rev, bool& out_changed) const {
    QMutexLocker lk(&state_mutex_);
    if (!payload_ || payload_->revision == last_seen_rev) {
        out_changed = false;
        return nullptr;
    }
    out_changed = true;
    return payload_;
}

void SchematicViewportItem::RebuildMeshForSlice() {
    std::shared_ptr<core::SchematicData> data;
    std::shared_ptr<CachedAtlasData> atlas;
    {
        QMutexLocker lk(&state_mutex_);
        data = loaded_data_;
        atlas = cached_atlas_;
    }
    if (!data || !data->ok || !atlas) return;
    const uint64_t rev = ++payload_rev_;
    auto next = BuildMeshFromCached(*data, *atlas, max_slice_y_, rev);
    {
        QMutexLocker lk(&state_mutex_);
        payload_ = std::move(next);
    }
    update();
}

void SchematicViewportItem::StartLoadAsync(bool preserveView) {
    texture_timer_.stop();
    const uint64_t gen = load_generation_.fetch_add(1) + 1;
    if (load_thread_.joinable()) {
        load_thread_.join();
    }

    if (schematic_path_.trimmed().isEmpty()) {
        loading_ = false;
        error_text_.clear();
        schematic_meta_.clear();
        material_list_.clear();
        {
            QMutexLocker lk(&state_mutex_);
            loaded_data_.reset();
            cached_atlas_.reset();
            auto empty = std::make_shared<SchematicRenderPayload>();
            empty->revision = ++payload_rev_;
            payload_ = std::move(empty);
        }
        emit loadStateChanged();
        update();
        return;
    }

    loading_ = true;
    error_text_.clear();
    emit loadStateChanged();

    const std::filesystem::path file_path(schematic_path_.toStdWString());
    const std::filesystem::path game_dir(instance_game_dir_.toStdWString());
    const std::string mc_ver = mc_version_.toStdString();
    const auto packNames = selectedPacks();
    auto previous = preserveView ? loaded_data_ : nullptr;
    const int slice = previous ? max_slice_y_ : 0;

    load_thread_ = std::thread([this, gen, file_path, game_dir, mc_ver, packNames, previous, slice]() {
        auto data = previous ? previous : std::make_shared<core::SchematicData>(core::ParseSchematicFile(file_path));
        if (load_generation_.load() != gen) return;

        if (!data->ok) {
            const QString err = QString::fromStdString(data->error.empty() ? "Failed to parse schematic." : data->error);
            QMetaObject::invokeMethod(this, [this, gen, err]() {
                if (load_generation_.load() != gen) return;
                loading_ = false;
                error_text_ = err;
                emit loadStateChanged();
            }, Qt::QueuedConnection);
            return;
        }

        // Collect all unique block textures referenced by the schematic palette
        std::vector<BlockFaceTextures> face_tex(data->palette.size());
        std::unordered_set<std::string> needed_keys;
        bool has_modded_ns = false;

        for (size_t i = 1; i < data->palette.size(); ++i) {
            if (data->palette[i].IsAir()) continue;
            face_tex[i] = ResolveFaceTextures(data->palette[i]);
            needed_keys.insert(face_tex[i].top);
            needed_keys.insert(face_tex[i].bottom);
            needed_keys.insert(face_tex[i].side);
            needed_keys.insert(face_tex[i].front);
            if (!face_tex[i].extra.empty()) {
                needed_keys.insert(face_tex[i].extra);
            }
            if (data->palette[i].name.rfind("minecraft:", 0) != 0) {
                has_modded_ns = true;
            }
        }

        std::unordered_map<std::string, QImage> tiles;
        const auto mc_jar = core::FindMinecraftClientJar(mc_ver);
        core::SchematicResources resources;
        QStringList skipped;
        for (const auto& name : packNames) {
            if (load_generation_.load() != gen) return;
            const auto path = game_dir / "resourcepacks" / name.toStdWString();
            if (!resources.Add(QString::fromStdWString(path.wstring()), true)) skipped.append(name);
        }
        resources.Add(QString::fromStdWString(mc_jar.wstring()));
        if (has_modded_ns && !game_dir.empty()) {
            QDir mods(QString::fromStdWString((game_dir / "mods").wstring()));
            for (const auto& file : mods.entryInfoList({"*.jar"}, QDir::Files)) {
                if (load_generation_.load() != gen) return;
                resources.Add(file.absoluteFilePath());
            }
        }

        std::vector<schematic::Model> models(data->palette.size());
        schematic::BlockModels reader(resources);
        for (size_t i = 1; i < data->palette.size(); ++i) {
            if (load_generation_.load() != gen) return;
            models[i] = reader.Resolve(data->palette[i]);
            for (const auto& face : models[i].faces) needed_keys.insert(face.texture);
        }

        // Bound the atlas while retaining high-resolution packs on normal builds.
        const int cols = std::max(1, int(std::ceil(std::sqrt(double(needed_keys.size())))));
        const int maxTile = std::clamp(4096 / cols, kTileSize, 512);
        int tileSize = kTileSize;
        std::unordered_map<std::string, core::TextureAnimation> animated;
        qint64 animationBytes = 0;
        for (const auto& key : needed_keys) {
            if (load_generation_.load() != gen) return;
            core::TextureAnimation animation;
            auto tile = resources.Texture(key, maxTile, &animation);
            if (!animation.strip.isNull() && animationBytes + animation.strip.sizeInBytes() <= 64 * 1024 * 1024) {
                animationBytes += animation.strip.sizeInBytes();
                animated.emplace(key, std::move(animation));
            }
            if (tile.isNull()) {
                if (key == "minecraft:chain") tile = resources.Texture("minecraft:iron_chain", maxTile);
                if (key == "minecraft:iron_chain") tile = resources.Texture("minecraft:chain", maxTile);
                if (key == "minecraft:grass") tile = resources.Texture("minecraft:short_grass", maxTile);
                if (key == "minecraft:short_grass") tile = resources.Texture("minecraft:grass", maxTile);
            }
            if (!tile.isNull()) {
                tileSize = std::max(tileSize, tile.width());
                tiles.emplace(key, std::move(tile));
            }
        }
        for (auto& [key, image] : tiles)
            if (image.width() != tileSize) image = image.scaled(tileSize, tileSize);

        // Composite green-tinted grass_block_side_overlay onto grass_block_side so grass blocks look authentic
        auto gs_it = tiles.find("minecraft:grass_block_side");
        auto gso_it = tiles.find("minecraft:grass_block_side_overlay");
        if (gs_it != tiles.end() && gso_it != tiles.end()) {
            QImage& base = gs_it->second;
            const QImage& ovl = gso_it->second;
            for (int py = 0; py < tileSize; ++py) {
                for (int px = 0; px < tileSize; ++px) {
                    const QColor oc = ovl.pixelColor(px, py);
                    if (oc.alpha() > 16) {
                        const float a = oc.alpha() / 255.0f;
                        const QColor bc = base.pixelColor(px, py);
                        const int r = static_cast<int>(bc.red() * (1.0f - a) + (oc.red() * 0.52f) * a);
                        const int g = static_cast<int>(bc.green() * (1.0f - a) + (oc.green() * 0.80f) * a);
                        const int b = static_cast<int>(bc.blue() * (1.0f - a) + (oc.blue() * 0.34f) * a);
                        base.setPixelColor(px, py, QColor(std::clamp(r, 0, 255), std::clamp(g, 0, 255), std::clamp(b, 0, 255), 255));
                    }
                }
            }
        }

        // Pack only resources used by the schematic.
        std::vector<std::string> ordered_keys(needed_keys.begin(), needed_keys.end());
        if (ordered_keys.empty()) ordered_keys.push_back("minecraft:stone");
        const int tile_count = static_cast<int>(ordered_keys.size());
        int grid_cols = 1;
        while (grid_cols * grid_cols < tile_count) ++grid_cols;
        const int atlas_px = std::max(tileSize, grid_cols * tileSize);

        auto cached = std::make_shared<CachedAtlasData>();
        QImage atlas_img(atlas_px, atlas_px, QImage::Format_RGBA8888);
        atlas_img.fill(Qt::transparent);

        std::unordered_map<std::string, TileRect> uv_map;
        const float inv_cols = 1.0f / static_cast<float>(grid_cols);
        const float eps = 0.0018f * inv_cols;

        for (int i = 0; i < tile_count; ++i) {
            const std::string& key = ordered_keys[static_cast<size_t>(i)];
            const int col = i % grid_cols;
            const int row = i / grid_cols;
            auto it = tiles.find(key);
            QImage tile = (it != tiles.end()) ? it->second : MakeFallbackTile(key).scaled(tileSize, tileSize);
            const int ox = col * tileSize;
            const int oy = row * tileSize;
            if (auto anim = animated.find(key); anim != animated.end())
                cached->animations.push_back({std::move(anim->second), ox, oy, tileSize});
            for (int py = 0; py < tileSize; ++py) {
                std::memcpy(atlas_img.scanLine(oy + py) + ox * 4, tile.constScanLine(py), tileSize * 4);
            }
            // Note: OpenGL texture V=0 is top of QImage scanLine(0), and PushQuad maps v0->top, v1->bottom
            TileRect tr;
            tr.u0 = static_cast<float>(col) * inv_cols + eps;
            tr.u1 = static_cast<float>(col + 1) * inv_cols - eps;
            tr.v0 = static_cast<float>(row) * inv_cols + eps;
            tr.v1 = static_cast<float>(row + 1) * inv_cols - eps;
            uv_map.emplace(key, tr);
        }

        cached->atlas_image = std::move(atlas_img);
        cached->visuals.resize(data->palette.size());
        std::unordered_map<std::string, QString> icons;
        for (size_t i = 1; i < data->palette.size(); ++i) {
            const auto& st = data->palette[i];
            auto& pv = cached->visuals[i];
            pv.shape = ClassifyBlockShape(st, pv.cutout, pv.translucent, pv.is_water);
            pv.culls_neighbors = (pv.shape == BlockShape::FullOpaque);
            pv.facing = ParseFacing(st);
            auto prop_eq = [&](const std::string& k, const std::string& val) {
                auto it = st.props.find(k);
                return it != st.props.end() && it->second == val;
            };
            pv.top_half = prop_eq("half", "top");
            pv.is_open = prop_eq("open", "true");
            pv.is_hanging = prop_eq("hanging", "true");
            pv.vine_mask = 0;
            if (prop_eq("north", "true")) pv.vine_mask |= 0x01;
            if (prop_eq("south", "true")) pv.vine_mask |= 0x02;
            if (prop_eq("east", "true"))  pv.vine_mask |= 0x04;
            if (prop_eq("west", "true"))  pv.vine_mask |= 0x08;
            if (prop_eq("up", "true"))    pv.vine_mask |= 0x10;

            const auto& ft = face_tex[i];
            pv.uv_top = uv_map[ft.top];
            pv.uv_bottom = uv_map[ft.bottom];
            pv.uv_side = uv_map[ft.side];
            pv.uv_front = uv_map[ft.front];
            if (!ft.extra.empty() && uv_map.find(ft.extra) != uv_map.end()) {
                pv.uv_extra = uv_map[ft.extra];
                pv.has_pot_plant = (pv.shape == BlockShape::FlowerPot);
            }
            pv.tint_top = ft.top_tint;
            pv.tint_side = ft.side_tint;
            pv.tint_bottom = ft.bottom_tint;
            pv.tint_extra = ft.extra_tint;

            auto& model = models[i];
            if (!st.IsAir() && !icons.contains(st.name))
                icons.emplace(st.name, IconData(InventoryIcon(resources, reader, st, ft, &model, &tiles)));
            if (model.faces.empty() || !std::all_of(model.faces.begin(), model.faces.end(),
                    [&](const auto& face) { return tiles.contains(face.texture); })) continue;
            for (auto& face : model.faces) {
                const auto& rect = uv_map.at(face.texture);
                for (auto& uv : face.uv) {
                    uv.setX(rect.u0 + (rect.u1 - rect.u0) * std::clamp(uv.x() / 16.f, 0.f, 1.f));
                    uv.setY(rect.v0 + (rect.v1 - rect.v0) * std::clamp(uv.y() / 16.f, 0.f, 1.f));
                }
            }
            pv.culls_neighbors = pv.culls_neighbors && model.cube;
            pv.model = std::move(model);
        }

        // Build crisp ground reference grid around the schematic footprint
        const int half_extent = std::clamp(std::max(data->width, data->length) / 2 + 4, 8, 96);
        const int step = (half_extent > 48) ? 4 : ((half_extent > 24) ? 2 : 1);
        for (int g = -half_extent; g <= half_extent; g += step) {
            const float fg = static_cast<float>(g);
            const float ext = static_cast<float>(half_extent);
            cached->grid_lines.push_back(fg);   cached->grid_lines.push_back(-0.01f); cached->grid_lines.push_back(-ext);
            cached->grid_lines.push_back(fg);   cached->grid_lines.push_back(-0.01f); cached->grid_lines.push_back(ext);
            cached->grid_lines.push_back(-ext); cached->grid_lines.push_back(-0.01f); cached->grid_lines.push_back(fg);
            cached->grid_lines.push_back(ext);  cached->grid_lines.push_back(-0.01f); cached->grid_lines.push_back(fg);
        }

        if (load_generation_.load() != gen) return;

        // Retain the current cutaway when changing only the appearance.
        const uint64_t next_rev = gen * 10000ull + 1ull;
        const int height = previous ? slice : data->height;
        auto payload = BuildMeshFromCached(*data, *cached, height, next_rev);

        QVariantMap meta;
        meta["skippedPacks"] = skipped;
        meta["tileSize"] = tileSize;
        meta["animatedTiles"] = static_cast<int>(cached->animations.size());
        meta["name"] = QString::fromStdString(data->name);
        meta["author"] = QString::fromStdString(data->author);
        meta["format"] = QString::fromStdString(data->format).toUpper();
        meta["width"] = data->width;
        meta["height"] = data->height;
        meta["length"] = data->length;
        meta["totalBlocks"] = data->total_blocks;
        meta["uniqueBlocks"] = static_cast<int>(data->materials.size());

        QVariantList mats;
        mats.reserve(static_cast<int>(data->materials.size()));
        for (const auto& mc : data->materials) {
            QVariantMap row;
            row["blockId"] = QString::fromStdString(mc.block_name);
            row["displayName"] = QString::fromStdString(PrettyBlockDisplayName(mc.block_name));
            row["count"] = mc.count;
            row["icon"] = icons[mc.block_name];
            mats.push_back(std::move(row));
        }

        const float radius = std::max(
            4.0f,
            0.5f * std::sqrt(static_cast<float>(data->width * data->width +
                                                data->height * data->height +
                                                data->length * data->length)));
        CameraState init_cam;
        init_cam.target = QVector3D(0.0f, static_cast<float>(data->height) * 0.42f, 0.0f);
        init_cam.yaw_deg = 38.0f;
        init_cam.pitch_deg = 25.0f;
        init_cam.distance = std::clamp(radius * 2.25f, 6.0f, 320.0f);

        QMetaObject::invokeMethod(this, [this, gen, data, cached, payload, meta, mats, init_cam, radius, height, preserve = bool(previous)]() {
            if (load_generation_.load() != gen) return;
            {
                QMutexLocker lk(&state_mutex_);
                loaded_data_ = data;
                cached_atlas_ = cached;
                payload_ = payload;
                payload_rev_ = payload->revision;
                scene_radius_ = radius;
                default_camera_ = init_cam;
                if (!preserve) camera_ = init_cam;
            }
            if (!cached->animations.empty()) texture_timer_.start(50);
            max_slice_y_ = height;
            schematic_meta_ = meta;
            material_list_ = mats;
            loading_ = false;
            error_text_.clear();
            emit maxSliceYChanged();
            emit loadStateChanged();
            update();
        }, Qt::QueuedConnection);
    });
}

} // namespace blaze::ui
