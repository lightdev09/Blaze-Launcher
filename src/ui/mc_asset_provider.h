#pragma once

#include <QImage>
#include <QObject>
#include <QQuickImageProvider>
#include <QSize>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

namespace blaze::ui {

// Serves authentic Minecraft item textures, tinted potions, modded item textures,
// and dynamically theme-matched Brewing Stand GUI sprites directly from the installed
// Minecraft client JAR (and active instance mod JARs), with zero disk extraction.
//
// Supported image://mcasset/<route> paths:
//   item/<version>/<item_id>                                                - vanilla item/block texture
//   moditem/<gameDirB64>/<namespace>/<item_id>                              - modded item texture from mods/*.jar
//   potion/<version>/<form>/<rrggbb>                                        - tinted vanilla potion/splash/lingering
//   gui/<version>/brewing_bg/<panelHex>/<slotHex>/<hiHex>/<loHex>/<light>   - theme-skinned 176x84 Brewing Stand GUI
//   gui/<version>/slot/<panelHex>/<slotHex>/<hiHex>/<loHex>/<light>         - theme-skinned 18x18 inventory slot
//   gui/<version>/brewing_bubbles                                           - real 12x29 bubbles sprite
//   gui/<version>/brewing_progress                                          - real 9x28 brew arrow sprite
//   gui/<version>/brewing_fuel                                              - real 18x4 blaze fuel bar sprite
class McAssetProvider final : public QQuickImageProvider {
public:
    McAssetProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override;
};

// Lightweight standalone helper exposed to QML as `blazeTools` for scanning modded
// brewing ingredients/recipes from the active instance without touching BlazeBackend.
class BlazeToolsHelper final : public QObject {
    Q_OBJECT
public:
    explicit BlazeToolsHelper(QObject* parent = nullptr) : QObject(parent) {}

    // Scans <gameDir>/mods/*.jar for modded brewing recipes and returns:
    //   { ingredients: [ { id, name, modId, group, color, hint, textureUrl } ],
    //     recipes:     [ { ingredientId, inputPotion, outputName, outputColor, modId } ] }
    Q_INVOKABLE QVariantMap scanInstanceBrewing(const QString& gameDir);

private:
    QString cached_dir_;
    QVariantMap cached_result_;
};

} // namespace blaze::ui
