#pragma once

#include <QImage>
#include <QQuickImageProvider>
#include <QSize>
#include <QString>

namespace blaze::ui {

// Serves authentic Minecraft item textures, tinted potions, and Brewing Stand GUI sprites
// directly from the user's installed Minecraft client JAR (no disk extraction).
//
// Supported image://mcasset/<route> paths:
//   item/<version>/<item_id>                      - textures/item/<id>.png (or textures/block/<id>.png)
//   potion/<version>/<form>/<rrggbb>              - tinted potion_overlay + potion/splash_potion/lingering_potion
//   gui/<version>/brewing_bg                      - real 176x84 Minecraft Brewing Stand top container panel
//   gui/<version>/brewing_bubbles                 - real 12x29 bubbles sprite
//   gui/<version>/brewing_progress                - real 9x28 downward brew arrow sprite
//   gui/<version>/brewing_fuel                    - real 18x4 blaze fuel bar sprite
//   gui/<version>/slot                            - real 18x18 vanilla inventory slot
class McAssetProvider final : public QQuickImageProvider {
public:
    McAssetProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override;
};

} // namespace blaze::ui
