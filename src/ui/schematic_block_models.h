#pragma once

#include "core/schematic_parser.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMatrix4x4>
#include <QVector2D>
#include <QVector3D>
#include <QtMath>
#include <QVariant>
#include "core/schematic_resources.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <unordered_map>

namespace blaze::ui::schematic {

// Positions are block-local. UVs start in Minecraft's 0..16 model space and
// are converted to atlas coordinates once, before the first mesh build.
struct Face {
    std::array<QVector3D, 4> corners;
    std::array<QVector2D, 4> uv;
    QVector3D normal, cull;
    std::string texture;
    bool tinted = false;
};

struct Model {
    std::vector<Face> faces;
    bool cube = false;
};

// Read only the models referenced by this schematic. Keep the archive and
// parsed JSON on the loading thread, never on the render or slice threads.
class BlockModels {
    const core::SchematicResources& resources_;
    std::unordered_map<std::string, QJsonObject> cache_;

    QJsonObject Read(const std::string& path) {
        auto [it, inserted] = cache_.try_emplace(path);
        if (inserted) it->second = resources_.Json(path);
        return it->second;
    }

    static std::string Asset(const std::string& key, const std::string& category) {
        const auto sep = key.find(':');
        const auto ns = sep == std::string::npos ? "minecraft" : key.substr(0, sep);
        return "assets/" + ns + "/" + category + "/" +
               (sep == std::string::npos ? key : key.substr(sep + 1)) + ".json";
    }

    static bool Matches(const QJsonObject& when, const core::SchematicBlockState& state) {
        for (auto it = when.begin(); it != when.end(); ++it) {
            if (it.key() == "OR" || it.key() == "AND") {
                const bool any = it.key() == "OR";
                bool match = !any;
                for (const auto& part : it.value().toArray()) {
                    if (Matches(part.toObject(), state) == any) { match = any; break; }
                }
                if (!match) return false;
            } else {
                auto prop = state.props.find(it.key().toStdString());
                if (prop == state.props.end() ||
                    !it.value().toVariant().toString().split('|').contains(QString::fromStdString(prop->second)))
                    return false;
            }
        }
        return true;
    }

    static QVector3D Point(const QJsonValue& value) {
        const auto a = value.toArray();
        return {float(a.at(0).toDouble()), float(a.at(1).toDouble()), float(a.at(2).toDouble())};
    }

    static QVector3D Normal(const QString& name) {
        if (name == "south") return {0,0,1};
        if (name == "north") return {0,0,-1};
        if (name == "east") return {1,0,0};
        if (name == "west") return {-1,0,0};
        if (name == "up") return {0,1,0};
        if (name == "down") return {0,-1,0};
        return {};
    }

    // Each face is ordered bottom-left to top-left, counterclockwise from outside.
    static QVector3D Right(const QVector3D& n) {
        if (std::abs(n.y()) > .5f) return {1,0,0};
        return QVector3D::crossProduct({0,1,0}, n);
    }

    static bool Element(Model& model, const QJsonObject& el, const QJsonObject& textures,
                        const QMatrix4x4& variant, bool lock) {
        const auto lo = Point(el["from"]), hi = Point(el["to"]);
        const auto size = hi - lo;
        auto transform = variant;
        const auto rotation = el["rotation"].toObject();
        if (!rotation.isEmpty()) {
            const auto origin = Point(rotation["origin"]);
            const auto axis = rotation["axis"].toString();
            const float angle = float(rotation["angle"].toDouble());
            transform.translate(origin);
            transform.rotate(angle, axis == "x", axis == "y", axis == "z");
            if (rotation["rescale"].toBool()) {
                const float scale = 1.f / std::cos(qDegreesToRadians(angle));
                transform.scale(axis == "x" ? 1.f : scale, axis == "y" ? 1.f : scale, axis == "z" ? 1.f : scale);
            }
            transform.translate(-origin);
        }
        const auto faces = el["faces"].toObject();
        for (auto it = faces.begin(); it != faces.end(); ++it) {
            const auto spec = it.value().toObject();
            auto key = spec["texture"].toString();
            for (int depth = 0; key.startsWith('#') && depth < 16; ++depth) {
                const auto ref = textures.value(key.mid(1));
                key = ref.isObject() ? ref.toObject()["sprite"].toString() : ref.toString();
            }
            if (key.isEmpty() || key.startsWith('#')) return false;
            const QString ns = key.contains(':') ? key.section(':', 0, 0) : QStringLiteral("minecraft");
            const auto sprite = key.section(':', -1);
            Face face;
            face.texture = (ns + ":" + (sprite.startsWith("block/") ? sprite.mid(6) : "@" + sprite)).toStdString();
            face.tinted = spec.contains("tintindex");
            const auto normal = Normal(it.key());
            if (normal.isNull()) return false;
            face.normal = transform.mapVector(normal).normalized();
            face.cull = variant.mapVector(Normal(spec["cullface"].toString()));
            const auto right = Right(normal), up = QVector3D::crossProduct(normal, right);
            const auto center = (lo + hi + size * normal) * .5f;
            const auto dx = size * right * .5f, dy = size * up * .5f;
            face.corners = {center-dx-dy, center+dx-dy, center+dx+dy, center-dx+dy};
            const auto rect = spec["uv"].toArray();
            const auto r = lock ? Right(variant.mapVector(normal)) : right;
            const auto u = lock ? QVector3D::crossProduct(variant.mapVector(normal), r) : up;
            const int turns = (spec["rotation"].toInt() / 90 % 4 + 4) % 4;
            const QVector3D pivot(8,8,8);
            for (int i = 0; i < 4; ++i) {
                const int corner = (i + 4 - turns) % 4;
                auto offset = face.corners[corner] - pivot;
                if (rect.size() == 4) {
                    const float x = float(rect.at(corner == 1 || corner == 2 ? 2 : 0).toDouble());
                    const float y = float(rect.at(corner < 2 ? 3 : 1).toDouble());
                    offset = right * (x - 8) + up * (8 - y);
                }
                // UV lock rotates the original texture rectangle into the
                // destination face basis, preserving crops and mirrored faces.
                if (lock) offset = variant.mapVector(offset);
                face.uv[i] = {8 + QVector3D::dotProduct(offset, r),
                              8 - QVector3D::dotProduct(offset, u)};
            }
            for (auto& p : face.corners) p = transform.map(p) / 16.f;
            model.faces.push_back(std::move(face));
        }
        return true;
    }

