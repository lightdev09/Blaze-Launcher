#include "ui/mc_asset_provider.h"
#include "core/schematic_resources.h"

#include <QBuffer>
#include <QByteArray>
#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QSet>
#include <miniz.h>

#include <algorithm>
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

    QByteArray ReadEntry(const std::string& entry_path, mz_uint64 max_bytes = 8 * 1024 * 1024) {
        if (!open_) return {};
        const int idx = mz_zip_reader_locate_file(&zip_, entry_path.c_str(), nullptr, 0);
        if (idx < 0) return {};
        mz_zip_archive_file_stat st{};
        if (!mz_zip_reader_file_stat(&zip_, idx, &st) || st.m_uncomp_size == 0 ||
            st.m_uncomp_size > max_bytes) {
            return {};
        }
        QByteArray data(static_cast<int>(st.m_uncomp_size), Qt::Uninitialized);
        if (!mz_zip_reader_extract_to_mem(&zip_, idx, data.data(), static_cast<size_t>(data.size()), 0)) {
            return {};
        }
        return data;
    }

    QImage LoadPng(const std::string& entry_path) {
        QByteArray data = ReadEntry(entry_path);
        if (data.isEmpty()) return {};
        QBuffer buf(&data);
        buf.open(QIODevice::ReadOnly);
        QImageReader reader(&buf, "png");
        QImage img = reader.read();
        return img.isNull() ? QImage{} : img.convertToFormat(QImage::Format_ARGB32);
    }

    mz_uint NumFiles() const {
        return open_ ? mz_zip_reader_get_num_files(const_cast<mz_zip_archive*>(&zip_)) : 0;
    }

    bool EntryName(mz_uint index, std::string& out_name) {
        if (!open_) return false;
        char buf[512];
        const mz_uint len = mz_zip_reader_get_filename(&zip_, index, buf, sizeof(buf));
        if (len == 0) return false;
        out_name.assign(buf, (len > 0 && buf[len - 1] == '\0') ? len - 1 : len);
        return true;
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
    return !s.empty() && s.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_.-") == std::string::npos;
}

QColor ParseHexColor(const QString& hex, const QColor& fallback) {
    if (hex.isEmpty()) return fallback;
    QColor c(hex.startsWith('#') ? hex : ("#" + hex));
    return c.isValid() ? c : fallback;
}

QColor BlendColor(const QColor& a, const QColor& b, double t) {
    t = std::clamp(t, 0.0, 1.0);
    return QColor(
        static_cast<int>(a.red()   + (b.red()   - a.red())   * t),
        static_cast<int>(a.green() + (b.green() - a.green()) * t),
        static_cast<int>(a.blue()  + (b.blue()  - a.blue())  * t),
        255);
}

