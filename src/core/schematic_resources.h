#pragma once

#include <QImage>
#include <QJsonObject>
#include <QStringList>
#include <QVariantMap>
#include <filesystem>
#include <memory>
#include <vector>

namespace blaze::core {

std::filesystem::path FindMinecraftClientJar(const std::string& mc_version);

struct ResourcePacks {
    QStringList installed;
    QStringList active; // Highest priority first, as in the preview picker.
    static ResourcePacks Scan(const QString& gameDir);
};

struct TextureAnimation {
    QImage strip;
    QList<int> frames;
    QList<int> endTicks;
    int FrameAt(qint64 tick) const;
    QImage Image(int frame, int size) const;
};

// A load owns its sources. No extraction to disk or changes to the game profile.
class SchematicResources {
public:
    static QVariantMap DescribePack(const QString& path);
    bool Add(const QString& path, bool pack = false);
    QJsonObject Json(const std::string& path) const;
    QImage Texture(const std::string& key, int limit, TextureAnimation* animation = nullptr) const;
private:
    struct Source;
    std::vector<std::shared_ptr<Source>> sources_;
};
} // namespace blaze::core
