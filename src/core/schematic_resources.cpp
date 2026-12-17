#include "core/schematic_resources.h"
#include "core/paths.h"

#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <miniz.h>
#include <algorithm>

namespace blaze::core {

std::filesystem::path FindMinecraftClientJar(const std::string& mc_version) {
    std::error_code ec;
    const auto vdir = blaze::paths::VersionsDir();
    if (mc_version == ".." || mc_version.find_first_of("/\\:") != std::string::npos) return {};
    if (!mc_version.empty()) {
        const auto exact = vdir / mc_version / (mc_version + ".jar");
        if (std::filesystem::exists(exact, ec)) return exact;
    }
    if (std::filesystem::exists(vdir, ec) && std::filesystem::is_directory(vdir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(vdir, ec)) {
            if (!entry.is_directory(ec)) continue;
            const auto candidate = entry.path() / (entry.path().filename().string() + ".jar");
            if (std::filesystem::exists(candidate, ec)) return candidate;
        }
    }
    return {};
}

ResourcePacks ResourcePacks::Scan(const QString& gameDir) {
    ResourcePacks result;
    if (gameDir.isEmpty()) return result;
    const QDir root(gameDir + "/resourcepacks");
    for (const auto& file : root.entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot, QDir::Name | QDir::IgnoreCase)) {
        if (file.isDir() ? QFile::exists(file.filePath() + "/pack.mcmeta")
                         : file.suffix().compare("zip", Qt::CaseInsensitive) == 0)
            result.installed.append(file.fileName());
    }
    QFile options(gameDir + "/options.txt");
    if (!options.open(QIODevice::ReadOnly)) return result;
    while (!options.atEnd()) {
        const auto line = options.readLine();
        if (!line.startsWith("resourcePacks:")) continue;
        // options.txt stores packs from lowest to highest priority.
        for (const auto& value : QJsonDocument::fromJson(line.mid(14)).array()) {
            auto name = value.toString();
            if (name.startsWith("file/")) name.remove(0, 5);
            if (result.installed.contains(name) && !result.active.contains(name))
                result.active.prepend(name);
        }
        break;
    }
    return result;
}

struct SchematicResources::Source {
    QString folder;
    QFile file;
    mz_zip_archive zip{};
    bool open = false;
    ~Source() { if (open) mz_zip_reader_end(&zip); }

    QByteArray Read(const std::string& path, int limit) {
        if (!folder.isEmpty()) {
            QFile input(folder + "/" + QString::fromStdString(path));
            if (!input.open(QIODevice::ReadOnly) || input.size() > limit) return {};
            return input.read(limit);
        }
        const int index = mz_zip_reader_locate_file(&zip, path.c_str(), nullptr, 0);
        mz_zip_archive_file_stat stat{};
        if (index < 0 || !mz_zip_reader_file_stat(&zip, index, &stat) ||
            !stat.m_uncomp_size || stat.m_uncomp_size > static_cast<mz_uint64>(limit)) return {};
        QByteArray data(static_cast<int>(stat.m_uncomp_size), Qt::Uninitialized);
        if (!mz_zip_reader_extract_to_mem(&zip, index, data.data(), data.size(), 0)) return {};
        return data;
    }
};

bool SchematicResources::Add(const QString& path, bool pack) {
    if (path.isEmpty()) return false;
    auto source = std::make_shared<Source>();
    if (QFileInfo(path).isDir()) {
        source->folder = path;
    } else {
        // QFile handles Unicode filenames, including Minecraft color codes.
        source->file.setFileName(path);
        if (!source->file.open(QIODevice::ReadOnly)) return false;
        source->zip.m_pIO_opaque = &source->file;
        source->zip.m_pRead = [](void* opaque, mz_uint64 offset, void* buf, size_t size) -> size_t {
            auto& file = *static_cast<QFile*>(opaque);
            if (!file.seek(offset)) return 0;
            auto n = file.read(static_cast<char*>(buf), size);
            return n > 0 ? static_cast<size_t>(n) : 0;
        };
        source->open = mz_zip_reader_init(&source->zip, source->file.size(), 0);
        if (!source->open) return false;
    }
    if (pack && source->Read("pack.mcmeta", 1024 * 1024).isEmpty()) return false;
    sources_.push_back(std::move(source));
    return true;
}

// Pack descriptions may be literal text, a component, or an array of components.
static void AppendDescription(QString& text, const QJsonValue& value, int depth = 0) {
    if (depth > 16 || text.size() >= 512) return;
    if (value.isString()) {
        text += value.toString().left(512 - text.size());
    } else if (value.isArray()) {
        for (const auto& part : value.toArray()) {
            AppendDescription(text, part, depth + 1);
            if (text.size() >= 512) break;
        }
    } else if (value.isObject()) {
        const auto obj = value.toObject();
        AppendDescription(text, obj.contains("text") ? obj["text"] : obj["fallback"], depth + 1);
        AppendDescription(text, obj["extra"], depth + 1);
    }
}