// Re-skins a vanilla Minecraft grayscale GUI texture (brewing_stand.png / slot) to match
// the active Blaze theme — just like a Dark/Themed Minecraft GUI Resource Pack.
QImage SkinVanillaGuiTexture(const QImage& src,
                             const QColor& panelCol,
                             const QColor& slotCol,
                             const QColor& hiCol,
                             const QColor& loCol,
                             bool isLight,
                             bool isBrewingPanel) {
    if (src.isNull()) return src;
    QImage out = src.convertToFormat(QImage::Format_ARGB32);

    // Derive crisp resource-pack tones from the active Blaze theme palette
    const QColor cPanel      = panelCol;
    const QColor cSlot       = slotCol;
    const QColor cHiEdge     = isLight ? QColor(255, 255, 255) : BlendColor(panelCol, hiCol, 0.65);
    const QColor cCoilBright = isLight ? QColor(255, 255, 255) : QColor(232, 238, 248);
    const QColor cSlotShadow = isLight ? BlendColor(slotCol, loCol, 0.55) : BlendColor(loCol, QColor(4, 6, 10), 0.55);
    const QColor cDarkBevel  = isLight ? BlendColor(panelCol, loCol, 0.60) : BlendColor(panelCol, loCol, 0.78);
    const QColor cSilhouette = isLight ? BlendColor(slotCol, loCol, 0.35) : BlendColor(slotCol, QColor(0, 0, 0), 0.45);
    const QColor cOuterFrame = isLight ? QColor(42, 49, 64) : BlendColor(loCol, QColor(0, 0, 0), 0.70);

    for (int y = 0; y < out.height(); ++y) {
        auto* row = reinterpret_cast<QRgb*>(out.scanLine(y));
        for (int x = 0; x < out.width(); ++x) {
            const QRgb px = row[x];
            const int a = qAlpha(px);
            if (a == 0) continue;

            const int r = qRed(px);
            const int g = qGreen(px);
            const int b = qBlue(px);
            // Leave non-grayscale colored pixels untouched
            if (std::abs(r - g) > 10 || std::abs(g - b) > 10) continue;

            const int lum = (r + g + b) / 3;
            QColor mapped = cPanel;

            if (lum >= 240) {
                // #FFFFFF: coiled fuel pipe stays bright & crisp like Dark GUI packs; panel/slot edges stay subtle
                const bool inFuelCoil = isBrewingPanel && (x >= 34 && x <= 59 && y >= 23 && y <= 46);
                mapped = inFuelCoil ? cCoilBright : cHiEdge;
            } else if (lum >= 180) {
                // #C6C6C6: primary GUI container background
                mapped = cPanel;
            } else if (lum >= 120) {
                // #8B8B8B: sunken slot interior & empty progress tracks
                mapped = cSlot;
            } else if (lum >= 95) {
                // #686868: subtle bottle & blaze powder slot silhouettes
                mapped = cSilhouette;
            } else if (lum >= 70) {
                // #555555: bottom-right container bevel shadow
                mapped = cDarkBevel;
            } else if (lum >= 35) {
                // #373737: slot inner top-left shadow, pipes & silhouette outlines
                mapped = cSlotShadow;
            } else {
                // #000000: crisp 1px outer GUI border
                mapped = cOuterFrame;
            }

            row[x] = qRgba(mapped.red(), mapped.green(), mapped.blue(), a);
        }
    }
    return out;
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

    QColor tint = ParseHexColor(hexStr, QColor(0x38, 0x5D, 0xC6));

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

QImage BuildBrewingGuiAsset(JarTextureReader& jar,
                            const QString& part,
                            bool applyTheme,
                            const QColor& panelCol,
                            const QColor& slotCol,
                            const QColor& hiCol,
                            const QColor& loCol,
                            bool isLight) {
    if (part == QStringLiteral("brewing_bg")) {
        const QImage sheet = LoadTex(jar, "gui/container/brewing_stand");
        if (sheet.isNull() || sheet.width() < 176 || sheet.height() < 166) return {};
        QImage panel(176, 84, QImage::Format_ARGB32);
        panel.fill(Qt::transparent);
        QPainter p(&panel);
        p.setRenderHint(QPainter::SmoothPixmapTransform, false);
        p.drawImage(0, 0, sheet.copy(0, 0, 176, 80));
        p.drawImage(0, 80, sheet.copy(0, 162, 176, 4));
        p.end();
        return applyTheme ? SkinVanillaGuiTexture(panel, panelCol, slotCol, hiCol, loCol, isLight, true) : panel;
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
            QImage sl = sheet.copy(7, 83, 18, 18);
            return applyTheme ? SkinVanillaGuiTexture(sl, panelCol, slotCol, hiCol, loCol, isLight, false) : sl;
        }
        return {};
    }

    if (part == QStringLiteral("anvil_bg")) {
        const QImage sheet = LoadTex(jar, "gui/container/anvil");
        if (sheet.isNull() || sheet.width() < 176 || sheet.height() < 166) return {};
        QImage panel(176, 84, QImage::Format_ARGB32);
        panel.fill(Qt::transparent);
        QPainter p(&panel);
        p.setRenderHint(QPainter::SmoothPixmapTransform, false);
        p.drawImage(0, 0, sheet.copy(0, 0, 176, 80));
        p.drawImage(0, 80, sheet.copy(0, 162, 176, 4));
        p.end();
        return applyTheme ? SkinVanillaGuiTexture(panel, panelCol, slotCol, hiCol, loCol, isLight, false) : panel;
    }

    if (part == QStringLiteral("anvil_error")) {
        QImage sprite = LoadTex(jar, "gui/sprites/container/anvil/error");
        if (!sprite.isNull()) return sprite;
        const QImage sheet = LoadTex(jar, "gui/container/anvil");
        if (!sheet.isNull() && sheet.width() >= 204 && sheet.height() >= 21) {
            return sheet.copy(176, 0, 28, 21);
        }
        return {};
    }

    if (part == QStringLiteral("anvil_field")) {
        QImage sprite = LoadTex(jar, "gui/sprites/container/anvil/text_field");
        if (!sprite.isNull()) {
            return applyTheme ? SkinVanillaGuiTexture(sprite, panelCol, slotCol, hiCol, loCol, isLight, false) : sprite;
        }
        return {};
    }

    return {};
}