    bool Append(Model& result, const QJsonValue& choice) {
        // Use a stable representative for randomly weighted model variants.
        const auto apply = choice.isArray() ? choice.toArray().at(0).toObject() : choice.toObject();
        auto name = apply["model"].toString();
        QJsonObject textures;
        QJsonArray elements;
        for (int depth = 0; !name.isEmpty() && depth < 16; ++depth) {
            const auto json = Read(Asset(name.toStdString(), "models"));
            const auto refs = json["textures"].toObject();
            for (auto it = refs.begin(); it != refs.end(); ++it)
                if (!textures.contains(it.key())) textures.insert(it.key(), it.value());
            if (elements.isEmpty()) elements = json["elements"].toArray();
            name = json["parent"].toString();
        }
        if (elements.isEmpty()) return false;
        QMatrix4x4 transform;
        transform.translate(8,8,8);
        transform.rotate(-apply["y"].toInt(), 0,1,0);
        transform.rotate(-apply["x"].toInt(), 1,0,0);
        transform.translate(-8,-8,-8);
        const auto only = elements.at(0).toObject();
        result.cube = result.faces.empty() && elements.size() == 1 &&
                      Point(only["from"]).isNull() && Point(only["to"]) == QVector3D(16,16,16) &&
                      !only.contains("rotation") && only["faces"].toObject().size() == 6;
        for (const auto& el : elements)
            if (!Element(result, el.toObject(), textures, transform, apply["uvlock"].toBool())) return false;
        return true;
    }

public:
    explicit BlockModels(const core::SchematicResources& resources) : resources_(resources) {}

    Model Inventory(const std::string& id, std::string* sprite = nullptr) {
        auto item = Read(Asset(id, "items"))["model"].toObject();
        if (!item["model"].isString()) {
            const auto split = id.find(':');
            const auto path = split == std::string::npos ? "minecraft:item/" + id
                : id.substr(0, split + 1) + "item/" + id.substr(split + 1);
            item = QJsonObject{{"model", QString::fromStdString(path)}};
        }
        // Flat items can reference another block's texture, e.g. glass panes.
        const auto json = Read(Asset(item["model"].toString().toStdString(), "models"));
        const auto layer = json["textures"].toObject()["layer0"].toString().toStdString();
        if (sprite && !layer.empty() && layer.front() != '#') {
            const auto split = layer.find(':');
            *sprite = split == std::string::npos ? "minecraft:@" + layer
                : layer.substr(0, split + 1) + "@" + layer.substr(split + 1);
            return {};
        }
        Model result;
        if (!Append(result, item)) return {};
        return result;
    }

    Model Resolve(const core::SchematicBlockState& state) {
        if (state.IsAir()) return {};
        auto id = state.name.starts_with("minecraft:") ? state.name.substr(10) : state.name;
        // These use the viewer's biome composite or fluid rendering path.
        if (id == "grass_block" || id == "water" || id == "lava") return {};
        auto block = Read(Asset(state.name, "blockstates"));
        if (block.isEmpty() && (id == "chain" || id == "iron_chain"))
            block = Read(id == "chain" ? "assets/minecraft/blockstates/iron_chain.json"
                                       : "assets/minecraft/blockstates/chain.json");
        Model result;
        const auto variants = block["variants"].toObject();
        for (auto it = variants.begin(); it != variants.end(); ++it) {
            QJsonObject when;
            for (const auto& condition : it.key().split(',', Qt::SkipEmptyParts))
                when.insert(condition.section('=', 0, 0), condition.section('=', 1));
            if (Matches(when, state) ||
                ((id == "chain" || id == "iron_chain") && !state.props.contains("axis") && it.key() == "axis=y")) {
                if (!Append(result, it.value())) return {};
                return result;
            }
        }
        for (const auto& entry : block["multipart"].toArray()) {
            const auto part = entry.toObject();
            if (Matches(part["when"].toObject(), state) && !Append(result, part["apply"])) return {};
        }
        return result;
    }
};
} // namespace blaze::ui::schematic
