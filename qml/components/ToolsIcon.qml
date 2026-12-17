import QtQuick

// Dedicated Minecraft-texture icon component for Blaze Bar Tools (kept separate from MaterialIcon.qml).
// Uses real textures directly from the installed Minecraft client JAR with pixel-art fallback.
Item {
    id: root
    required property string kind
    property color ink: blaze.themeTextPrimary
    property color liquidColor: "#385DC6"
    property string bottleForm: "normal" // "normal" | "splash" | "lingering" | "bottle"
    property string customTextureUrl: ""

    implicitWidth: 20
    implicitHeight: 20

    readonly property string mcVer: {
        var v = String((blaze.activeBarInstance && blaze.activeBarInstance.mcVersion) || blaze.selectedVersion || "")
        return v.length > 0 ? v : "default"
    }

    readonly property string hexTint: {
        var s = String(root.liquidColor || "#385DC6")
        if (s.charAt(0) === "#") s = s.substring(1)
        // Strip alpha prefix if Qt returns AARRGGBB (8 hex digits)
        if (s.length === 8) s = s.substring(2)
        return s.length === 6 ? s : "385DC6"
    }

    readonly property string mcTextureUrl: {
        if (root.customTextureUrl && root.customTextureUrl.length > 0) return root.customTextureUrl
        var k = root.kind
        // Blaze's own theme-matched icons (rendered by Canvas, never overridden by MC textures)
        if (k === "blaze_coords" || k === "blaze_potion" || k === "blaze_anvil") return ""
        var v = encodeURIComponent(root.mcVer)
        if (k === "potion") {
            return "image://mcasset/potion/" + v + "/" + encodeURIComponent(root.bottleForm || "normal") + "/" + root.hexTint
        }
        if (k === "overworld") return "image://materialunit/block/" + v + "/grass_block"
        if (k === "nether") return "image://materialunit/block/" + v + "/netherrack"
        if (k === "slime_block") return "image://materialunit/block/" + v + "/slime_block"
        if (k === "stone") return "image://materialunit/block/" + v + "/stone"

        var itemMap = {
            "coords": "compass_16",
            "brewing": "brewing_stand",
            "nether_wart": "nether_wart",
            "fermented_spider_eye": "fermented_spider_eye",
            "golden_carrot": "golden_carrot",
            "rabbit_foot": "rabbit_foot",
            "magma_cream": "magma_cream",
            "sugar": "sugar",
            "turtle_helmet": "turtle_helmet",
            "pufferfish": "pufferfish",
            "glistering_melon": "glistering_melon_slice",
            "spider_eye": "spider_eye",
            "ghast_tear": "ghast_tear",
            "blaze_powder": "blaze_powder",
            "phantom_membrane": "phantom_membrane",
            "breeze_rod": "breeze_rod",
            "cobweb": "cobweb",
            "redstone": "redstone",
            "glowstone": "glowstone_dust",
            "gunpowder": "gunpowder",
            "dragons_breath": "dragon_breath",
            "netherite_sword": "netherite_sword",
            "netherite_pickaxe": "netherite_pickaxe",
            "netherite_axe": "netherite_axe",
            "netherite_shovel": "netherite_shovel",
            "netherite_hoe": "netherite_hoe",
            "netherite_helmet": "netherite_helmet",
            "netherite_chestplate": "netherite_chestplate",
            "netherite_leggings": "netherite_leggings",
            "netherite_boots": "netherite_boots",
            "bow": "bow",
            "crossbow_standby": "crossbow_standby",
            "trident": "trident",
            "mace": "mace",
            "elytra": "elytra",
            "fishing_rod": "fishing_rod",
            "enchanted_book": "enchanted_book",
            "experience_bottle": "experience_bottle",
            "emerald": "emerald"
        }
        var mapped = itemMap[k]
        if (mapped) return "image://mcasset/item/" + v + "/" + mapped
        return ""
    }

    Image {
        id: mcTex
        anchors.fill: parent
        visible: root.mcTextureUrl.length > 0 && status === Image.Ready
        source: root.mcTextureUrl
        fillMode: Image.PreserveAspectFit
        smooth: false
        mipmap: false
        asynchronous: true
        cache: true
    }

    Canvas {
        anchors.fill: parent
        visible: !mcTex.visible
        property string k: root.kind
        property color cInk: root.ink
        property color cLiq: root.liquidColor
        property string form: root.bottleForm
        property color cAcc: blaze.accentBright

        onKChanged: if (visible) requestPaint()
        onCInkChanged: if (visible) requestPaint()
        onCLiqChanged: if (visible) requestPaint()
        onFormChanged: if (visible) requestPaint()
        onCAccChanged: if (visible) requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.scale(width / 20, height / 20)

            function px(x, y, w, h, fill) {
                ctx.fillStyle = fill
                ctx.fillRect(x, y, w, h)
            }

            if (k === "blaze_coords") {
                // Blaze theme-matched geometric compass/coordinate icon (matches sidebar stroke style)
                ctx.strokeStyle = cInk
                ctx.lineWidth = 1.6
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.arc(10, 10, 6.6, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(10, 1.5); ctx.lineTo(10, 3.8)
                ctx.moveTo(10, 16.2); ctx.lineTo(10, 18.5)
                ctx.moveTo(1.5, 10); ctx.lineTo(3.8, 10)
                ctx.moveTo(16.2, 10); ctx.lineTo(18.5, 10)
                ctx.stroke()
                // Compass diamond pointer in theme accent
                ctx.fillStyle = cAcc
                ctx.beginPath()
                ctx.moveTo(10, 5.2)
                ctx.lineTo(12.2, 10)
                ctx.lineTo(10, 14.8)
                ctx.lineTo(7.8, 10)
                ctx.closePath()
                ctx.fill()
            } else if (k === "blaze_potion") {
                // Blaze theme-matched geometric flask icon (matches Blaze Bar Tools rail icon)
                ctx.strokeStyle = cInk
                ctx.lineWidth = 1.6
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                // Liquid fill inside lower flask in active theme accent
                ctx.fillStyle = cAcc
                ctx.globalAlpha = 0.28
                ctx.beginPath()
                ctx.moveTo(6.2, 11.8)
                ctx.lineTo(13.8, 11.8)
                ctx.lineTo(16.2, 16.2)
                ctx.lineTo(3.8, 16.2)
                ctx.closePath()
                ctx.fill()
                ctx.globalAlpha = 1.0
                // Liquid surface line in accent
                ctx.strokeStyle = cAcc
                ctx.beginPath()
                ctx.moveTo(6.0, 11.8)
                ctx.lineTo(14.0, 11.8)
                ctx.stroke()
                // Flask glass outline in theme ink
                ctx.strokeStyle = cInk
                ctx.beginPath()
                ctx.moveTo(7.2, 2.8); ctx.lineTo(12.8, 2.8)
                ctx.moveTo(8.4, 2.8); ctx.lineTo(8.4, 7.6); ctx.lineTo(3.6, 16.2)
                ctx.lineTo(16.4, 16.2); ctx.lineTo(11.6, 7.6); ctx.lineTo(11.6, 2.8)
                ctx.stroke()
                // Small accent bubble
                ctx.fillStyle = cAcc
                ctx.fillRect(9.2, 13.4, 1.6, 1.6)
            } else if (k === "blaze_anvil") {
                // Blaze theme-matched geometric anvil + enchantment glint icon
                ctx.strokeStyle = cInk
                ctx.lineWidth = 1.6
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                // Accent top plate highlight
                ctx.fillStyle = cAcc
                ctx.globalAlpha = 0.28
                ctx.fillRect(3.2, 7.2, 13.6, 3.0)
                ctx.globalAlpha = 1.0
                // Anvil silhouette (wide top, narrow waist, flared base)
                ctx.beginPath()
                ctx.moveTo(2.6, 7.2)
                ctx.lineTo(17.4, 7.2)
                ctx.lineTo(16.0, 10.6)
                ctx.lineTo(12.2, 10.6)
                ctx.lineTo(12.2, 13.4)
                ctx.lineTo(15.4, 15.2)
                ctx.lineTo(15.4, 17.0)
                ctx.lineTo(4.6, 17.0)
                ctx.lineTo(4.6, 15.2)
                ctx.lineTo(7.8, 13.4)
                ctx.lineTo(7.8, 10.6)
                ctx.lineTo(4.0, 10.6)
                ctx.closePath()
                ctx.stroke()
                // Small accent enchantment sparkle above anvil
                ctx.strokeStyle = cAcc
                ctx.lineWidth = 1.4
                ctx.beginPath()
                ctx.moveTo(10, 2.0); ctx.lineTo(10, 5.2)
                ctx.moveTo(8.4, 3.6); ctx.lineTo(11.6, 3.6)
                ctx.stroke()
            } else if (k === "coords") {
                px(9, 1, 2, 4, cInk); px(9, 15, 2, 4, cInk)
                px(1, 9, 4, 2, cInk); px(15, 9, 4, 2, cInk)
                px(6, 4, 8, 2, cInk); px(6, 14, 8, 2, cInk)
                px(4, 6, 2, 8, cInk); px(14, 6, 2, 8, cInk)
                px(8, 8, 4, 4, blaze.accentBright)
            } else if (k === "overworld") {
                px(2, 2, 16, 16, "#1A1F2B")
                px(3, 3, 14, 5, "#59A83B")
                px(3, 8, 3, 2, "#59A83B")
                px(11, 8, 6, 1, "#59A83B")
                px(3, 10, 14, 7, "#855A3B")
                px(6, 8, 5, 2, "#855A3B")
                px(5, 12, 2, 2, "#6E482D")
                px(12, 11, 2, 2, "#6E482D")
            } else if (k === "nether") {
                px(2, 1, 16, 18, "#2A1B3D")
                px(3, 2, 14, 16, "#150D21")
                px(5, 4, 10, 12, "#8B2EE5")
                px(6, 5, 8, 10, "#B35CFF")
                px(8, 7, 2, 5, "#DFB8FF")
                px(11, 9, 2, 4, "#DFB8FF")
            } else if (k === "swap") {
                px(4, 6, 10, 2, cInk); px(12, 4, 2, 2, cInk); px(14, 6, 2, 2, cInk); px(12, 8, 2, 2, cInk)
                px(6, 12, 10, 2, cInk); px(6, 10, 2, 2, cInk); px(4, 12, 2, 2, cInk); px(6, 14, 2, 2, cInk)
            } else if (k === "back") {
                px(5, 9, 11, 2, cInk)
                px(7, 7, 2, 2, cInk); px(9, 5, 2, 2, cInk)
                px(7, 11, 2, 2, cInk); px(9, 13, 2, 2, cInk)
            } else if (k === "play") {
                px(6, 4, 2, 12, cInk)
                px(8, 5, 2, 10, cInk)
                px(10, 6, 2, 8, cInk)
                px(12, 7, 2, 6, cInk)
                px(14, 9, 2, 2, cInk)
            } else if (k === "pause") {
                px(5, 4, 3, 12, cInk)
                px(12, 4, 3, 12, cInk)
            } else if (k === "prev") {
                px(4, 4, 2, 12, cInk)
                px(14, 4, 2, 12, cInk)
                px(12, 5, 2, 10, cInk)
                px(10, 6, 2, 8, cInk)
                px(8, 7, 2, 6, cInk)
                px(6, 9, 2, 2, cInk)
            } else if (k === "next") {
                px(14, 4, 2, 12, cInk)
                px(4, 4, 2, 12, cInk)
                px(6, 5, 2, 10, cInk)
                px(8, 6, 2, 8, cInk)
                px(10, 7, 2, 6, cInk)
                px(12, 9, 2, 2, cInk)
            } else if (k === "potion") {
                var glass = "#DCE8F7"
                var shade = "#8CA2BD"
                var cork = "#9C6B3B"
                if (form === "lingering") {
                    px(7, 2, 6, 2, cork)
                    px(6, 4, 8, 2, glass); px(8, 6, 4, 2, glass)
                    px(4, 8, 12, 2, glass); px(3, 10, 14, 6, glass); px(5, 16, 10, 2, glass)
                    px(4, 10, 12, 5, cLiq); px(6, 15, 8, 2, cLiq)
                    px(5, 11, 2, 3, "#FFFFFF")
                } else if (form === "splash") {
                    px(8, 2, 4, 2, cork)
                    px(6, 4, 8, 2, glass); px(8, 6, 4, 2, glass)
                    px(4, 8, 12, 7, glass); px(6, 15, 8, 3, glass)
                    px(5, 10, 10, 5, cLiq); px(7, 15, 6, 2, cLiq)
                    px(6, 10, 2, 3, "#FFFFFF")
                } else {
                    px(8, 2, 4, 2, cork)
                    px(7, 4, 6, 2, glass); px(8, 6, 4, 2, glass)
                    px(5, 8, 10, 9, glass); px(6, 17, 8, 1, shade)
                    px(6, 10, 8, 6, cLiq)
                    px(7, 11, 2, 3, "#FFFFFF")
                }
            } else if (k === "brewing") {
                px(9, 2, 2, 13, "#E69524")
                px(5, 6, 10, 2, "#E69524")
                px(4, 15, 12, 3, "#7A8194")
                px(3, 9, 4, 4, "#5EA2F5")
                px(13, 9, 4, 4, "#5EA2F5")
            } else if (k === "nether_wart") {
                px(4, 11, 12, 5, "#6E131E")
                px(3, 7, 4, 6, "#B82936"); px(8, 5, 4, 8, "#D43542"); px(13, 8, 4, 5, "#B82936")
                px(9, 6, 2, 2, "#FF6E7A")
            } else if (k === "fermented_spider_eye") {
                px(5, 5, 10, 10, "#4B1C32")
                px(6, 6, 8, 8, "#7B2D48")
                px(7, 7, 4, 4, "#B82A48")
                px(8, 8, 2, 2, "#240B18")
                px(11, 11, 3, 2, "#95A84A")
            } else if (k === "golden_carrot") {
                px(12, 3, 4, 4, "#3DA836"); px(14, 2, 2, 2, "#63CC5A")
                px(9, 6, 5, 5, "#F2B632"); px(6, 9, 5, 5, "#E09619"); px(4, 12, 4, 4, "#C77A0E")
                px(10, 7, 2, 2, "#FFF2A6")
            } else if (k === "rabbit_foot") {
                px(8, 3, 5, 7, "#B58D62")
                px(6, 9, 7, 6, "#D9B891")
                px(5, 13, 3, 3, "#EFE0CC"); px(9, 14, 3, 3, "#EFE0CC")
            } else if (k === "magma_cream") {
                px(6, 4, 8, 12, "#D45712"); px(4, 6, 12, 8, "#F57C1F")
                px(6, 7, 8, 6, "#FFAF29"); px(8, 8, 4, 4, "#FFE875")
            } else if (k === "sugar") {
                px(5, 9, 10, 6, "#CFD8E6"); px(7, 6, 6, 8, "#EFF4FC")
                px(6, 11, 3, 3, "#FFFFFF"); px(11, 10, 3, 3, "#FFFFFF")
            } else if (k === "turtle_helmet") {
                px(4, 7, 12, 8, "#297A35"); px(6, 5, 8, 3, "#3FA34D")
                px(6, 8, 3, 3, "#5AD169"); px(11, 8, 3, 3, "#5AD169")
                px(8, 12, 4, 3, "#1D5725")
            } else if (k === "pufferfish") {
                px(5, 6, 10, 9, "#E8C547"); px(6, 11, 8, 4, "#F7E9A8")
                px(3, 8, 2, 4, "#C49E27"); px(15, 8, 2, 4, "#C49E27")
                px(7, 8, 2, 2, "#1C2029"); px(11, 8, 2, 2, "#1C2029")
            } else if (k === "glistering_melon") {
                px(4, 11, 12, 4, "#3A8F34")
                px(5, 7, 10, 5, "#E34A4A"); px(7, 5, 6, 3, "#FF7373")
                px(7, 9, 2, 2, "#FFD24C"); px(11, 8, 2, 2, "#FFD24C")
            } else if (k === "spider_eye") {
                px(5, 5, 10, 10, "#5C132A"); px(6, 6, 8, 8, "#9A2246")
                px(7, 7, 4, 4, "#D93860"); px(8, 8, 2, 2, "#1A0A12")
                px(12, 11, 2, 2, "#46C45A")
            } else if (k === "ghast_tear") {
                px(9, 3, 2, 3, "#B8CCE0"); px(7, 6, 6, 4, "#DCE7F5")
                px(6, 10, 8, 5, "#FFFFFF"); px(8, 15, 4, 2, "#B8CCE0")
            } else if (k === "blaze_powder") {
                px(6, 10, 8, 6, "#E36414"); px(5, 8, 10, 5, "#FF9E1B")
                px(7, 5, 6, 5, "#FFD94A"); px(9, 4, 2, 3, "#FFF5B8")
            } else if (k === "phantom_membrane") {
                px(4, 6, 12, 8, "#9EAAC0"); px(5, 7, 10, 6, "#D3DCEB")
                px(6, 5, 3, 2, "#7E8BA3"); px(11, 13, 3, 2, "#7E8BA3")
            } else if (k === "breeze_rod") {
                px(12, 3, 4, 4, "#DCEEFF"); px(9, 6, 4, 4, "#9BC4E2")
                px(6, 9, 4, 4, "#74A5CC"); px(4, 12, 4, 4, "#5A88B0")
            } else if (k === "cobweb") {
                px(3, 3, 14, 2, "#DFE6EE"); px(3, 15, 14, 2, "#DFE6EE")
                px(3, 3, 2, 14, "#DFE6EE"); px(15, 3, 2, 14, "#DFE6EE")
                px(6, 6, 8, 2, "#BFCBD9"); px(6, 12, 8, 2, "#BFCBD9")
                px(9, 4, 2, 12, "#FFFFFF"); px(4, 9, 12, 2, "#FFFFFF")
            } else if (k === "slime_block") {
                px(3, 3, 14, 14, "#54B844"); px(5, 5, 10, 10, "#7BE368")
                px(7, 7, 6, 6, "#499C3B"); px(5, 5, 3, 2, "#B7FFAA")
            } else if (k === "stone") {
                px(3, 3, 14, 14, "#6C7280"); px(4, 4, 12, 12, "#8B919E")
                px(5, 6, 5, 2, "#A5ABB8"); px(9, 11, 5, 2, "#6C7280")
            } else if (k === "redstone") {
                px(6, 9, 8, 6, "#B31B1B"); px(5, 8, 10, 5, "#E52B2B")
                px(7, 6, 6, 4, "#FF5454"); px(9, 7, 2, 2, "#FFA8A8")
            } else if (k === "glowstone") {
                px(5, 9, 10, 6, "#C98D18"); px(6, 6, 8, 7, "#FFD24C")
                px(8, 7, 4, 4, "#FFF6B8")
            } else if (k === "gunpowder") {
                px(5, 10, 10, 5, "#4E545E"); px(6, 7, 8, 6, "#7B828E")
                px(8, 8, 4, 3, "#A3AAB8")
            } else if (k === "dragons_breath") {
                px(8, 2, 4, 2, "#9C6B3B")
                px(7, 4, 6, 2, "#DCE8F7")
                px(5, 7, 10, 10, "#DCE8F7")
                px(6, 9, 8, 7, "#C842E8")
                px(8, 10, 4, 4, "#FF8CF5")
            } else if (k === "ingredient") {
                px(8, 3, 4, 2, cLiq); px(6, 5, 8, 3, cLiq)
                px(5, 8, 10, 4, cLiq); px(6, 12, 8, 3, cLiq); px(8, 15, 4, 2, cLiq)
                px(7, 6, 2, 3, "#FFFFFF")
            } else if (k === "copy") {
                px(6, 2, 10, 2, cInk); px(14, 2, 2, 12, cInk); px(6, 2, 2, 4, cInk)
                px(4, 6, 10, 2, cInk); px(4, 16, 10, 2, cInk); px(4, 6, 2, 12, cInk); px(12, 6, 2, 12, cInk)
            } else if (k === "reset") {
                px(6, 3, 8, 2, cInk); px(14, 5, 2, 10, cInk); px(6, 15, 8, 2, cInk)
                px(4, 11, 2, 4, cInk); px(4, 5, 2, 4, cInk); px(3, 7, 5, 2, cInk)
            }
        }
    }
}