QString PrettyNameFromId(const QString& rawId) {
    QString id = rawId;
    const int colon = id.indexOf(':');
    if (colon >= 0) id = id.mid(colon + 1);
    QStringList words = id.split('_', Qt::SkipEmptyParts);
    for (QString& w : words) {
        if (!w.isEmpty()) w[0] = w[0].toUpper();
    }
    return words.join(' ');
}

QImage LoadModItemTexture(const QString& gameDir, const std::string& ns, const std::string& item) {
    if (gameDir.isEmpty() || !IsSafeKey(ns) || !IsSafeKey(item)) return {};
    const QDir modsDir(gameDir + "/mods");
    if (!modsDir.exists()) return {};

    const std::string itemPath = "assets/" + ns + "/textures/item/" + item + ".png";
    const std::string blockPath = "assets/" + ns + "/textures/block/" + item + ".png";
    const auto jars = modsDir.entryInfoList(QStringList() << "*.jar", QDir::Files);
    for (const QFileInfo& fi : jars) {
        JarTextureReader reader;
        if (!reader.Open(std::filesystem::path(fi.absoluteFilePath().toStdWString()))) continue;
        QImage img = reader.LoadPng(itemPath);
        if (img.isNull()) img = reader.LoadPng(blockPath);
        if (!img.isNull()) {
            if (img.height() > img.width() && img.width() > 0) {
                img = img.copy(0, 0, img.width(), img.width());
            }
            return img;
        }
    }
    return {};
}

QString ExtractItemId(const QJsonValue& val) {
    if (val.isString()) return val.toString();
    if (val.isObject()) {
        const auto obj = val.toObject();
        if (obj.contains("item")) return obj["item"].toString();
        if (obj.contains("id")) return obj["id"].toString();
    }
    if (val.isArray() && !val.toArray().isEmpty()) {
        return ExtractItemId(val.toArray().first());
    }
    return {};
}

} // namespace

QImage McAssetProvider::requestImage(const QString& id, QSize* size, const QSize&) {
    const QString kind = id.section('/', 0, 0);

    if (kind == QStringLiteral("moditem")) {
        const QString dirB64 = id.section('/', 1, 1);
        const std::string ns = id.section('/', 2, 2).toStdString();
        const std::string item = id.section('/', 3, 3).toStdString();
        const QString gameDir = QString::fromUtf8(QByteArray::fromBase64(dirB64.toUtf8(), QByteArray::Base64UrlEncoding));
        QImage img = LoadModItemTexture(gameDir, ns, item);
        if (size) *size = img.size();
        return img;
    }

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
        if (!img.isNull() && img.height() > img.width() && img.width() > 0) {
            img = img.copy(0, 0, img.width(), img.width());
        }
    } else if (kind == QStringLiteral("potion")) {
        const QString form = id.section('/', 2, 2);
        const QString hex = id.section('/', 3, 3);
        img = BuildTintedPotion(reader, form, hex);
    } else if (kind == QStringLiteral("gui")) {
        const QString part = id.section('/', 2, 2);
        const QString panelHex = id.section('/', 3, 3);
        const QString slotHex  = id.section('/', 4, 4);
        const QString hiHex    = id.section('/', 5, 5);
        const QString loHex    = id.section('/', 6, 6);
        const QString lightStr = id.section('/', 7, 7);
        const bool applyTheme = !panelHex.isEmpty() && !slotHex.isEmpty();
        const QColor panelCol = ParseHexColor(panelHex, QColor(0x1B, 0x20, 0x2C));
        const QColor slotCol  = ParseHexColor(slotHex,  QColor(0x10, 0x14, 0x1E));
        const QColor hiCol    = ParseHexColor(hiHex,    QColor(0x3B, 0x45, 0x5C));
        const QColor loCol    = ParseHexColor(loHex,    QColor(0x09, 0x0C, 0x12));
        const bool isLight    = (lightStr == QStringLiteral("1") || lightStr == QStringLiteral("true"));
        img = BuildBrewingGuiAsset(reader, part, applyTheme, panelCol, slotCol, hiCol, loCol, isLight);
    }

    if (size) *size = img.size();
    return img;
}