QVariantMap SchematicResources::DescribePack(const QString& path) {
    SchematicResources pack;
    if (!pack.Add(path)) return {};
    auto& source = *pack.sources_.front();
    const auto metadata = QJsonDocument::fromJson(source.Read("pack.mcmeta", 1024 * 1024)).object();
    QString description;
    AppendDescription(description, metadata["pack"].toObject()["description"]);
    static const QRegularExpression formatting(QStringLiteral("\u00a7[0-9a-fk-orx]"),
                                               QRegularExpression::CaseInsensitiveOption);
    QVariantMap result{{"description", description.remove(formatting).simplified()}};
    auto bytes = source.Read("pack.png", 4 * 1024 * 1024);
    if (bytes.isEmpty()) return result;
    QBuffer input(&bytes);
    input.open(QIODevice::ReadOnly);
    QImageReader reader(&input, "png");
    const auto size = reader.size();
    if (size.isEmpty() || qint64(size.width()) * size.height() > 4194304) return result;
    const auto image = reader.read();
    if (image.isNull()) return result;
    QBuffer thumbnail;
    thumbnail.open(QIODevice::WriteOnly);
    if (image.scaled(96, 96, Qt::KeepAspectRatio, Qt::FastTransformation).save(&thumbnail, "PNG"))
        result["icon"] = "data:image/png;base64," + QString::fromLatin1(thumbnail.data().toBase64());
    return result;
}

static bool ValidPath(const std::string& path) {
    // Resource names originate in schematic and pack JSON, even for loose folders.
    return path.starts_with("assets/") && path.size() < 1024 &&
           path.find("..") == std::string::npos &&
           path.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_-./") == std::string::npos;
}

QJsonObject SchematicResources::Json(const std::string& path) const {
    if (!ValidPath(path)) return {};
    for (auto& source : sources_) {
        const auto bytes = source->Read(path, 4 * 1024 * 1024);
        if (bytes.isEmpty()) continue;
        auto doc = QJsonDocument::fromJson(bytes);
        if (doc.isObject()) return doc.object();
    }
    return {};
}

int TextureAnimation::FrameAt(qint64 tick) const {
    if (frames.isEmpty()) return 0;
    auto it = std::upper_bound(endTicks.cbegin(), endTicks.cend(), tick % endTicks.last());
    return frames.at(it - endTicks.cbegin());
}

QImage TextureAnimation::Image(int frame, int size) const {
    const auto side = strip.width();
    return strip.copy(0, frame * side, side, side).scaled(size, size);
}

static TextureAnimation ReadStrip(const QImage& image, const QJsonObject& meta) {
    TextureAnimation animation;
    const int count = image.height() / image.width();
    if (count < 2 || count > 4096 || !meta["animation"].isObject()) return animation;
    const auto spec = meta["animation"].toObject();
    const auto frames = spec["frames"].toArray();
    const int duration = spec["frametime"].toInt(1);
    int ticks = 0;
    for (int i = 0; i < (frames.isEmpty() ? count : std::min(4096, int(frames.size()))); ++i) {
        const auto part = frames.at(i);
        const int frame = frames.isEmpty() ? i : part.toInt(part.toObject()["index"].toInt(-1));
        if (frame < 0 || frame >= count) continue;
        ticks += std::clamp(part.toObject()["time"].toInt(duration), 1, 100000);
        animation.frames.append(frame);
        animation.endTicks.append(ticks);
    }
    if (!animation.frames.isEmpty()) animation.strip = image.convertToFormat(QImage::Format_RGBA8888);
    return animation;
}

QImage SchematicResources::Texture(const std::string& key, int limit, TextureAnimation* animation) const {
    auto split = key.find(':');
    if (split == std::string::npos) return {};
    const auto root = "assets/" + key.substr(0, split) + "/textures/";
    const auto name = key.substr(split + 1);
    const bool direct = name.starts_with('@');
    for (const auto* category : {"block/", "item/"}) {
        const auto path = root + (direct ? name.substr(1) : category + name) + ".png";
        if (!ValidPath(path)) return {};
        for (auto& source : sources_) {
            auto bytes = source->Read(path, 32 * 1024 * 1024);
            if (bytes.isEmpty()) continue;
            QBuffer buffer(&bytes);
            buffer.open(QIODevice::ReadOnly);
            QImageReader reader(&buffer, "png");
            const auto size = reader.size();
            if (!size.isValid() || qint64(size.width()) * size.height() > 16777216) continue;
            auto image = reader.read();
            if (image.isNull()) continue;
            const bool sprite = name.starts_with("@item/");
            if (image.height() > image.width()) {
                const auto meta = QJsonDocument::fromJson(source->Read(path + ".mcmeta", 1024 * 1024)).object();
                auto anim = ReadStrip(image, meta);
                if (!anim.frames.isEmpty()) {
                    auto first = anim.Image(anim.FrameAt(0), std::min(limit, image.width()));
                    if (animation && anim.frames.size() > 1) *animation = std::move(anim);
                    return first;
                }
                if (!sprite) image = image.copy(0, 0, image.width(), image.width());
            }
            // Standalone inventory sprites need not be square atlas tiles.
            if (sprite) {
                if (image.width() > limit || image.height() > limit)
                    image = image.scaled(limit, limit, Qt::KeepAspectRatio, Qt::FastTransformation);
                return image.convertToFormat(QImage::Format_RGBA8888);
            }
            const int side = std::min(limit, image.width());
            return image.scaled(side, side, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                        .convertToFormat(QImage::Format_RGBA8888);
        }
        if (direct) break;
    }
    return {};
}

} // namespace blaze::core
