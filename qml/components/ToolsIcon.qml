import QtQuick

// Dedicated pixel-art icon component for Blaze Bar Tools (kept separate from MaterialIcon.qml).
Item {
    id: root
    required property string kind
    property color ink: blaze.themeTextPrimary
    property color liquidColor: "#385DC6"
    property string bottleForm: "normal" // "normal" | "splash" | "lingering"

    implicitWidth: 20
    implicitHeight: 20

    Canvas {
        anchors.fill: parent
        property string k: root.kind
        property color cInk: root.ink
        property color cLiq: root.liquidColor
        property string form: root.bottleForm

        onKChanged: requestPaint()
        onCInkChanged: requestPaint()
        onCLiqChanged: requestPaint()
        onFormChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.scale(width / 20, height / 20)

            function px(x, y, w, h, fill) {
                ctx.fillStyle = fill
                ctx.fillRect(x, y, w, h)
            }

            if (k === "coords") {
                // Compass / coordinate crosshair
                px(9, 1, 2, 4, cInk)
                px(9, 15, 2, 4, cInk)
                px(1, 9, 4, 2, cInk)
                px(15, 9, 4, 2, cInk)
                px(6, 4, 8, 2, cInk)
                px(6, 14, 8, 2, cInk)
                px(4, 6, 2, 8, cInk)
                px(14, 6, 2, 8, cInk)
                px(8, 8, 4, 4, blaze.accentBright)
            } else if (k === "overworld") {
                // Grass block voxel icon
                px(3, 3, 14, 14, "#1A1F2B")
                px(4, 4, 12, 4, "#59A83B")
                px(4, 8, 3, 2, "#59A83B")
                px(11, 8, 5, 1, "#59A83B")
                px(4, 10, 12, 6, "#855A3B")
                px(7, 8, 4, 2, "#855A3B")
                px(6, 12, 2, 2, "#6E482D")
                px(12, 11, 2, 2, "#6E482D")
            } else if (k === "nether") {
                // Obsidian frame + glowing Nether portal core
                px(3, 2, 14, 16, "#2A1B3D")
                px(4, 3, 12, 14, "#150D21")
                px(6, 4, 8, 12, "#8B2EE5")
                px(7, 5, 6, 10, "#B35CFF")
                px(8, 7, 2, 5, "#DFB8FF")
                px(11, 9, 2, 4, "#DFB8FF")
            } else if (k === "swap") {
                // Bidirectional swap arrows
                px(4, 6, 10, 2, cInk)
                px(12, 4, 2, 2, cInk)
                px(14, 6, 2, 2, cInk)
                px(12, 8, 2, 2, cInk)
                px(6, 12, 10, 2, cInk)
                px(6, 10, 2, 2, cInk)
                px(4, 12, 2, 2, cInk)
                px(6, 14, 2, 2, cInk)
            } else if (k === "potion") {
                // Minecraft-style pixel potion bottle with dynamic liquid tint
                var glass = "#DCE8F7"
                var shade = "#8CA2BD"
                var cork = "#9C6B3B"
                if (form === "lingering") {
                    // Wide flask neck + rounded wide body
                    px(7, 2, 6, 2, cork)
                    px(6, 4, 8, 2, glass)
                    px(8, 6, 4, 2, glass)
                    px(4, 8, 12, 2, glass)
                    px(3, 10, 14, 6, glass)
                    px(5, 16, 10, 2, glass)
                    px(4, 10, 12, 5, cLiq)
                    px(6, 15, 8, 2, cLiq)
                    px(5, 11, 2, 3, "#FFFFFF")
                } else if (form === "splash") {
                    // Bulbous splash flask with flared neck
                    px(8, 2, 4, 2, cork)
                    px(6, 4, 8, 2, glass)
                    px(8, 6, 4, 2, glass)
                    px(4, 8, 12, 7, glass)
                    px(6, 15, 8, 3, glass)
                    px(5, 10, 10, 5, cLiq)
                    px(7, 15, 6, 2, cLiq)
                    px(6, 10, 2, 3, "#FFFFFF")
                } else {
                    // Classic bottle
                    px(8, 2, 4, 2, cork)
                    px(7, 4, 6, 2, glass)
                    px(8, 6, 4, 2, glass)
                    px(5, 8, 10, 9, glass)
                    px(6, 17, 8, 1, shade)
                    px(6, 10, 8, 6, cLiq)
                    px(7, 11, 2, 3, "#FFFFFF")
                }
            } else if (k === "brewing") {
                // Brewing stand silhouette
                px(9, 2, 2, 13, "#E69524")
                px(5, 6, 10, 2, "#E69524")
                px(4, 15, 12, 3, "#7A8194")
                px(3, 9, 4, 4, "#5EA2F5")
                px(13, 9, 4, 4, "#5EA2F5")
            } else if (k === "ingredient") {
                // Generic colored crystal/ingredient gem using liquidColor
                px(8, 3, 4, 2, cLiq)
                px(6, 5, 8, 3, cLiq)
                px(5, 8, 10, 4, cLiq)
                px(6, 12, 8, 3, cLiq)
                px(8, 15, 4, 2, cLiq)
                px(7, 6, 2, 3, "#FFFFFF")
            } else if (k === "copy") {
                px(6, 2, 10, 2, cInk)
                px(14, 2, 2, 12, cInk)
                px(6, 2, 2, 4, cInk)
                px(4, 6, 10, 2, cInk)
                px(4, 16, 10, 2, cInk)
                px(4, 6, 2, 12, cInk)
                px(12, 6, 2, 12, cInk)
            } else if (k === "reset") {
                px(6, 3, 8, 2, cInk)
                px(14, 5, 2, 10, cInk)
                px(6, 15, 8, 2, cInk)
                px(4, 11, 2, 4, cInk)
                px(4, 5, 2, 4, cInk)
                px(3, 7, 5, 2, cInk)
            } else if (k === "search") {
                px(5, 3, 6, 2, cInk)
                px(5, 11, 6, 2, cInk)
                px(3, 5, 2, 6, cInk)
                px(11, 5, 2, 6, cInk)
                px(12, 12, 2, 2, cInk)
                px(14, 14, 2, 2, cInk)
                px(16, 16, 2, 2, cInk)
            }
        }
    }
}