QVariantMap BlazeToolsHelper::scanInstanceBrewing(const QString& gameDir) {
    if (gameDir.isEmpty()) {
        return QVariantMap{
            {QStringLiteral("ingredients"), QVariantList{}},
            {QStringLiteral("recipes"), QVariantList{}}
        };
    }
    if (gameDir == cached_dir_ && !cached_result_.isEmpty()) {
        return cached_result_;
    }

    QVariantList ingredients;
    QVariantList recipes;
    QSet<QString> seenIngredients;

    const QDir modsDir(gameDir + "/mods");
    if (modsDir.exists()) {
        const QString dirB64 = QString::fromLatin1(gameDir.toUtf8().toBase64(QByteArray::Base64UrlEncoding));
        const auto jars = modsDir.entryInfoList(QStringList() << "*.jar", QDir::Files);
        for (const QFileInfo& fi : jars) {
            JarTextureReader reader;
            if (!reader.Open(std::filesystem::path(fi.absoluteFilePath().toStdWString()))) continue;

            // Scan for data/<ns>/recipe(s)/*.json containing brewing recipes
            const mz_uint count = reader.NumFiles();
            for (mz_uint i = 0; i < count; ++i) {
                std::string name;
                if (!reader.EntryName(i, name)) continue;
                if (name.rfind("data/", 0) != 0) continue;
                if (name.size() < 6 || name.compare(name.size() - 5, 5, ".json") != 0) continue;
                if (name.find("/recipe/") == std::string::npos &&
                    name.find("/recipes/") == std::string::npos) {
                    continue;
                }
                if (name.find("brew") == std::string::npos && name.find("potion") == std::string::npos) {
                    continue;
                }

                const QByteArray raw = reader.ReadEntry(name, 256 * 1024);
                if (raw.isEmpty()) continue;
                const QJsonDocument doc = QJsonDocument::fromJson(raw);
                if (!doc.isObject()) continue;
                const QJsonObject obj = doc.object();
                const QString rtype = obj["type"].toString().toLower();
                if (!rtype.contains("brew")) continue;

                QString reagent = ExtractItemId(obj["reagent"]);
                if (reagent.isEmpty()) reagent = ExtractItemId(obj["ingredient"]);
                if (reagent.isEmpty()) continue;

                QString inputPot = obj["input"].toString();
                if (inputPot.isEmpty()) inputPot = obj["base"].toString();
                if (inputPot.isEmpty()) inputPot = QStringLiteral("awkward");
                const int inColon = inputPot.indexOf(':');
                if (inColon >= 0) inputPot = inputPot.mid(inColon + 1);

                QString outputPot = obj["output"].toString();
                if (outputPot.isEmpty()) outputPot = ExtractItemId(obj["result"]);
                if (outputPot.isEmpty()) continue;

                const QString modNs = reagent.contains(':') ? reagent.section(':', 0, 0) : QStringLiteral("minecraft");
                const QString itemId = reagent.contains(':') ? reagent.section(':', 1, 1) : reagent;
                const QString fullKey = modNs + ":" + itemId;

                if (!seenIngredients.contains(fullKey)) {
                    seenIngredients.insert(fullKey);
                    QVariantMap ing;
                    ing[QStringLiteral("id")] = fullKey;
                    ing[QStringLiteral("name")] = PrettyNameFromId(itemId);
                    ing[QStringLiteral("modId")] = modNs;
                    ing[QStringLiteral("group")] = QStringLiteral("modded");
                    ing[QStringLiteral("color")] = QStringLiteral("#B57CFF");
                    ing[QStringLiteral("hint")] = QStringLiteral("Modded (") + modNs + QStringLiteral(") -> ") + PrettyNameFromId(outputPot);
                    ing[QStringLiteral("textureUrl")] = (modNs == QStringLiteral("minecraft"))
                        ? (QStringLiteral("image://mcasset/item/default/") + itemId)
                        : (QStringLiteral("image://mcasset/moditem/") + dirB64 + "/" + modNs + "/" + itemId);
                    ingredients.push_back(ing);
                }

                QVariantMap rec;
                rec[QStringLiteral("ingredientId")] = fullKey;
                rec[QStringLiteral("inputPotion")] = inputPot;
                rec[QStringLiteral("outputName")] = PrettyNameFromId(outputPot);
                rec[QStringLiteral("outputColor")] = QStringLiteral("#B57CFF");
                rec[QStringLiteral("modId")] = modNs;
                recipes.push_back(rec);
            }
        }
    }

    cached_dir_ = gameDir;
    cached_result_ = QVariantMap{
        {QStringLiteral("ingredients"), ingredients},
        {QStringLiteral("recipes"), recipes}
    };
    return cached_result_;
}

} // namespace blaze::ui
