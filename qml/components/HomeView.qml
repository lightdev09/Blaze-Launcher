import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import BlazeLauncher

RowLayout {
    id: homeRoot
    spacing: 0

    signal requestNewInstance()
    signal requestOpenTab(string tabId)
    signal requestEditInstance()
    signal requestExportInstance()

    property bool show3dPlayer: false
    property bool confirmingDelete: false

    // Isometric 3D Voxel Block Icon (Grass for Vanilla, Amethyst/Gold Crafting Block for Modded)
    component VoxelBlockIcon: Canvas {
        id: vox
        width: 32
        height: 32
        property string loaderName: "Vanilla"
        property bool readyDot: true
        onLoaderNameChanged: requestPaint()
        onReadyDotChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)

            var isModded = (loaderName !== "Vanilla" && loaderName !== "")
            var topCol   = isModded ? "#8B68FF" : "#5BC248"
            var topHi    = isModded ? "#A88DFF" : "#74D95F"
            var leftCol  = isModded ? "#47338C" : "#7B5335"
            var leftRim  = isModded ? "#6E4FE0" : "#49A039"
            var rightCol = isModded ? "#2E2061" : "#593B25"
            var rightRim = isModded ? "#533AB5" : "#38802B"

            // Top diamond
            ctx.fillStyle = topCol
            ctx.beginPath()
            ctx.moveTo(15, 2)
            ctx.lineTo(28, 8.5)
            ctx.lineTo(15, 15)
            ctx.lineTo(2, 8.5)
            ctx.closePath()
            ctx.fill()

            // Pixel texture flecks on top
            ctx.fillStyle = topHi
            ctx.fillRect(13, 5, 4, 2)
            ctx.fillRect(9, 8, 3, 2)
            ctx.fillRect(18, 9, 3, 2)

            // Left face (dirt / obsidian)
            ctx.fillStyle = leftCol
            ctx.beginPath()
            ctx.moveTo(2, 8.5)
            ctx.lineTo(15, 15)
            ctx.lineTo(15, 29)
            ctx.lineTo(2, 22.5)
            ctx.closePath()
            ctx.fill()

            // Left grass overhang strip
            ctx.fillStyle = leftRim
            ctx.beginPath()
            ctx.moveTo(2, 8.5)
            ctx.lineTo(15, 15)
            ctx.lineTo(15, 18.5)
            ctx.lineTo(2, 12)
            ctx.closePath()
            ctx.fill()

            // Right face (shaded dirt / obsidian)
            ctx.fillStyle = rightCol
            ctx.beginPath()
            ctx.moveTo(15, 15)
            ctx.lineTo(28, 8.5)
            ctx.lineTo(28, 22.5)
            ctx.lineTo(15, 29)
            ctx.closePath()
            ctx.fill()

            // Right grass overhang strip
            ctx.fillStyle = rightRim
            ctx.beginPath()
            ctx.moveTo(15, 15)
            ctx.lineTo(28, 8.5)
            ctx.lineTo(28, 12)
            ctx.lineTo(15, 18.5)
            ctx.closePath()
            ctx.fill()

            // Crisp emerald ready indicator square at bottom-right (matches Horizon reference)
            if (readyDot) {
                ctx.fillStyle = "#0B0B12"
                ctx.fillRect(23, 23, 8, 8)
                ctx.fillStyle = "#3CE07A"
                ctx.fillRect(24, 24, 6, 6)
            }
        }
    }

    // =========================================================================
    // 1. LEFT INSTANCES SIDEBAR (232px wide, persistent Horizon-style panel)
    // =========================================================================
    Rectangle {
        Layout.preferredWidth: 232
        Layout.fillHeight: true
        color: "#0A0A10"

        // Right 1px vertical divider
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: "#1F1F30"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.rightMargin: 1
            spacing: 0

            // Header: INSTANCES + [+] button
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 42

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12

                    Text {
                        text: "INSTANCES"
                        color: "#8D8DA8"
                        font.family: "Segoe UI"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.1
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        id: addInstBtn
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 2
                        color: addInstMouse.containsMouse ? "#232338" : "#141420"
                        border.color: addInstMouse.containsMouse ? "#6E4EFF" : "#2A2A40"
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            color: "#ECECF8"
                            font.family: "Consolas"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            id: addInstMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: homeRoot.requestNewInstance()
                        }
                    }
                }
            }

            // Scrollable Instances List
            ListView {
                id: instList
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 4
                clip: true
                model: blaze.instances

                delegate: Rectangle {
                    id: instItem
                    width: instList.width
                    height: 54
                    radius: 2
                    readonly property bool isSel: Boolean(modelData.selected)
                    readonly property bool isRun: Boolean(modelData.running)

                    color: isSel
                           ? "#1C1836"
                           : (instMouse.containsMouse ? "#151522" : "#0F0F18")
                    border.width: 1
                    border.color: isRun
                                  ? "#35D673"
                                  : (isSel ? "#5E43DB" : (instMouse.containsMouse ? "#2B2B42" : "#1B1B2A"))

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        VoxelBlockIcon {
                            loaderName: modelData.loader || "Vanilla"
                            readyDot: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: modelData.name
                                color: "#F5F5FC"
                                font.family: "Segoe UI"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: instItem.isRun
                                      ? "Playing now"
                                      : ((modelData.loader || "Vanilla") + " " + modelData.mcVersion)
                                color: instItem.isRun ? "#45E382" : "#9494B2"
                                font.family: "Segoe UI"
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    MouseArea {
                        id: instMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            homeRoot.confirmingDelete = false
                            blaze.selectInstance(modelData.id)
                        }
                        onDoubleClicked: blaze.playInstance(modelData.id)
                    }
                }
            }

            // Clean Open-Source Footer (Zero ads)
            Rectangle {
                Layout.fillWidth: true
                Layout.margins: 10
                implicitHeight: sideFooterCol.implicitHeight + 18
                radius: 2
                color: "#10101A"
                border.color: "#202032"
                border.width: 1

                ColumnLayout {
                    id: sideFooterCol
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 6

                    Text {
                        text: "QUICK ACCESS"
                        color: "#767692"
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 1.0
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        TactileButton {
                            text: "Mods"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            Layout.fillWidth: true
                            onClicked: homeRoot.requestOpenTab("mods")
                        }
                        TactileButton {
                            text: "Servers"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            Layout.fillWidth: true
                            onClicked: homeRoot.requestOpenTab("servers")
                        }
                    }

                    Text {
                        text: blaze.manifestStatus
                        color: "#6E6E8A"
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2. MAIN INSTANCE DASHBOARD (Pixel Sunset Banner + Structured Action Rows)
    // =========================================================================
    ScrollView {
        id: mainScroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: mainScroll.availableWidth - 36
            x: 18
            y: 16
            spacing: 14

            // -----------------------------------------------------------------
            // PIXEL TWILIGHT SUNSET HERO BANNER (with optional live 3D Player)
            // -----------------------------------------------------------------
            Rectangle {
                id: heroBanner
                Layout.fillWidth: true
                Layout.preferredHeight: 256
                radius: 2
                color: "#15102B"
                border.color: "#2B244A"
                border.width: 1
                clip: true

                // Crisp Pixel-Art Sunset Sky, Sun, Clouds & Voxel Mountain Horizon
                Canvas {
                    id: sunsetCanvas
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        var w = width
                        var h = height
                        var px = 8 // crisp 8x8 macro-pixel grid

                        // 1. Stepped twilight sky bands (no blurry gradients - authentic pixel bands!)
                        var bands = [
                            { y: 0.00, c: "#161134" },
                            { y: 0.16, c: "#211647" },
                            { y: 0.30, c: "#311C59" },
                            { y: 0.43, c: "#49246A" },
                            { y: 0.54, c: "#682E74" },
                            { y: 0.65, c: "#893E6E" },
                            { y: 0.74, c: "#AA565E" },
                            { y: 0.82, c: "#22163D" },
                            { y: 0.90, c: "#130D24" }
                        ]
                        for (var b = 0; b < bands.length; ++b) {
                            var y0 = Math.floor((bands[b].y * h) / px) * px
                            var y1 = (b + 1 < bands.length) ? Math.floor((bands[b + 1].y * h) / px) * px : h
                            ctx.fillStyle = bands[b].c
                            ctx.fillRect(0, y0, w, Math.max(px, y1 - y0))
                        }

                        // 2. Dithered pixel boundary teeth between sky bands
                        for (var d = 1; d < 7; ++d) {
                            var by = Math.floor((bands[d].y * h) / px) * px
                            ctx.fillStyle = bands[d - 1].c
                            for (var x = 0; x < w; x += px * 2) {
                                ctx.fillRect(x, by, px, px)
                            }
                        }

                        // 3. Distant pixel clouds
                        ctx.fillStyle = "#41276B"
                        ctx.fillRect(Math.floor(w * 0.56 / px) * px, px * 3, px * 11, px)
                        ctx.fillRect(Math.floor(w * 0.58 / px) * px, px * 2, px * 6, px)
                        ctx.fillStyle = "#56327C"
                        ctx.fillRect(Math.floor(w * 0.80 / px) * px, px * 5, px * 13, px)
                        ctx.fillRect(Math.floor(w * 0.83 / px) * px, px * 4, px * 7, px)

                        // 4. Pixel Sun on right-center horizon
                        var sunCx = Math.floor((w * 0.74) / px) * px
                        var sunCy = Math.floor((h * 0.46) / px) * px
                        var sunRows = [
                            { dy: -4, w: 6,  c: "#FCE28B" },
                            { dy: -3, w: 10, c: "#FCE28B" },
                            { dy: -2, w: 12, c: "#FAD074" },
                            { dy: -1, w: 14, c: "#F7BA63" },
                            { dy:  0, w: 14, c: "#F2A155" },
                            { dy:  1, w: 14, c: "#E8874B" },
                            { dy:  2, w: 12, c: "#DA6D48" },
                            { dy:  3, w: 10, c: "#C4554A" },
                            { dy:  4, w: 6,  c: "#A8414B" }
                        ]
                        for (var sr = 0; sr < sunRows.length; ++sr) {
                            var row = sunRows[sr]
                            ctx.fillStyle = row.c
                            ctx.fillRect(sunCx - (row.w / 2) * px, sunCy + row.dy * px, row.w * px, px)
                        }

                        // 5. Distant purple voxel ridge
                        ctx.fillStyle = "#241642"
                        var ridgeBase = Math.floor((h * 0.68) / px) * px
                        for (var rx = 0; rx < w; rx += px) {
                            var colIdx = Math.floor(rx / px)
                            var stepH = Math.floor(
                                3 + 2.5 * Math.sin(colIdx * 0.14) + 1.8 * Math.cos(colIdx * 0.31))
                            // Leave valley around the sun
                            if (Math.abs(rx - sunCx) < px * 9) stepH = Math.max(1, stepH - 2)
                            ctx.fillRect(rx, ridgeBase - stepH * px, px, h - (ridgeBase - stepH * px))
                        }

                        // Warm sunset glow reflection on water/valley below sun
                        ctx.fillStyle = "#C9754D"
                        ctx.fillRect(sunCx - 5 * px, ridgeBase, 10 * px, px)
                        ctx.fillStyle = "#9C5148"
                        ctx.fillRect(sunCx - 7 * px, ridgeBase + px, 14 * px, px)
                        ctx.fillStyle = "#6E3546"
                        ctx.fillRect(sunCx - 4 * px, ridgeBase + 2 * px, 8 * px, px)

                        // 6. Foreground dark obsidian voxel terrain & blocky pine silhouettes
                        ctx.fillStyle = "#0F0B1D"
                        var fgBase = Math.floor((h * 0.77) / px) * px
                        ctx.fillRect(0, fgBase, w, h - fgBase)

                        var treeCols = [4, 9, 15, 22, 54, 60, 88, 95, 102]
                        for (var t = 0; t < treeCols.length; ++t) {
                            var tx = treeCols[t] * px
                            if (tx >= w - px * 3) continue
                            ctx.fillRect(tx, fgBase - 5 * px, px, 5 * px)
                            ctx.fillRect(tx - px, fgBase - 4 * px, px * 3, px * 2)
                            ctx.fillRect(tx - 2 * px, fgBase - 2 * px, px * 5, px * 2)
                        }
                    }
                }

                // Optional live 4x MSAA 3D Voxel Player Viewport dock on right half
                Rectangle {
                    visible: homeRoot.show3dPlayer
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    width: 280
                    radius: 2
                    color: "#B00D0B18"
                    border.color: "#3A3163"
                    border.width: 1
                    clip: true

                    HeroViewport {
                        anchors.fill: parent
                        skinPath: blaze.activeSkinPath
                        capePath: blaze.activeCapePath
                        slimArms: blaze.activeSkinSlim
                        showCape: blaze.activeCapePath.length > 0 || !blaze.hasAccount
                    }
                }

                // subtle dark readability vignette on left side
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#AD0C0918" }
                        GradientStop { position: 0.55; color: "#440C0918" }
                        GradientStop { position: 1.0; color: "#180C0918" }
                    }
                }

                // Foreground Hero Content
                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 24
                    anchors.rightMargin: 22
                    anchors.topMargin: 18
                    anchors.bottomMargin: 18
                    spacing: 8

                    // Top Status Pill Row + 3D Toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            radius: 2
                            color: "#CC0E0D1A"
                            border.color: "#2C2847"
                            border.width: 1
                            implicitWidth: pillRow.implicitWidth + 18
                            implicitHeight: 26

                            RowLayout {
                                id: pillRow
                                anchors.centerIn: parent
                                spacing: 7

                                Rectangle {
                                    width: 7
                                    height: 7
                                    color: blaze.isRunning ? "#38F283" : (blaze.isBusy ? "#FFB347" : "#38D975")
                                }

                                Text {
                                    text: "MINECRAFT " + blaze.selectedVersion + "  ·  " +
                                          (blaze.isRunning ? "PLAYING" : (blaze.isBusy ? "PREPARING" : "READY"))
                                    color: "#E4E4F5"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                            }
                        }

                        Rectangle {
                            radius: 2
                            color: "#99151229"
                            border.color: "#2E294E"
                            border.width: 1
                            implicitWidth: loaderTagTxt.implicitWidth + 14
                            implicitHeight: 26

                            Text {
                                id: loaderTagTxt
                                anchors.centerIn: parent
                                text: blaze.selectedLoader.toUpperCase() + "  ·  " + blaze.selectedRamMb + " MB"
                                color: "#B5A8E8"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }
                        }

                        Item { Layout.fillWidth: true }

                        TactileButton {
                            text: homeRoot.show3dPlayer ? "Hide 3D Player" : "3D Player"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: homeRoot.show3dPlayer = !homeRoot.show3dPlayer
                        }
                    }

                    // Giant Pixel Instance Name (Horizon-style)
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: heroTitle.implicitHeight + 4

                        Text {
                            x: 2
                            y: 2
                            text: blaze.selectedName
                            color: "#CC070510"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 32
                        }
                        Text {
                            id: heroTitle
                            text: blaze.selectedName
                            color: "#FFFFFF"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 32
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    // Clean technical metadata subtitle
                    Text {
                        text: blaze.selectedLoader + " profile for Minecraft " + blaze.selectedVersion +
                              "  |  Allocated memory: " + blaze.selectedRamMb + " MB  |  Last played: " + blaze.selectedLastPlayed
                        color: "#C4BEE0"
                        font.family: "Segoe UI"
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Item { Layout.fillHeight: true }

                    // Download / Preparation Progress Bar when busy
                    Rectangle {
                        visible: blaze.isBusy
                        Layout.fillWidth: true
                        height: 6
                        radius: 1
                        color: "#120F24"
                        border.color: "#322B54"
                        border.width: 1

                        Rectangle {
                            width: parent.width * (blaze.progressPercent / 100.0)
                            height: parent.height
                            color: "#7C5CFF"
                            Behavior on width { NumberAnimation { duration: 120 } }
                        }
                    }

                    // Bottom Action Bar inside Banner: [Host a server] ... [VERSION dropdown] [> Play]
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        TactileButton {
                            text: "Host a server"
                            variant: "link"
                            fontSize: 12
                            onClicked: homeRoot.requestOpenTab("servers")
                        }

                        Item { Layout.fillWidth: true }

                        // Inline VERSION Selector Box (matches Horizon screenshot)
                        Rectangle {
                            Layout.preferredWidth: 206
                            Layout.preferredHeight: 46
                            radius: 2
                            color: "#E00D0C17"
                            border.color: inlineVerCombo.popup.visible ? "#7C5CFF" : "#2D294A"
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                anchors.topMargin: 5
                                anchors.bottomMargin: 4
                                spacing: 0

                                Text {
                                    text: "VERSION"
                                    color: "#8B86AB"
                                    font.family: "Segoe UI"
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }

                                ComboBox {
                                    id: inlineVerCombo
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    enabled: !blaze.isBusy && !blaze.isRunning
                                    model: blaze.versionOptions

                                    currentIndex: {
                                        var idx = blaze.versionOptions.indexOf(blaze.selectedVersion)
                                        return idx >= 0 ? idx : 0
                                    }

                                    onActivated: function(index) {
                                        if (index >= 0 && index < blaze.versionOptions.length) {
                                            blaze.changeSelectedVersion(blaze.versionOptions[index])
                                        }
                                    }

                                    contentItem: Text {
                                        text: blaze.selectedLoader.toLowerCase() + "-" + blaze.selectedVersion
                                        color: "#F2F2FA"
                                        font.family: "Consolas"
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                    }

                                    indicator: Canvas {
                                        x: inlineVerCombo.width - width - 2
                                        y: (inlineVerCombo.height - height) / 2
                                        width: 10
                                        height: 6
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = "#A49EC4"
                                            ctx.lineWidth = 1.5
                                            ctx.beginPath()
                                            ctx.moveTo(1, 1)
                                            ctx.lineTo(5, 5)
                                            ctx.lineTo(9, 1)
                                            ctx.stroke()
                                        }
                                    }

                                    background: Item {}

                                    delegate: ItemDelegate {
                                        width: 204
                                        height: 30
                                        contentItem: Text {
                                            text: modelData
                                            color: "#F2F2FA"
                                            font.family: "Consolas"
                                            font.pixelSize: 12
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        background: Rectangle {
                                            color: highlighted ? "#2B2450" : "#12111E"
                                        }
                                    }

                                    popup: Popup {
                                        y: inlineVerCombo.height + 6
                                        x: -12
                                        width: 206
                                        implicitHeight: Math.min(250, contentItem.implicitHeight + 4)
                                        padding: 2
                                        contentItem: ListView {
                                            clip: true
                                            implicitHeight: contentHeight
                                            model: inlineVerCombo.popup.visible ? inlineVerCombo.delegateModel : null
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                        }
                                        background: Rectangle {
                                            radius: 2
                                            color: "#12111E"
                                            border.color: "#433978"
                                            border.width: 1
                                        }
                                    }
                                }
                            }
                        }

                        // Chunky 3D Beveled [> Play] Button
                        TactileButton {
                            Layout.preferredWidth: 168
                            Layout.preferredHeight: 46
                            text: blaze.isRunning ? "Stop" : (blaze.isBusy ? "Cancel" : "Play")
                            variant: (blaze.isRunning || blaze.isBusy) ? "danger" : "primary"
                            pixelFont: true
                            fontSize: 15
                            showPlayTriangle: !blaze.isRunning && !blaze.isBusy
                            onClicked: blaze.playSelected()
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // STATUS ROW: [check] Ready to play
            // -----------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 8

                Canvas {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    property color strokeCol: blaze.isBusy ? "#FFB84D" : "#7C5CFF"
                    onStrokeColChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = strokeCol
                        ctx.lineWidth = 2
                        ctx.beginPath()
                        ctx.moveTo(2, 7.5)
                        ctx.lineTo(5.5, 11)
                        ctx.lineTo(12, 3)
                        ctx.stroke()
                    }
                }

                Text {
                    text: blaze.statusText
                    color: "#EFEFF8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
            }

            // -----------------------------------------------------------------
            // CARD 1: INSTANCE ACTIONS (Edit, Mods, Copy, Export, Shortcut, Open folder)
            // -----------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: instCardCol.implicitHeight + 28
                radius: 2
                color: "#11111B"
                border.color: "#222234"
                border.width: 1

                ColumnLayout {
                    id: instCardCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 6

                    Text {
                        text: "Instance"
                        color: "#F4F4FC"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }

                    Text {
                        text: blaze.selectedName + "  ·  " + blaze.selectedLoader + " " + blaze.selectedVersion +
                              "  ·  " + blaze.selectedRamMb + " MB RAM  ·  " + blaze.selectedLastPlayed
                        color: "#8888A4"
                        font.family: "Segoe UI"
                        font.pixelSize: 12
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        spacing: 18

                        TactileButton {
                            text: "Edit..."
                            variant: "link"
                            onClicked: homeRoot.requestEditInstance()
                        }

                        TactileButton {
                            text: "Mods..."
                            variant: "link"
                            onClicked: homeRoot.requestOpenTab("mods")
                        }

                        TactileButton {
                            text: "Worlds..."
                            variant: "link"
                            onClicked: homeRoot.requestOpenTab("worlds")
                        }

                        TactileButton {
                            text: "Copy..."
                            variant: "link"
                            onClicked: blaze.duplicateInstance(blaze.selectedId)
                        }

                        TactileButton {
                            text: "Export..."
                            variant: "link"
                            onClicked: homeRoot.requestExportInstance()
                        }

                        TactileButton {
                            text: "Shortcut"
                            variant: "link"
                            onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                        }

                        TactileButton {
                            text: "Open folder"
                            variant: "link"
                            onClicked: blaze.openInstanceFolder(blaze.selectedId)
                        }

                        Item { Layout.fillWidth: true }

                        TactileButton {
                            visible: !homeRoot.confirmingDelete && blaze.instances.length > 1
                            text: "Delete"
                            variant: "link"
                            onClicked: homeRoot.confirmingDelete = true
                        }

                        TactileButton {
                            visible: homeRoot.confirmingDelete
                            text: "Confirm Delete?"
                            variant: "danger"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: {
                                homeRoot.confirmingDelete = false
                                blaze.deleteInstance(blaze.selectedId)
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // CARD 2: RESOURCES
            // -----------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 66
                radius: 2
                color: "#11111B"
                border.color: "#222234"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: "Resources"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }

                        Text {
                            text: "Prepared for Minecraft " + blaze.selectedVersion +
                                  " (" + blaze.javaRuntimes.length + " local Java runtimes available)"
                            color: "#8888A4"
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                        }
                    }

                    TactileButton {
                        text: "Prepare again"
                        variant: "link"
                        enabledButton: !blaze.isBusy && !blaze.isRunning
                        onClicked: blaze.prepareSelectedAgain()
                    }
                }
            }

            // -----------------------------------------------------------------
            // CARD 3: MINECRAFT FOLDER
            // -----------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 66
                radius: 2
                color: "#11111B"
                border.color: "#222234"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: "Minecraft Folder"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }

                        Text {
                            text: blaze.selectedGameDir
                            color: "#8888A4"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: "Open..."
                        variant: "link"
                        onClicked: blaze.openInstanceFolder(blaze.selectedId)
                    }
                }
            }

            Item { implicitHeight: 16 }
        }
    }
}
