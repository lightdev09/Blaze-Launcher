#include "ui/mc_asset_provider.h"
#include "core/schematic_resources.h"

#include <QBuffer>
#include <QColor>
#include <QFile>
#include <QImageReader>
#include <QPainter>
#include <miniz.h>

#include <filesystem>
#include <string>

namespace blaze::ui {

namespace {

class JarTextureReader {
public:
    ~JarTextureReader() { Close(); }

    bool Open(const std::filesystem::path& jar_path) {
        if (jar_path == opened_path_ && open_) return true;
        Close();
        file_.setFileName(QString::fromStdWString(jar_path.wstring()));
        if (!file_.open(QIODevice::ReadOnly)) return false;
        zip_.m_pIO_opaque = &file_;
        zip_.m_pRead = [](void* opaque, mz_uint64 offset, void* buf, size_t size) -> size_t {
            auto& f = *static_cast<QFile*>(opaque);
            if (!f.seek(static_cast<qint64>(offset))) return 0;
            const qint64 n = f.read(static_cast<char*>(buf), static_cast<qint64>(size));
            return n > 0 ? static_cast<size_t>(n) : 0;
        };
        open_ = mz_zip_reader_init(&zip_, static_cast<mz_uint64>(file_.size()), 0) != 0;
        if (!open_) {
            file_.close();
            return false;
        }
        opened_path_ = jar_path;
        return true;
    }

    QImage LoadPng(const std::string& entry_path) {
        if (!open_) return {};
        const int idx = mz_zip_reader_locate_file(&zip_, entry_path.c_str(), nullptr, 0);
        if (idx < 0) return {};
        mz_zip_archive_file_stat st{};
        if (!mz_zip_reader_file_stat(&zip_, idx, &st) || st.m_uncomp_size == 0 ||
            st.m_uncomp_size > 8 * 1024 * 1024) {
            return {};
        }
        QByteArray data(static_cast<int>(st.m_uncomp_size), Qt::Uninitialized);
        if (!mz_zip_reader_extract_to_mem(&zip_, idx, data.data(), static_cast<size_t>(data.size()), 0)) {
            return {};
        }
        QBuffer buf(&data);
        buf.open(QIODevice::ReadOnly);
        QImageReader reader(&buf, "png");
        QImage img = reader.read();
        return img.isNull() ? QImage{} : img.convertToFormat(QImage::Format_ARGB32);
    }

private:
    void Close() {
        if (open_) {
            mz_zip_reader_end(&zip_);
            open_ = false;
        }
        if (file_.isOpen()) file_.close();
        opened_path_.clear();
    }

    std::filesystem::path opened_path_;
    QFile file_;
    mz_zip_archive zip_{};
    bool open_ = false;
};

bool IsSafeToken(const QString& s) {
    return !s.isEmpty() && !s.contains("..") && !s.contains('\\') && !s.contains(':');
}

bool IsSafeKey(const std::string& s) {
    return !s.empty() && s.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_") == std::string::npos;
}

QImage LoadTex(JarTextureReader& jar, const std::string& rel_path) {
    return jar.LoadPng("assets/minecraft/textures/" + rel_path + ".png");
}

QImage BuildTintedPotion(JarTextureReader& jar, const QString& form, const QString& hexStr) {
    if (form == QStringLiteral("bottle")) {
        return LoadTex(jar, "item/glass_bottle");
    }

    std::string bottleKey = "item/potion";
    if (form == QStringLiteral("splash")) bottleKey = "item/splash_potion";
    else if (form == QStringLiteral("lingering")) bottleKey = "item/lingering_potion";

    QImage bottle = LoadTex(jar, bottleKey);
    if (bottle.isNull()) return {};

    QImage overlay = LoadTex(jar, "item/potion_overlay");
    if (overlay.isNull()) return bottle;

    QColor tint(hexStr.startsWith('#') ? hexStr : ("#" + hexStr));
    if (!tint.isValid()) tint = QColor(0x38, 0x5D, 0xC6);

    // Minecraft vanilla potion model: layer0 = tinted item/potion_overlay, layer1 = item/potion (or splash/lingering)
    QImage tinted = overlay.copy();
    const int tr = tint.red();
    const int tg = tint.green();
    const int tb = tint.blue();
    for (int y = 0; y < tinted.height(); ++y) {
        auto* row = reinterpret_cast<QRgb*>(tinted.scanLine(y));
        for (int x = 0; x < tinted.width(); ++x) {
            const QRgb px = row[x];
            const int a = qAlpha(px);
            if (a == 0) continue;
            row[x] = qRgba((qRed(px) * tr) / 255, (qGreen(px) * tg) / 255, (qBlue(px) * tb) / 255, a);
        }
    }

    QImage composed(bottle.size(), QImage::Format_ARGB32);
    composed.fill(Qt::transparent);
    QPainter p(&composed);
    p.setRenderHint(QPainter::SmoothPixmapTransform, false);
    p.drawImage(0, 0, tinted.size() == bottle.size()
                          ? tinted
                          : tinted.scaled(bottle.size(), Qt::IgnoreAspectRatio, Qt::FastTransformation));
    p.drawImage(0, 0, bottle);
    p.end();
    return composed;
}

QImage BuildBrewingGuiAsset(JarTextureReader& jar, const QString& part) {
    if (part == QStringLiteral("brewing_bg")) {
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (sheet.isNull() || sheet.width() < 176 || sheet.height() < 166) return {};
        // Authentic top Brewing Stand panel (y=0..79) + bottom 4px vanilla beveled border (y=162..165)
        QImage panel(176, 84, QImage::Format_ARGB32);
        panel.fill(Qt::transparent);
        QPainter p(&panel);
        p.setRenderHint(QPainter::SmoothPixmapTransform, false);
        p.drawImage(0, 0, sheet.copy(0, 0, 176, 80));
        p.drawImage(0, 80, sheet.copy(0, 162, 176, 4));
        p.end();
        return panel;
    }

    if (part == QStringLiteral("brewing_bubbles")) {
        QImage sprite = LoadTex(jar, "gui/sprites/container/brewing_stand/bubbles");
        if (!sprite.isNull()) return sprite;
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (!sheet.isNull() && sheet.width() >= 197 && sheet.height() >= 29) {
            return sheet.copy(185, 0, 12, 29);
        }
        return {};
    }

    if (part == QStringLiteral("brewing_progress")) {
        QImage sprite = LoadTex(jar, "gui/sprites/container/brewing_stand/brew_progress");
        if (!sprite.isNull()) return sprite;
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (!sheet.isNull() && sheet.width() >= 185 && sheet.height() >= 28) {
            return sheet.copy(176, 0, 9, 28);
        }
        return {};
    }

    if (part == QStringLiteral("brewing_fuel")) {
        QImage sprite = LoadTex(jar, "gui/sprites/container/brewing_stand/fuel_length");
        if (!sprite.isNull()) return sprite;
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (!sheet.isNull() && sheet.width() >= 194 && sheet.height() >= 33) {
            return sheet.copy(176, 29, 18, 4);
        }
        return {};
    }

    if (part == QStringLiteral("slot")) {
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (!sheet.isNull() && sheet.width() >= 25 && sheet.height() >= 101) {
            return sheet.copy(7, 83, 18, 18);
        }
        return {};
    }

    return {};
}

} // namespace

QImage McAssetProvider::requestImage(const QString& id, QSize* size, const QSize&) {
    const QString kind = id.section('/', 0, 0);
    const QString version = id.section('/', 1, 1);
    if (!version.isEmpty() && !IsSafeToken(version)) return {};

    const std::string verStr = (version.isEmpty() || version == QStringLiteral("default"))
                                   ? std::string()
                                   : version.toStdString();
    const auto jar_path = core::FindMinecraftClientJar(verStr);
    if (jar_path.empty()) return {};

    thread_local JarTextureReader reader;
    if (!reader.Open(jar_path)) return {};

    QImage img;
    if (kind == QStringLiteral("item")) {
        const std::string name = id.section('/', 2, 2).toStdString();
        if (!IsSafeKey(name)) return {};
        img = LoadTex(reader, "item/" + name);
        if (img.isNull()) {
            img = LoadTex(reader, "block/" + name);
        }
        // If an item texture is a vertical animation strip (e.g. compass/clock/prismarine), crop frame 0
        if (!img.isNull() && img.height() > img.width() && img.width() > 0) {
            img = img.copy(0, 0, img.width(), img.width());
        }
    } else if (kind == QStringLiteral("potion")) {
        const QString form = id.section('/', 2, 2);
        const QString hex = id.section('/', 3, 3);
        img = BuildTintedPotion(reader, form, hex);
    } else if (kind == QStringLiteral("gui")) {
        const QString part = id.section('/', 2, 2);
        img = BuildBrewingGuiAsset(reader, part);
    }

    if (size) *size = img.size();
    return img;
}

} // namespace blaze::ui
