import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: Math.min(980, Overlay.overlay ? Overlay.overlay.width - 60 : 940)
    height: Math.min(700, Overlay.overlay ? Overlay.overlay.height - 60 : 660)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    property string activeSection: "general" // "general", "gameplay", "world", "performance", "network", "security", "jvm", "players", "whitelists", "snapshots"
    property var propDraft: ({})
    property string srvJvmPreset: "aikar"
    property string srvRamAllocMode: "progressive"
    property bool eulaAcceptedDraft: true
    property string networkModeDraft: "localhost"
    property bool wasPortForwardOriginally: false
    property bool pfRiskAcceptedDraft: false
    property bool playitAutoStartDraft: false
    property bool confirmingPlayitUnlink: false
    property int propRev: 0
    property string playerFilterText: ""

    // Independent per-server snapshot override draft state (exact parity with InstanceDetailModal.qml)
    property string editSnapAutoMode: "inherit"
    property int editSnapMaxAuto: 0
    property string editSnapBackupJarsMode: "inherit"
    property string editSnapIgnoreMode: "inherit"
    property string editSnapExtendPatterns: ""
    property string editSnapCustomPatterns: ""

    function switchSnapIgnoreMode(nextMode) {
        if (modal.editSnapIgnoreMode === nextMode) return
        if (modal.editSnapIgnoreMode === "extend") {
            modal.editSnapExtendPatterns = srvSnapIgnoreEdit.text
        } else if (modal.editSnapIgnoreMode === "custom") {
            modal.editSnapCustomPatterns = srvSnapIgnoreEdit.text
        }
        modal.editSnapIgnoreMode = nextMode
        if (nextMode === "extend") {
            srvSnapIgnoreEdit.text = modal.editSnapExtendPatterns
        } else if (nextMode === "custom") {
            if (modal.editSnapCustomPatterns.trim().length === 0) {
                modal.editSnapCustomPatterns = blaze.serverSnapshotIgnorePatterns || ""
            }
            srvSnapIgnoreEdit.text = modal.editSnapCustomPatterns
        }
    }

    function filteredKnownPlayers() {
        var list = (blaze.serverPlayersState && blaze.serverPlayersState.knownPlayers) ? blaze.serverPlayersState.knownPlayers : []
        var q = playerFilterText.trim().toLowerCase()
        if (!q.length) return list
        var out = []
        for (var i = 0; i < list.length; ++i) {
            if (String(list[i].name || "").toLowerCase().indexOf(q) >= 0) out.push(list[i])
        }
        return out
    }

    readonly property var gamemodeLabels: ["Survival", "Creative", "Adventure", "Spectator"]
    readonly property var gamemodeValues: ["survival", "creative", "adventure", "spectator"]
    readonly property var difficultyLabels: ["Peaceful", "Easy", "Normal", "Hard"]
    readonly property var difficultyValues: ["peaceful", "easy", "normal", "hard"]
    readonly property var levelTypeLabels: ["Default", "Flat", "Large Biomes", "Amplified", "Single Biome"]
    readonly property var levelTypeValues: ["minecraft:normal", "minecraft:flat", "minecraft:large_biomes", "minecraft:amplified", "minecraft:single_biome_surface"]
    readonly property var opLevelLabels: ["1 - Bypass Spawn Protection", "2 - Cheats & Command Blocks", "3 - Kick / Ban / Whitelist", "4 - Full Admin (Stop Server)"]
    readonly property var opLevelValues: ["1", "2", "3", "4"]
    readonly property var compressionLabels: ["Deflate (Default)", "LZ4 (Faster)", "None (Uncompressed)"]
    readonly property var compressionValues: ["deflate", "lz4", "none"]

    readonly property var mcColors: [
        { code: "0", name: "Black",        hex: "#000000" },
        { code: "1", name: "Dark Blue",    hex: "#0000AA" },
        { code: "2", name: "Dark Green",   hex: "#00AA00" },
        { code: "3", name: "Dark Aqua",    hex: "#00AAAA" },
        { code: "4", name: "Dark Red",     hex: "#AA0000" },
        { code: "5", name: "Dark Purple",  hex: "#AA00AA" },
        { code: "6", name: "Gold",         hex: "#FFAA00" },
        { code: "7", name: "Gray",         hex: "#AAAAAA" },
        { code: "8", name: "Dark Gray",    hex: "#555555" },
        { code: "9", name: "Blue",         hex: "#5555FF" },
        { code: "a", name: "Green",        hex: "#55FF55" },
        { code: "b", name: "Aqua",         hex: "#55FFFF" },
        { code: "c", name: "Red",          hex: "#FF5555" },
        { code: "d", name: "Light Purple", hex: "#FF55FF" },
        { code: "e", name: "Yellow",       hex: "#FFFF55" },
        { code: "f", name: "White",        hex: "#FFFFFF" }
    ]

    // Pure Minecraft-font geometric & ASCII glyphs (no color emojis)
    readonly property var asciiSymbols: [
        "\u2605", "\u2606", "\u00BB", "\u00AB", "\u2022",
        "\u25C6", "\u2726", "\u2500", "\u2550", "\u2503",
        "\u27A4", "\u2714", "\u2718", "\u2666", "\u2660",
        "\u2665", "\u2663", "|", "~", "/"
    ]

    function mcMotdToHtml(raw) {
        if (!raw) return "<span style='color:#AAAAAA;'>A Minecraft Server</span>"
        var str = String(raw).replace(/\\n/g, "\n")
        var colorMap = {
            "0": "#000000", "1": "#0000AA", "2": "#00AA00", "3": "#00AAAA",
            "4": "#AA0000", "5": "#AA00AA", "6": "#FFAA00", "7": "#AAAAAA",
            "8": "#555555", "9": "#5555FF", "a": "#55FF55", "b": "#55FFFF",
            "c": "#FF5555", "d": "#FF55FF", "e": "#FFFF55", "f": "#FFFFFF"
        }
        var curColor = "#AAAAAA"
        var bold = false, italic = false, under = false, strike = false
        var out = ""
        var buf = ""
        function flush() {
            if (!buf.length) return
            var esc = buf.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;")
            var st = "color:" + curColor + ";"
            if (bold) st += "font-weight:bold;"
            if (italic) st += "font-style:italic;"
            var dec = []
            if (under) dec.push("underline")
            if (strike) dec.push("line-through")
            if (dec.length) st += "text-decoration:" + dec.join(" ") + ";"
            out += "<span style='" + st + "'>" + esc + "</span>"
            buf = ""
        }
        for (var i = 0; i < str.length; ++i) {
            var ch = str.charAt(i)
            if (ch === "\n") {
                flush()
                out += "<br/>"
                continue
            }
            if ((ch === "\u00A7" || ch === "&") && i + 1 < str.length) {
                var code = str.charAt(i + 1).toLowerCase()
                if (colorMap[code]) {
                    flush()
                    curColor = colorMap[code]
                    bold = false; italic = false; under = false; strike = false
                    i++
                    continue
                } else if (code === "l") { flush(); bold = true; i++; continue }
                else if (code === "o") { flush(); italic = true; i++; continue }
                else if (code === "n") { flush(); under = true; i++; continue }
                else if (code === "m") { flush(); strike = true; i++; continue }
                else if (code === "k") { i++; continue }
                else if (code === "r") {
                    flush()
                    curColor = "#AAAAAA"
                    bold = false; italic = false; under = false; strike = false
                    i++
                    continue
                }
            }
            buf += ch
        }
        flush()
        return out
    }

    function pStr(key, defVal) {
        var _r = propRev
        var v = propDraft[key]
        return (v !== undefined && v !== null) ? String(v) : (defVal || "")
    }
    function pBool(key, defVal) {
        var _r = propRev
        var v = propDraft[key]
        if (v === undefined || v === null) return Boolean(defVal)
        return String(v).toLowerCase() === "true"
    }
    function pInt(key, defVal, lo, hi) {
        var _r = propRev
        var n = parseInt(propDraft[key])
        if (isNaN(n)) n = defVal
        if (lo !== undefined && n < lo) n = lo
        if (hi !== undefined && n > hi) n = hi
        return n
    }
    function setProp(key, val) {
        var next = Object.assign({}, propDraft)
        next[key] = String(val)
        propDraft = next
        propRev++
    }

    function insertMotdToken(tok) {
        var pos = motdEditorArea.cursorPosition
        var txt = motdEditorArea.text
        motdEditorArea.text = txt.slice(0, pos) + tok + txt.slice(pos)
        motdEditorArea.cursorPosition = pos + tok.length
        motdEditorArea.forceActiveFocus()
    }

    function loadFromBackend() {
        var c = blaze.selectedServerConfig || {}
        var p = blaze.selectedServerProperties || {}
        var copy = {}
        var keys = Object.keys(p)
        for (var i = 0; i < keys.length; ++i) copy[keys[i]] = String(p[keys[i]])
        propDraft = copy
        propRev++

        srvNameField.text = c.name || ""
        motdEditorArea.text = copy["motd"] !== undefined ? copy["motd"] : (c.motd || "")
        srvRamSlider.value = c.ramMb || 4096
        srvRamAllocMode = c.ramAllocationMode || "progressive"
        srvJvmPreset = c.jvmPreset || "aikar"
        srvCustomJvmField.text = c.customJvmArgs || ""
        eulaAcceptedDraft = (c.eulaAccepted !== undefined) ? Boolean(c.eulaAccepted) : true
        networkModeDraft = c.networkMode || (c.playitAutoStart ? "playit" : "localhost")
        wasPortForwardOriginally = (networkModeDraft === "port_forward")
        pfRiskAcceptedDraft = wasPortForwardOriginally
        playitAutoStartDraft = (networkModeDraft === "playit")
        confirmingPlayitUnlink = false

        var gmIdx = gamemodeValues.indexOf(String(copy["gamemode"] || "survival").toLowerCase())
        gmCombo.currentIndex = gmIdx >= 0 ? gmIdx : 0
        var diffIdx = difficultyValues.indexOf(String(copy["difficulty"] || "normal").toLowerCase())
        diffCombo.currentIndex = diffIdx >= 0 ? diffIdx : 2
        var ltIdx = levelTypeValues.indexOf(String(copy["level-type"] || "minecraft:normal").toLowerCase())
        ltCombo.currentIndex = ltIdx >= 0 ? ltIdx : 0
        var opIdx = opLevelValues.indexOf(String(copy["op-permission-level"] || "4"))
        opLvlCombo.currentIndex = opIdx >= 0 ? opIdx : 3
        var fnIdx = opLevelValues.indexOf(String(copy["function-permission-level"] || "2"))
        fnLvlCombo.currentIndex = fnIdx >= 0 ? fnIdx : 1
        var rcIdx = compressionValues.indexOf(String(copy["region-file-compression"] || "deflate").toLowerCase())
        compCombo.currentIndex = rcIdx >= 0 ? rcIdx : 0

        viewDistSlider.value = pInt("view-distance", 10, 3, 32)
        simDistSlider.value = pInt("simulation-distance", 10, 3, 32)
        spawnProtSlider.value = pInt("spawn-protection", 16, 0, 64)
        entityRangeSlider.value = pInt("entity-broadcast-range-percentage", 100, 10, 1000)

        editSnapAutoMode = c.snapshotAutoMode || "inherit"
        editSnapMaxAuto = Number(c.snapshotMaxAuto || 0)
        editSnapBackupJarsMode = c.snapshotBackupJarsMode || "inherit"
        editSnapIgnoreMode = c.snapshotIgnoreMode || "inherit"
        var savedPat = c.snapshotIgnorePatterns || ""
        editSnapExtendPatterns = (editSnapIgnoreMode === "extend") ? savedPat : ""
        editSnapCustomPatterns = (editSnapIgnoreMode === "custom" && savedPat.length > 0)
                                 ? savedPat : (blaze.serverSnapshotIgnorePatterns || "")
        srvSnapIgnoreEdit.text = (editSnapIgnoreMode === "extend") ? editSnapExtendPatterns : editSnapCustomPatterns
    }

    function openSection(sec) {
        activeSection = sec || "general"
        loadFromBackend()
        if (activeSection === "players" || activeSection === "whitelists") blaze.refreshSelectedServerPlayers()
        if (activeSection === "snapshots") blaze.refreshServerSnapshots()
        if (activeSection === "network") blaze.refreshServerNetworkInfo()
        open()
    }

    function openNetworkWithMode(targetMode) {
        activeSection = "network"
        loadFromBackend()
        blaze.refreshServerNetworkInfo()
        if (targetMode === "playit" || targetMode === "port_forward" || targetMode === "localhost") {
            networkModeDraft = targetMode
            playitAutoStartDraft = (targetMode === "playit")
            if (targetMode === "port_forward" && !wasPortForwardOriginally) {
                pfRiskAcceptedDraft = false
            }
        }
        open()
    }

    function saveAll() {
        var finalProps = Object.assign({}, propDraft)
        finalProps["motd"] = motdEditorArea.text
        finalProps["gamemode"] = gamemodeValues[gmCombo.currentIndex] || "survival"
        finalProps["difficulty"] = difficultyValues[diffCombo.currentIndex] || "normal"
        finalProps["level-type"] = levelTypeValues[ltCombo.currentIndex] || "minecraft:normal"
        finalProps["op-permission-level"] = opLevelValues[opLvlCombo.currentIndex] || "4"
        finalProps["function-permission-level"] = opLevelValues[fnLvlCombo.currentIndex] || "2"
        finalProps["region-file-compression"] = compressionValues[compCombo.currentIndex] || "deflate"
        finalProps["view-distance"] = String(Math.round(viewDistSlider.value))
        finalProps["simulation-distance"] = String(Math.round(simDistSlider.value))
        finalProps["spawn-protection"] = String(Math.round(spawnProtSlider.value))
        finalProps["entity-broadcast-range-percentage"] = String(Math.round(entityRangeSlider.value))

        blaze.saveSelectedServerAllProperties(finalProps, {
            name: srvNameField.text,
            ramMb: Math.round(srvRamSlider.value),
            ramAllocationMode: srvRamAllocMode,
            jvmPreset: srvJvmPreset,
            customJvmArgs: srvCustomJvmField.text,
            eulaAccepted: eulaAcceptedDraft,
            networkMode: networkModeDraft,
            playitAutoStart: (networkModeDraft === "playit")
        })
        blaze.saveSelectedServerSnapshotSettings({
            snapshotAutoMode: editSnapAutoMode,
            snapshotMaxAuto: editSnapMaxAuto,
            snapshotBackupJarsMode: editSnapBackupJarsMode,
            snapshotIgnoreMode: editSnapIgnoreMode,
            snapshotIgnorePatterns: (editSnapIgnoreMode === "inherit") ? "" : srvSnapIgnoreEdit.text
        })
        modal.close()
    }

    FileDialog {
        id: serverIconPicker
        title: "Choose Server Icon (Auto-scaled to 64x64 PNG)"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp)", "All Files (*)"]
        onAccepted: blaze.setSelectedServerIcon(selectedFile)
    }

    component SFieldBg: Rectangle {
        property bool focused: false
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: blaze.themeBgInput
            border.color: parent.focused ? blaze.accentBright : blaze.themeBorder
            border.width: 1
        }
    }

    // Exact theme-aware switch matching SettingsView.qml (square beveled in Volcanic, subtle in Classic, pill in Modern)
    component OreThemeToggle: Rectangle {
        id: otog
        property bool checked: false
        signal toggled(bool newValue)
        Layout.preferredWidth: 46
        Layout.preferredHeight: 26
        Layout.alignment: Qt.AlignVCenter
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? 13 : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? 13 : blaze.themeRadiusControl
            color: otog.checked
                   ? (otogMa.containsMouse ? blaze.accentHover : blaze.accentColor)
                   : (otogMa.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
            border.width: blaze.isModernTheme ? (otog.checked ? 0 : 1) : 1
            border.color: otog.checked ? blaze.accentSoft : blaze.themeBorder
            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on border.color { ColorAnimation { duration: 140 } }
        }

        Rectangle {
            y: blaze.isModernTheme ? 3 : 4
            width: blaze.isModernTheme ? 20 : 18
            height: blaze.isModernTheme ? 20 : 18
            radius: blaze.isModernTheme ? 10 : (blaze.isClassicTheme ? 2 : 0)
            x: otog.checked ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
            color: "#FFFFFF"
            border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
            border.width: blaze.isVolcanicTheme ? 1 : 0
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: otogMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: otog.toggled(!otog.checked)
        }
    }

    component SCheckRow: RowLayout {
        id: crow
        property string propKey: ""
        property string label: ""
        property string hint: ""
        Layout.fillWidth: true
        spacing: 14

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
                text: crow.label
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 12
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            Text {
                visible: crow.hint.length > 0
                text: crow.hint
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        OreThemeToggle {
            checked: modal.pBool(crow.propKey, false)
            onToggled: function(v) { modal.setProp(crow.propKey, v ? "true" : "false") }
        }
    }

    component STextProp: ColumnLayout {
        id: stp
        property string propKey: ""
        property string label: ""
        property string placeholder: ""
        Layout.fillWidth: true
        spacing: 4
        Text { text: stp.label; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
        TextField {
            id: stpInput
            Layout.fillWidth: true; implicitHeight: 36
            text: modal.pStr(stp.propKey, "")
            placeholderText: stp.placeholder
            placeholderTextColor: "#5E6578"
            color: blaze.themeTextPrimary
            font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 10
            onTextEdited: modal.setProp(stp.propKey, text)
            background: SFieldBg { focused: stpInput.activeFocus }
        }
    }

    component SSlider: Slider {
        id: ssl
        background: Rectangle {
            x: ssl.leftPadding; y: ssl.topPadding + ssl.availableHeight / 2 - (blaze.isModernTheme ? 3 : 5)
            width: ssl.availableWidth; height: blaze.isModernTheme ? 6 : 10
            radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                Rectangle {
                    width: ssl.visualPosition * parent.width; height: parent.height
                    radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                    color: blaze.accentColor
                }
            }
        }
        handle: Rectangle {
            x: ssl.leftPadding + ssl.visualPosition * (ssl.availableWidth - width)
            y: ssl.topPadding + ssl.availableHeight / 2 - height / 2
            implicitWidth: blaze.isModernTheme ? 16 : 14
            implicitHeight: blaze.isModernTheme ? 16 : 22
            radius: blaze.isModernTheme ? 8 : blaze.themeRadiusControl
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 8 : blaze.themeRadiusControl
                color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1
            }
        }
    }

    Overlay.modal: Rectangle { color: "#C8050608" }
    background: Rectangle {
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // Modal Top Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 40; height: 40; color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2; color: "#0C1018"
                        Image {
                            anchors.fill: parent
                            source: blaze.selectedServerConfig.iconUrl || ""
                            smooth: false
                            fillMode: Image.PreserveAspectCrop
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (blaze.selectedServerConfig.name || "Server") + " - Server Settings"
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 15
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (blaze.selectedServerConfig.platform || "") + " " + (blaze.selectedServerConfig.mcVersion || "") + "  |  Full server.properties & MOTD editor"
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    Layout.alignment: Qt.AlignTop
                    text: ""; iconKind: "close"; variant: "ghost"; implicitWidth: 34; implicitHeight: 34
                    onClicked: modal.close()
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

            // Body: Left Category Sidebar + Right Scrollable Content
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16

                // Left Categories (using pixelFontFamily to honor Volcanic/Classic/Modern themes)
                ColumnLayout {
                    Layout.preferredWidth: 196
                    Layout.fillHeight: true
                    spacing: 4

                    Repeater {
                        model: [
                            { id: "general",     label: "General & MOTD" },
                            { id: "gameplay",    label: "Gameplay & Rules" },
                            { id: "world",       label: "World & Generation" },
                            { id: "performance", label: "Performance & Chunks" },
                            { id: "network",     label: "Network & Ports" },
                            { id: "security",    label: "Security & Packs" },
                            { id: "jvm",         label: "JVM & Memory" },
                            { id: "players",     label: "Players" },
                            { id: "whitelists",  label: "Whitelists" },
                            { id: "snapshots",   label: "Snapshots" }
                        ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: blaze.themeRadiusControl
                            readonly property bool isSel: modal.activeSection === modelData.id
                            color: isSel ? blaze.accentTint : (catMouse.containsMouse ? blaze.themeBgCardHover : "transparent")
                            border.color: isSel ? blaze.accentColor : "transparent"
                            border.width: 1

                            Rectangle {
                                visible: parent.isSel
                                width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                color: blaze.accentColor
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left; anchors.leftMargin: 12
                                text: modelData.label
                                color: parent.isSel ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: catMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    modal.activeSection = modelData.id
                                    if (modelData.id === "players" || modelData.id === "whitelists") blaze.refreshSelectedServerPlayers()
                                    if (modelData.id === "snapshots") blaze.refreshServerSnapshots()
                                    if (modelData.id === "network") blaze.refreshServerNetworkInfo()
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                Rectangle { Layout.fillHeight: true; width: 1; color: blaze.themeBorderSubtle }

                // Right Content ScrollView (strictly width-bound to availableWidth so nothing ever clips!)
                ScrollView {
                    id: rightScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    ColumnLayout {
                        width: Math.max(300, rightScroll.availableWidth - 14)
                        spacing: 14

                        // =====================================================
                        // 1. GENERAL & CLEAN RICH MOTD EDITOR
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "general"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "General & MOTD"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                Rectangle {
                                    width: 68; height: 68; color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 2; color: "#0B0E14"
                                        Image {
                                            anchors.fill: parent
                                            source: blaze.selectedServerConfig.iconUrl || ""
                                            smooth: false
                                            fillMode: Image.PreserveAspectCrop
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Text { text: "SERVER NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField {
                                            id: srvNameField; Layout.fillWidth: true; implicitHeight: 36
                                            color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 12; leftPadding: 10
                                            background: SFieldBg { focused: srvNameField.activeFocus }
                                        }
                                        TactileButton { text: "Change Icon"; variant: "ghost"; fontSize: 10; implicitHeight: 36; onClicked: serverIconPicker.open() }
                                        TactileButton {
                                            visible: Boolean(blaze.selectedServerConfig.hasCustomIcon)
                                            text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 36
                                            onClicked: blaze.clearSelectedServerIcon()
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                            // Live In-Game Minecraft Multiplayer Preview
                            Text { text: "LIVE IN-GAME PREVIEW"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 80
                                radius: blaze.themeRadiusCard
                                color: "#101218"
                                border.color: blaze.themeBorderStrong
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 12

                                    Rectangle {
                                        width: 60; height: 60; color: "#090B10"; border.color: blaze.themeBorder; border.width: 1
                                        Image {
                                            anchors.fill: parent; anchors.margins: 1
                                            source: blaze.selectedServerConfig.iconUrl || ""
                                            smooth: false
                                            fillMode: Image.PreserveAspectCrop
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 4

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                text: srvNameField.text.length > 0 ? srvNameField.text : "Minecraft Server"
                                                color: "#FFFFFF"
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 13
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                text: (blaze.serverOnlinePlayers ? blaze.serverOnlinePlayers.length : 0) + "/" + modal.pStr("max-players", "20")
                                                color: "#AAAAAA"
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 11
                                            }
                                            Row {
                                                spacing: 2
                                                Layout.alignment: Qt.AlignVCenter
                                                Repeater {
                                                    model: [4, 7, 10, 13, 16]
                                                    delegate: Rectangle {
                                                        width: 3; height: modelData
                                                        y: 16 - modelData
                                                        color: "#55FF55"
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            textFormat: Text.RichText
                                            text: modal.mcMotdToHtml(motdEditorArea.text)
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 12
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }

                            // Clean Compact Wrapping Toolbar (Colors Popover + Symbols Popover + Style buttons — zero overflow!)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Text { text: "MOTD EDITOR (SUPPORTS \u00A7, &, \\n AND ASCII/UNICODE)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    // Colors Picker Popover Button
                                    Item {
                                        width: colorPickBtn.implicitWidth
                                        height: 30
                                        TactileButton {
                                            id: colorPickBtn
                                            text: "Color \u25BE"
                                            variant: "primary"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: colorSwatchPopup.open()
                                        }
                                        Popup {
                                            id: colorSwatchPopup
                                            y: 34
                                            padding: 10
                                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                            background: Rectangle {
                                                color: blaze.themeBgFrame
                                                Rectangle {
                                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusCard
                                                    color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                                }
                                            }
                                            contentItem: Item {
                                                implicitWidth: colorGrid.implicitWidth
                                                implicitHeight: colorGrid.implicitHeight
                                                GridLayout {
                                                    id: colorGrid
                                                    columns: 4
                                                    columnSpacing: 6
                                                    rowSpacing: 6
                                                    Repeater {
                                                        model: modal.mcColors
                                                        delegate: Rectangle {
                                                            width: 44; height: 28
                                                            radius: blaze.themeRadiusControl
                                                            color: modelData.hex
                                                            border.color: cswMa.containsMouse ? "#FFFFFF" : blaze.themeBgFrame
                                                            border.width: cswMa.containsMouse ? 2 : 1
                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: "\u00A7" + modelData.code
                                                                color: (modelData.code === "f" || modelData.code === "e" || modelData.code === "a" || modelData.code === "b" || modelData.code === "7") ? "#111111" : "#FFFFFF"
                                                                font.family: blaze.monoFontFamily; font.pixelSize: 10; font.weight: Font.Bold
                                                            }
                                                            MouseArea {
                                                                id: cswMa
                                                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: { modal.insertMotdToken("\u00A7" + modelData.code); colorSwatchPopup.close() }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Symbols Picker Popover Button
                                    Item {
                                        width: symPickBtn.implicitWidth
                                        height: 30
                                        TactileButton {
                                            id: symPickBtn
                                            text: "Symbols \u25BE"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: symPickerPopup.open()
                                        }
                                        Popup {
                                            id: symPickerPopup
                                            y: 34
                                            padding: 10
                                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                            background: Rectangle {
                                                color: blaze.themeBgFrame
                                                Rectangle {
                                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusCard
                                                    color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                                }
                                            }
                                            contentItem: Item {
                                                implicitWidth: symGrid.implicitWidth
                                                implicitHeight: symGrid.implicitHeight
                                                GridLayout {
                                                    id: symGrid
                                                    columns: 5
                                                    columnSpacing: 5
                                                    rowSpacing: 5
                                                    Repeater {
                                                        model: modal.asciiSymbols
                                                        delegate: Rectangle {
                                                            width: 32; height: 28
                                                            radius: blaze.themeRadiusControl
                                                            color: smMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                                            border.color: smMa.containsMouse ? blaze.accentSoft : blaze.themeBorder
                                                            border.width: 1
                                                            Text {
                                                                anchors.centerIn: parent
                                                                text: modelData
                                                                color: blaze.themeTextPrimary
                                                                font.family: blaze.monoFontFamily; font.pixelSize: 12
                                                            }
                                                            MouseArea {
                                                                id: smMa
                                                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: { modal.insertMotdToken(modelData); symPickerPopup.close() }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    TactileButton { text: "B"; variant: "ghost"; fontSize: 10; implicitWidth: 34; implicitHeight: 30; onClicked: modal.insertMotdToken("\u00A7l") }
                                    TactileButton { text: "I"; variant: "ghost"; fontSize: 10; implicitWidth: 34; implicitHeight: 30; onClicked: modal.insertMotdToken("\u00A7o") }
                                    TactileButton { text: "U"; variant: "ghost"; fontSize: 10; implicitWidth: 34; implicitHeight: 30; onClicked: modal.insertMotdToken("\u00A7n") }
                                    TactileButton { text: "S"; variant: "ghost"; fontSize: 10; implicitWidth: 34; implicitHeight: 30; onClicked: modal.insertMotdToken("\u00A7m") }
                                    TactileButton { text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: modal.insertMotdToken("\u00A7r") }
                                    TactileButton { text: "Line 2"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: modal.insertMotdToken("\n") }
                                    TactileButton {
                                        text: "& -> \u00A7"; variant: "ghost"; fontSize: 10; implicitHeight: 30
                                        onClicked: motdEditorArea.text = motdEditorArea.text.replace(/&([0-9a-fk-orA-FK-OR])/g, "\u00A7$1")
                                    }
                                }

                                // Custom Raw MOTD Text Box
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 84
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusControl
                                        color: blaze.themeBgInput
                                        border.color: motdEditorArea.activeFocus ? blaze.accentBright : blaze.themeBorder
                                        border.width: 1
                                    }
                                    ScrollView {
                                        anchors.fill: parent; anchors.margins: 6; clip: true
                                        TextArea {
                                            id: motdEditorArea
                                            wrapMode: TextArea.Wrap
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 12
                                            placeholderText: "Example: \u00A76\u00A7l\u2605 Blaze Survival \u2605\n\u00A77\u00BB Season 1 | Friendly SMP"
                                            placeholderTextColor: "#5E6578"
                                            background: null
                                            onTextChanged: modal.setProp("motd", text)
                                        }
                                    }
                                }

                                Text {
                                    text: "Automatically escapes \u00A7 and Unicode characters as \\uXXXX in server.properties so Minecraft displays colors properly."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 10
                                    wrapMode: Text.WordWrap; Layout.fillWidth: true
                                }
                            }
                        }

                        // =====================================================
                        // 2. GAMEPLAY & RULES
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "gameplay"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "Gameplay & Rules"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                OreComboBox { id: gmCombo; Layout.fillWidth: true; implicitHeight: 46; label: "GAMEMODE"; model: modal.gamemodeLabels }
                                OreComboBox { id: diffCombo; Layout.fillWidth: true; implicitHeight: 46; label: "DIFFICULTY"; model: modal.difficultyLabels }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                OreComboBox { id: opLvlCombo; Layout.fillWidth: true; implicitHeight: 46; label: "OP PERMISSION LEVEL"; model: modal.opLevelLabels }
                                OreComboBox { id: fnLvlCombo; Layout.fillWidth: true; implicitHeight: 46; label: "FUNCTION PERMISSION LEVEL"; model: modal.opLevelLabels }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "SPAWN PROTECTION RADIUS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9; Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(spawnProtSlider.value) === 0 ? "Off (0)" : (Math.round(spawnProtSlider.value) + " blocks")
                                        color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                    }
                                }
                                SSlider { id: spawnProtSlider; Layout.fillWidth: true; from: 0; to: 64; stepSize: 1; value: 16 }
                            }

                            STextProp { propKey: "player-idle-timeout"; label: "PLAYER IDLE TIMEOUT (MINUTES, 0 = DISABLED)"; placeholder: "0" }

                            SCheckRow { propKey: "pvp"; label: "Enable PvP"; hint: "Allow players to damage each other." }
                            SCheckRow { propKey: "force-gamemode"; label: "Force Gamemode on Join"; hint: "Reset every player to the default gamemode on login." }
                            SCheckRow { propKey: "hardcore"; label: "Hardcore Mode"; hint: "Locks difficulty to Hard and switches dead players to Spectator." }
                            SCheckRow { propKey: "allow-flight"; label: "Allow Flight"; hint: "Prevents modded jetpacks, elytra, or lag spikes from kicking players." }
                            SCheckRow { propKey: "allow-nether"; label: "Allow Nether"; hint: "Enable Nether portals and dimension." }
                            SCheckRow { propKey: "enable-command-block"; label: "Enable Command Blocks"; hint: "Allow command blocks to execute commands." }
                            SCheckRow { propKey: "generate-structures"; label: "Generate Structures"; hint: "Villages, strongholds, temples, and monuments." }
                            SCheckRow { propKey: "spawn-monsters"; label: "Spawn Monsters"; hint: "Enable hostile mob spawning." }
                            SCheckRow { propKey: "spawn-animals"; label: "Spawn Animals"; hint: "Enable passive animal spawning." }
                            SCheckRow { propKey: "spawn-npcs"; label: "Spawn Villagers / NPCs"; hint: "Enable villager spawning." }
                            SCheckRow { propKey: "broadcast-console-to-ops"; label: "Broadcast Console to OPs"; hint: "Send console command outputs to online operators." }
                            SCheckRow { propKey: "broadcast-rcon-to-ops"; label: "Broadcast RCON to OPs"; hint: "Send RCON command outputs to online operators." }
                        }

                        // =====================================================
                        // 3. WORLD & GENERATION
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "world"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "World & Generation"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "level-name"; label: "WORLD FOLDER NAME (level-name)"; placeholder: "world" }
                                STextProp { propKey: "level-seed"; label: "WORLD SEED (level-seed)"; placeholder: "Random if blank" }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                OreComboBox { id: ltCombo; Layout.fillWidth: true; implicitHeight: 46; label: "LEVEL TYPE"; model: modal.levelTypeLabels }
                                OreComboBox { id: compCombo; Layout.fillWidth: true; implicitHeight: 46; label: "REGION FILE COMPRESSION"; model: modal.compressionLabels }
                            }

                            STextProp { propKey: "generator-settings"; label: "GENERATOR SETTINGS (JSON)"; placeholder: "{}" }
                            STextProp { propKey: "max-world-size"; label: "MAX WORLD BORDER RADIUS (1 - 29999984)"; placeholder: "29999984" }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "initial-enabled-packs"; label: "INITIAL ENABLED DATAPACKS"; placeholder: "vanilla" }
                                STextProp { propKey: "initial-disabled-packs"; label: "INITIAL DISABLED DATAPACKS"; placeholder: "" }
                            }
                        }

                        // =====================================================
                        // 4. PERFORMANCE & CHUNKS
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "performance"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "Performance & Chunks"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "VIEW DISTANCE (OFFICIAL MC RANGE 3-32)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9; Layout.fillWidth: true }
                                    Text { text: Math.round(viewDistSlider.value) + " chunks"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                                }
                                SSlider { id: viewDistSlider; Layout.fillWidth: true; from: 3; to: 32; stepSize: 1; value: 10 }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "SIMULATION DISTANCE (OFFICIAL MC RANGE 3-32)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9; Layout.fillWidth: true }
                                    Text { text: Math.round(simDistSlider.value) + " chunks"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                                }
                                SSlider { id: simDistSlider; Layout.fillWidth: true; from: 3; to: 32; stepSize: 1; value: 10 }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "ENTITY BROADCAST RANGE (10% - 1000%)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9; Layout.fillWidth: true }
                                    Text { text: Math.round(entityRangeSlider.value) + "%"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                                }
                                SSlider { id: entityRangeSlider; Layout.fillWidth: true; from: 10; to: 1000; stepSize: 10; value: 100 }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "max-tick-time"; label: "WATCHDOG MAX TICK TIME (MS, -1 = OFF)"; placeholder: "60000" }
                                STextProp { propKey: "pause-when-empty-seconds"; label: "PAUSE WHEN EMPTY (SECONDS, 0 = OFF)"; placeholder: "60" }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "network-compression-threshold"; label: "NETWORK COMPRESSION THRESHOLD (BYTES)"; placeholder: "256" }
                                STextProp { propKey: "rate-limit"; label: "PACKET RATE LIMIT (0 = UNLIMITED)"; placeholder: "0" }
                            }
                            STextProp { propKey: "max-chained-neighbor-updates"; label: "MAX CHAINED NEIGHBOR UPDATES"; placeholder: "1000000" }
                            STextProp { propKey: "bug-report-link"; label: "BUG REPORT LINK (OPTIONAL)"; placeholder: "" }

                            SCheckRow { propKey: "sync-chunk-writes"; label: "Sync Chunk Writes"; hint: "Synchronous disk writes protect chunks against power loss." }
                            SCheckRow { propKey: "use-native-transport"; label: "Use Native Transport"; hint: "Linux epoll packet optimization." }
                        }

                        // =====================================================
                        // 5. NETWORK, PORTS & QUERIES
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "network"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "Network, Ports & Remote Access"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            // Server Access / Connection Mode Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: playitSettingsCol.implicitHeight + 22
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgInput
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                }

                                ColumnLayout {
                                    id: playitSettingsCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: "SERVER ACCESS / CONNECTION MODE"
                                            color: blaze.accentSoft
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 10
                                            Layout.fillWidth: true
                                        }
                                        Rectangle {
                                            visible: modal.networkModeDraft === "playit"
                                            implicitWidth: plLinkLbl.implicitWidth + 12
                                            implicitHeight: 18
                                            radius: blaze.themeRadiusSmall
                                            color: blaze.serverTunnelLinked ? "#12291B" : blaze.themeBgPopup
                                            border.color: blaze.serverTunnelLinked ? "#27B85A" : blaze.themeBorderStrong
                                            border.width: 1
                                            Text {
                                                id: plLinkLbl
                                                anchors.centerIn: parent
                                                text: blaze.serverTunnelLinked ? (blaze.serverTunnelIsGuest ? "LINKED (GUEST)" : "LINKED") : "NOT LINKED"
                                                color: blaze.serverTunnelLinked ? "#5CE083" : blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TactileButton {
                                            Layout.fillWidth: true
                                            text: "playit.gg"
                                            variant: modal.networkModeDraft === "playit" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 34
                                            onClicked: {
                                                modal.networkModeDraft = "playit"
                                                modal.playitAutoStartDraft = true
                                            }
                                        }
                                        TactileButton {
                                            Layout.fillWidth: true
                                            text: "Port Forwarding"
                                            variant: modal.networkModeDraft === "port_forward" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 34
                                            onClicked: {
                                                modal.networkModeDraft = "port_forward"
                                                modal.playitAutoStartDraft = false
                                                if (!modal.wasPortForwardOriginally) modal.pfRiskAcceptedDraft = false
                                            }
                                        }
                                        TactileButton {
                                            Layout.fillWidth: true
                                            text: "Localhost"
                                            variant: modal.networkModeDraft === "localhost" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 34
                                            onClicked: {
                                                modal.networkModeDraft = "localhost"
                                                modal.playitAutoStartDraft = false
                                            }
                                        }
                                    }

                                    Text {
                                        visible: modal.networkModeDraft !== "port_forward"
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: modal.networkModeDraft === "playit"
                                              ? "playit.gg starts and stops automatically with this server. You can also manually start or stop the agent anytime from the server's three-dot (...) menu."
                                              : "Private server for this PC (localhost:" + modal.pStr("server-port", "25565") + ") and devices on your same Wi-Fi/LAN."
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                    }

                                    // Port Forwarding Risk & No-Liability Consent Box
                                    Rectangle {
                                        visible: modal.networkModeDraft === "port_forward"
                                        Layout.fillWidth: true
                                        implicitHeight: settingsPfWarnCol.implicitHeight + 18
                                        radius: blaze.themeRadiusControl
                                        color: "#241712"
                                        border.color: "#D9772B"
                                        border.width: 1

                                        ColumnLayout {
                                            id: settingsPfWarnCol
                                            anchors.fill: parent
                                            anchors.margins: 9
                                            spacing: 6
                                            Text {
                                                Layout.fillWidth: true
                                                text: "SECURITY WARNING — PORT FORWARDING EXPOSES YOUR HOME IP"
                                                color: "#FFAE63"
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 9
                                                wrapMode: Text.WordWrap
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: "Port forwarding is high risk if shared with strangers. Anyone given your address receives your real home public IP, which can lead to DDoS attacks knocking your home internet offline, approximate location lookup, and automated port-scanning/griefing bots. Your public IP is kept hidden in the address bar (still copyable). Blaze Launcher and its developers are not responsible or liable for any attacks, outages, IP exposure, or damages — use playit.gg instead for untrusted players."
                                                color: blaze.themeTextSecondary
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 11
                                            }
                                            CheckBox {
                                                id: settingsPfConsentChk
                                                visible: !modal.wasPortForwardOriginally
                                                Layout.fillWidth: true
                                                checked: modal.pfRiskAcceptedDraft
                                                onToggled: modal.pfRiskAcceptedDraft = checked
                                                text: "I understand the risks of exposing my home IP and accept full responsibility (Blaze Launcher is not liable)."
                                                indicator: Rectangle {
                                                    implicitWidth: 18; implicitHeight: 18
                                                    y: parent.height / 2 - height / 2
                                                    color: blaze.themeBgFrame
                                                    Rectangle {
                                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                        radius: blaze.themeRadiusControl
                                                        color: settingsPfConsentChk.checked ? blaze.accentColor : blaze.themeBgPopup
                                                        border.color: settingsPfConsentChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                                                        border.width: 1
                                                        Canvas {
                                                            visible: settingsPfConsentChk.checked
                                                            anchors.centerIn: parent
                                                            width: 10; height: 8
                                                            onPaint: {
                                                                var ctx = getContext("2d")
                                                                ctx.fillStyle = "#FFFFFF"
                                                                ctx.fillRect(0, 4, 2, 2); ctx.fillRect(2, 6, 2, 2)
                                                                ctx.fillRect(4, 4, 2, 2); ctx.fillRect(6, 2, 2, 2); ctx.fillRect(8, 0, 2, 2)
                                                            }
                                                        }
                                                    }
                                                }
                                                contentItem: Text {
                                                    text: settingsPfConsentChk.text
                                                    leftPadding: settingsPfConsentChk.indicator.width + 8
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.uiFontFamily
                                                    font.pixelSize: 11
                                                    wrapMode: Text.WordWrap
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        visible: modal.networkModeDraft === "playit" && Boolean(blaze.selectedServerConfig.playitPublicAddress && blaze.selectedServerConfig.playitPublicAddress.length > 0)
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: "Assigned Address:"
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                        Text {
                                            text: blaze.selectedServerConfig.playitPublicAddress || ""
                                            color: "#5CE083"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                        TactileButton {
                                            text: "Copy"
                                            variant: "ghost"
                                            fontSize: 9
                                            implicitHeight: 26
                                            onClicked: blaze.copyToClipboard(blaze.selectedServerConfig.playitPublicAddress || "")
                                        }
                                    }

                                    RowLayout {
                                        visible: modal.networkModeDraft === "playit" && blaze.serverTunnelLinked
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TactileButton {
                                            visible: !modal.confirmingPlayitUnlink
                                            text: "Unlink / Reset playit.gg Account"
                                            variant: "danger"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: modal.confirmingPlayitUnlink = true
                                        }
                                        TactileButton {
                                            visible: modal.confirmingPlayitUnlink
                                            text: "Confirm Unlink"
                                            variant: "danger"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: {
                                                modal.confirmingPlayitUnlink = false
                                                blaze.resetPlayitAccount()
                                            }
                                        }
                                        TactileButton {
                                            visible: modal.confirmingPlayitUnlink
                                            text: "Cancel"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: modal.confirmingPlayitUnlink = false
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    // LAN & Tailscale Detected Addresses (Localhost & Port Forwarding modes)
                                    ColumnLayout {
                                        id: lanTsSection
                                        readonly property var ni: blaze.serverNetworkInfo || ({})
                                        readonly property string curPort: modal.pStr("server-port", "25565")
                                        visible: modal.networkModeDraft !== "playit" && (String(ni.lanIp || "").length > 0 || String(ni.tailscaleIp || "").length > 0)
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                                        RowLayout {
                                            visible: String(lanTsSection.ni.lanIp || "").length > 0
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text { text: "LAN IPv4:"; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11 }
                                            Text {
                                                text: String(lanTsSection.ni.lanIp || "") + ":" + lanTsSection.curPort
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                                Layout.fillWidth: true
                                            }
                                            TactileButton {
                                                text: "Copy"; variant: "ghost"; fontSize: 9; implicitHeight: 26
                                                onClicked: blaze.copyToClipboard(String(lanTsSection.ni.lanIp || "") + ":" + lanTsSection.curPort)
                                            }
                                        }

                                        RowLayout {
                                            visible: String(lanTsSection.ni.tailscaleIp || "").length > 0
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text { text: "Tailscale IP:"; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11 }
                                            Text {
                                                text: String(lanTsSection.ni.tailscaleIp || "") + ":" + lanTsSection.curPort
                                                color: "#7AC2FF"
                                                font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                                Layout.fillWidth: true
                                            }
                                            TactileButton {
                                                text: "Copy"; variant: "ghost"; fontSize: 9; implicitHeight: 26
                                                onClicked: blaze.copyToClipboard(String(lanTsSection.ni.tailscaleIp || "") + ":" + lanTsSection.curPort)
                                            }
                                        }
                                    }

                                    // Proximity Voice Chat UDP Support (auto-detected Simple Voice Chat / Plasmo Voice)
                                    ColumnLayout {
                                        id: voiceChatSection
                                        readonly property var ni: blaze.serverNetworkInfo || ({})
                                        readonly property string vcAddr: String(ni.voiceTunnelAddress || blaze.selectedServerConfig.playitVoiceAddress || "")
                                        visible: Boolean(ni.voiceDetected)
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                text: "PROXIMITY VOICE CHAT DETECTED (" + String(voiceChatSection.ni.voicePluginName || "Voice Chat") + " — UDP " + (voiceChatSection.ni.voiceUdpPort || 24454) + ")"
                                                color: blaze.accentSoft
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 9
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Text {
                                            visible: modal.networkModeDraft === "port_forward"
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            text: "Blaze automatically forwards UDP port " + (voiceChatSection.ni.voiceUdpPort || 24454) + " alongside your Minecraft TCP port via UPnP / NAT-PMP when this server starts."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }

                                        RowLayout {
                                            visible: modal.networkModeDraft === "playit" && voiceChatSection.vcAddr.length > 0
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text { text: "Voice UDP (voice_host):"; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11 }
                                            Text {
                                                text: voiceChatSection.vcAddr
                                                color: "#5CE083"
                                                font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                                Layout.fillWidth: true; elide: Text.ElideRight
                                            }
                                            TactileButton {
                                                text: "Copy"; variant: "ghost"; fontSize: 9; implicitHeight: 26
                                                onClicked: blaze.copyToClipboard(voiceChatSection.vcAddr)
                                            }
                                        }

                                        RowLayout {
                                            visible: modal.networkModeDraft === "playit" && voiceChatSection.vcAddr.length === 0
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: "Optional: create a dedicated playit.gg UDP tunnel for UDP port " + (voiceChatSection.ni.voiceUdpPort || 24454) + " (uses 1 tunnel slot)."
                                                color: blaze.themeTextMuted
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 11
                                            }
                                            BlazeSpinner { visible: Boolean(voiceChatSection.ni.voiceTunnelBusy); size: 16 }
                                            TactileButton {
                                                enabledButton: !Boolean(voiceChatSection.ni.voiceTunnelBusy)
                                                text: Boolean(voiceChatSection.ni.voiceTunnelBusy) ? "Creating..." : "Create Voice UDP Tunnel"
                                                variant: "primary"
                                                fontSize: 9
                                                implicitHeight: 28
                                                onClicked: blaze.createPlayitVoiceTunnel()
                                            }
                                        }

                                        Text {
                                            visible: modal.networkModeDraft === "playit" && String(voiceChatSection.ni.voiceTunnelError || "").length > 0
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            text: String(voiceChatSection.ni.voiceTunnelError || "")
                                            color: "#FF8A96"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "server-ip"; label: "BIND IP ADDRESS (EMPTY = ALL)"; placeholder: "0.0.0.0" }
                                STextProp { propKey: "server-port"; label: "SERVER PORT"; placeholder: "25565" }
                                STextProp { propKey: "max-players"; label: "MAX PLAYERS"; placeholder: "20" }
                            }

                            SCheckRow { propKey: "enable-status"; label: "Enable Status Ping"; hint: "Respond to multiplayer server list status pings." }
                            SCheckRow { propKey: "hide-online-players"; label: "Hide Online Players List"; hint: "Do not send player names in status hover preview." }
                            SCheckRow { propKey: "log-ips"; label: "Log Player IP Addresses"; hint: "Show connecting IPs in server logs." }
                            SCheckRow { propKey: "accepts-transfers"; label: "Accept Server Transfers"; hint: "Allow incoming Minecraft 1.20.5+ transfer packets." }
                            SCheckRow { propKey: "enable-jmx-monitoring"; label: "Enable JMX Monitoring"; hint: "Expose JVM tick-time MBean for profilers." }

                            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                            SCheckRow { propKey: "enable-query"; label: "Enable GameSpy4 Query"; hint: "Expose UDP server query protocol." }
                            STextProp { propKey: "query.port"; label: "QUERY PORT"; placeholder: "25565" }

                            SCheckRow { propKey: "enable-rcon"; label: "Enable RCON Remote Console"; hint: "Allow authenticated remote console connections." }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "rcon.port"; label: "RCON PORT"; placeholder: "25575" }
                                STextProp { propKey: "rcon.password"; label: "RCON PASSWORD"; placeholder: "Set a strong password if RCON is enabled" }
                            }
                        }

                        // =====================================================
                        // 6. SECURITY, WHITELIST & RESOURCE PACK
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "security"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "Security, EULA & Resource Packs"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            SCheckRow { propKey: "online-mode"; label: "Online Mode (Mojang Authentication)"; hint: "Verify every connecting player against Mojang account servers." }
                            SCheckRow { propKey: "white-list"; label: "Enable Whitelist"; hint: "Only allow players listed in whitelist.json to join." }
                            SCheckRow { propKey: "enforce-whitelist"; label: "Enforce Whitelist Immediately"; hint: "Kick non-whitelisted players automatically when whitelist reloads." }
                            SCheckRow { propKey: "enforce-secure-profile"; label: "Enforce Secure Chat Profile"; hint: "Require Mojang-signed public keys for player chat." }
                            SCheckRow { propKey: "prevent-proxy-connections"; label: "Prevent Proxy / VPN Connections"; hint: "Kick players whose ISP/AS differs from Mojang authentication." }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 14
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: "Accept Minecraft EULA (eula.txt)"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 12 }
                                    Text { text: "Required by Mojang to start any Minecraft server."; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11 }
                                }
                                OreThemeToggle {
                                    checked: modal.eulaAcceptedDraft
                                    onToggled: function(v) { modal.eulaAcceptedDraft = v }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                            Text { text: "SERVER RESOURCE PACK & CHAT FILTER"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            STextProp { propKey: "resource-pack"; label: "RESOURCE PACK URL"; placeholder: "https://..." }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "resource-pack-id"; label: "RESOURCE PACK UUID"; placeholder: "Optional UUID" }
                                STextProp { propKey: "resource-pack-sha1"; label: "RESOURCE PACK SHA-1"; placeholder: "Optional 40-char SHA-1" }
                            }
                            STextProp { propKey: "resource-pack-prompt"; label: "RESOURCE PACK PROMPT MESSAGE"; placeholder: "Optional message shown to joining players" }
                            SCheckRow { propKey: "require-resource-pack"; label: "Require Resource Pack"; hint: "Disconnect players who decline the server resource pack." }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                STextProp { propKey: "text-filtering-config"; label: "TEXT FILTERING CONFIG"; placeholder: "" }
                                STextProp { propKey: "text-filtering-version"; label: "TEXT FILTERING VERSION (0 or 1)"; placeholder: "0" }
                            }
                        }

                        // =====================================================
                        // 7. JVM & MEMORY
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "jvm"
                            Layout.fillWidth: true
                            spacing: 12

                            Text { text: "JVM Memory & GC Tuning"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14 }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "ALLOCATED SERVER MEMORY (MAX)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                Text { text: Math.round(srvRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                            }
                            SSlider { id: srvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096 }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text { text: "RAM ALLOCATION MODE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    TactileButton {
                                        text: "Progressive (On Demand)"
                                        variant: modal.srvRamAllocMode === "progressive" ? "primary" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: modal.srvRamAllocMode = "progressive"
                                    }
                                    TactileButton {
                                        text: "All at Once (Pre-Allocate)"
                                        variant: modal.srvRamAllocMode === "all_in" ? "primary" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: modal.srvRamAllocMode = "all_in"
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: modal.srvRamAllocMode === "all_in"
                                          ? ("Pre-allocates the full " + Math.round(srvRamSlider.value) + " MB at startup (-Xms = -Xmx + AlwaysPreTouch) to minimize GC spikes.")
                                          : ("Starts at 512 MB (-Xms512M) and grows dynamically up to " + Math.round(srvRamSlider.value) + " MB (-Xmx) only as the server needs it.")
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                }
                            }

                            Text { text: "GC FLAGS PRESET"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            Flow {
                                Layout.fillWidth: true; spacing: 6
                                Repeater {
                                    model: [
                                        { id: "aikar", label: "Aikar's Flags (Recommended)" },
                                        { id: "zgc", label: "Generational ZGC (Java 21+)" },
                                        { id: "g1gc", label: "Default G1GC" },
                                        { id: "custom", label: "Custom Only" }
                                    ]
                                    delegate: TactileButton {
                                        text: modelData.label
                                        variant: modal.srvJvmPreset === modelData.id ? "primary" : "ghost"
                                        fontSize: 10; implicitHeight: 32
                                        onClicked: modal.srvJvmPreset = modelData.id
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: "EXTRA / CUSTOM JVM ARGS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvCustomJvmField; Layout.fillWidth: true; implicitHeight: 38
                                    placeholderText: "Optional extra JVM arguments..."
                                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: SFieldBg { focused: srvCustomJvmField.activeFocus }
                                }
                            }
                        }

                        // =====================================================
                        // 8. PLAYERS (History from usercache.json + 3-dot Menu: Op / Ban / Whitelist)
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "players"
                            Layout.fillWidth: true
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Players"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14; Layout.fillWidth: true }
                                TactileButton { text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: blaze.refreshSelectedServerPlayers() }
                            }

                            Text {
                                text: "Players who have joined this server before (loaded from usercache.json & live sessions)."
                                color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                            }

                            TextField {
                                id: playerSearchField
                                Layout.fillWidth: true; implicitHeight: 36
                                placeholderText: "Search players by username..."
                                placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                onTextChanged: modal.playerFilterText = text
                                background: SFieldBg { focused: playerSearchField.activeFocus }
                            }

                            Rectangle {
                                visible: modal.filteredKnownPlayers().length === 0
                                Layout.fillWidth: true
                                implicitHeight: 96
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                    color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "No players have joined this server yet."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                                }
                            }

                            Repeater {
                                model: modal.filteredKnownPlayers()
                                delegate: Rectangle {
                                    id: plRowCard
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    color: blaze.themeBgFrame
                                    readonly property bool pOnline: Boolean(modelData.isOnline)
                                    readonly property bool pOp: Boolean(modelData.isOp)
                                    readonly property bool pWl: Boolean(modelData.isWhitelisted)
                                    readonly property bool pBan: Boolean(modelData.isBanned)

                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: plRowCard.pBan ? "#1D1116" : blaze.themeBgInput
                                        border.color: plRowCard.pOnline ? "#2A7A4B" : blaze.themeBorder
                                        border.width: 1
                                    }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8

                                        Rectangle {
                                            width: 8; height: 8; radius: blaze.isModernTheme ? 4 : 0
                                            color: plRowCard.pOnline ? "#3BE382" : "#444C63"
                                        }

                                        Text {
                                            text: modelData.name || ""
                                            color: plRowCard.pBan ? "#FF9AA4" : blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily; font.pixelSize: 12; font.weight: Font.Bold
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: plRowCard.pOnline
                                            implicitWidth: 50; implicitHeight: 18; radius: blaze.themeRadiusSmall; color: "#122B1C"; border.color: "#29D66B"; border.width: 1
                                            Text { anchors.centerIn: parent; text: "ONLINE"; color: "#5AF094"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                        }
                                        Rectangle {
                                            visible: plRowCard.pOp
                                            implicitWidth: 32; implicitHeight: 18; radius: blaze.themeRadiusSmall; color: "#2D220E"; border.color: "#D99B2B"; border.width: 1
                                            Text { anchors.centerIn: parent; text: "OP"; color: "#FFCA63"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                        }
                                        Rectangle {
                                            visible: plRowCard.pWl
                                            implicitWidth: 68; implicitHeight: 18; radius: blaze.themeRadiusSmall; color: blaze.accentTint; border.color: blaze.accentBorderMuted; border.width: 1
                                            Text { anchors.centerIn: parent; text: "WHITELIST"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                        }
                                        Rectangle {
                                            visible: plRowCard.pBan
                                            implicitWidth: 52; implicitHeight: 18; radius: blaze.themeRadiusSmall; color: "#321319"; border.color: "#E05263"; border.width: 1
                                            Text { anchors.centerIn: parent; text: "BANNED"; color: "#FF7C88"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                        }

                                        // 3-dot Menu with exact 3 options: Op, Ban, Add/Remove from Whitelist
                                        Item {
                                            implicitWidth: 32; implicitHeight: 30
                                            TactileButton {
                                                id: plDotsBtn
                                                anchors.fill: parent
                                                text: ""; iconKind: "dots"; variant: "ghost"; implicitHeight: 30
                                                onClicked: plMenuPopup.open()
                                            }
                                            Popup {
                                                id: plMenuPopup
                                                x: plDotsBtn.width - width
                                                y: plDotsBtn.height + 4
                                                width: 210
                                                padding: 6
                                                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                                background: Rectangle {
                                                    color: blaze.themeBgFrame
                                                    Rectangle {
                                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                        radius: blaze.themeRadiusCard
                                                        color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                                    }
                                                }
                                                contentItem: Item {
                                                    implicitWidth: 198
                                                    implicitHeight: plMenuCol.implicitHeight
                                                    ColumnLayout {
                                                        id: plMenuCol
                                                        anchors.fill: parent; spacing: 2

                                                        // Option 1: Op / Remove Op
                                                        Rectangle {
                                                            Layout.fillWidth: true; implicitHeight: 32; radius: blaze.themeRadiusControl
                                                            color: opOptMa.containsMouse ? blaze.themeBgCardHover : "transparent"
                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                                text: plRowCard.pOp ? "Remove Op" : "Op"
                                                                color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                                            }
                                                            MouseArea {
                                                                id: opOptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    plMenuPopup.close()
                                                                    blaze.serverPlayerAction(plRowCard.pOp ? "deop" : "op", modelData.name)
                                                                }
                                                            }
                                                        }

                                                        // Option 2: Ban / Unban
                                                        Rectangle {
                                                            Layout.fillWidth: true; implicitHeight: 32; radius: blaze.themeRadiusControl
                                                            color: banOptMa.containsMouse ? "#35171D" : "transparent"
                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                                text: plRowCard.pBan ? "Unban" : "Ban"
                                                                color: plRowCard.pBan ? "#6CF5A8" : "#FF7C88"; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                                            }
                                                            MouseArea {
                                                                id: banOptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    plMenuPopup.close()
                                                                    blaze.serverPlayerAction(plRowCard.pBan ? "pardon" : "ban", modelData.name)
                                                                }
                                                            }
                                                        }

                                                        // Option 3: Add / Remove from Whitelist
                                                        Rectangle {
                                                            Layout.fillWidth: true; implicitHeight: 32; radius: blaze.themeRadiusControl
                                                            color: wlOptMa.containsMouse ? blaze.themeBgCardHover : "transparent"
                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                                text: plRowCard.pWl ? "Remove from Whitelist" : "Add to Whitelist"
                                                                color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                                            }
                                                            MouseArea {
                                                                id: wlOptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    plMenuPopup.close()
                                                                    blaze.serverPlayerAction(plRowCard.pWl ? "whitelist_remove" : "whitelist_add", modelData.name)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 9. WHITELISTS (Dedicated Tab)
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "whitelists"
                            Layout.fillWidth: true
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Whitelists"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14; Layout.fillWidth: true }
                                TactileButton { text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: blaze.refreshSelectedServerPlayers() }
                            }

                            SCheckRow { propKey: "white-list"; label: "Enable Whitelist"; hint: "Restrict server access strictly to whitelisted players." }
                            SCheckRow { propKey: "enforce-whitelist"; label: "Enforce Whitelist Immediately"; hint: "Kick players who are removed from the whitelist while online." }

                            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                TextField {
                                    id: wlAddUserField
                                    Layout.fillWidth: true; implicitHeight: 36
                                    placeholderText: "Enter Minecraft username to whitelist..."
                                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                    onAccepted: {
                                        if (text.trim().length > 0) {
                                            blaze.serverPlayerAction("whitelist_add", text)
                                            text = ""
                                        }
                                    }
                                    background: SFieldBg { focused: wlAddUserField.activeFocus }
                                }
                                TactileButton {
                                    text: "+ Add to Whitelist"; variant: "emerald"; fontSize: 10; implicitHeight: 36
                                    enabledButton: wlAddUserField.text.trim().length > 0
                                    onClicked: { blaze.serverPlayerAction("whitelist_add", wlAddUserField.text); wlAddUserField.text = "" }
                                }
                            }

                            Text {
                                text: "WHITELISTED PLAYERS (" + ((blaze.serverPlayersState.whitelist || []).length) + ")"
                                color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 9
                            }

                            Rectangle {
                                visible: (blaze.serverPlayersState.whitelist || []).length === 0
                                Layout.fillWidth: true; implicitHeight: 72
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                    color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "No players in whitelist.json yet."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                                }
                            }

                            Repeater {
                                model: blaze.serverPlayersState.whitelist || []
                                delegate: Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 42
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusControl
                                        color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                        Text { text: modelData.name || ""; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
                                        TactileButton { text: "Remove"; variant: "ghost"; fontSize: 9; implicitHeight: 26; onClicked: blaze.serverPlayerAction("whitelist_remove", modelData.name) }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 10. SNAPSHOTS (1:1 Pixel Match with InstanceDetailModal.qml)
                        // =====================================================
                        ColumnLayout {
                            visible: modal.activeSection === "snapshots"
                            Layout.fillWidth: true
                            spacing: 14

                            Text {
                                text: "Server Snapshot Settings"
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                            }

                            Text {
                                text: "Override global server snapshot rules for this server. Currently storing " +
                                      ((blaze.serverSnapshots || []).length) + " snapshot" + (((blaze.serverSnapshots || []).length === 1) ? "" : "s") +
                                      ((blaze.serverSnapshotsStorageLabel || "").length > 0 ? (" (" + blaze.serverSnapshotsStorageLabel + ")") : "") + "."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: srvSnapCardCol.implicitHeight + 28
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCardAlt
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                }

                                ColumnLayout {
                                    id: srvSnapCardCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 14

                                    // Auto-snapshot override
                                    OreComboBox {
                                        id: srvSnapAutoCombo
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        label: "AUTO-SNAPSHOT BEFORE UPDATES"
                                        readonly property var keys: ["inherit", "always", "never"]
                                        readonly property var labels: ["Inherit Global", "Always Enable", "Disable for Server"]
                                        model: labels
                                        currentIndex: Math.max(0, keys.indexOf(modal.editSnapAutoMode))
                                        displayValue: labels[Math.max(0, keys.indexOf(modal.editSnapAutoMode))]
                                        onActivated: function(idx) {
                                            if (idx >= 0 && idx < keys.length) modal.editSnapAutoMode = keys[idx]
                                        }
                                    }

                                    // JAR Backup override
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        OreComboBox {
                                            id: srvSnapJarsCombo
                                            Layout.fillWidth: true
                                            implicitHeight: 46
                                            label: "BACKUP PLUGIN & MOD JARS FOR FULL ROLLBACK"
                                            readonly property var keys: ["inherit", "always", "never"]
                                            readonly property var labels: ["Inherit Global", "Always Back Up JARs", "Configs Only"]
                                            model: labels
                                            currentIndex: Math.max(0, keys.indexOf(modal.editSnapBackupJarsMode))
                                            displayValue: labels[Math.max(0, keys.indexOf(modal.editSnapBackupJarsMode))]
                                            onActivated: function(idx) {
                                                if (idx >= 0 && idx < keys.length) modal.editSnapBackupJarsMode = keys[idx]
                                            }
                                        }
                                        Text {
                                            text: "Disabling saves disk space while still snapshotting all configs & scripts."
                                            color: blaze.themeTextDim
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // Auto-snapshot retention override
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        OreComboBox {
                                            id: srvSnapMaxAutoCombo
                                            Layout.fillWidth: true
                                            implicitHeight: 46
                                            label: "MAX AUTO-SNAPSHOTS KEPT"
                                            readonly property var vals: [0, 5, 10, 15, 25, 50]
                                            readonly property var labels: ["Inherit Global", "5", "10", "15", "25", "50"]
                                            model: labels
                                            currentIndex: Math.max(0, vals.indexOf(modal.editSnapMaxAuto))
                                            displayValue: labels[Math.max(0, vals.indexOf(modal.editSnapMaxAuto))]
                                            onActivated: function(idx) {
                                                if (idx >= 0 && idx < vals.length) modal.editSnapMaxAuto = vals[idx]
                                            }
                                        }
                                        Text {
                                            text: "Manual snapshots are never auto-deleted."
                                            color: blaze.themeTextDim
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                    // Per-server ignore rules (exact InstanceDetailModal.qml buttons & colors!)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Text {
                                            text: "SNAPSHOT IGNORE LIST"
                                            color: blaze.themeTextMuted
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 10
                                        }
                                        Text {
                                            text: "Exclude extra files/folders from this server's snapshots or override the global server ignore list."
                                            color: blaze.themeTextDim
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                        RowLayout {
                                            spacing: 8
                                            TactileButton {
                                                text: "Inherit Global"
                                                variant: modal.editSnapIgnoreMode === "inherit" ? "primary" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: modal.switchSnapIgnoreMode("inherit")
                                            }
                                            TactileButton {
                                                text: "Add to Global"
                                                variant: modal.editSnapIgnoreMode === "extend" ? "emerald" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: modal.switchSnapIgnoreMode("extend")
                                            }
                                            TactileButton {
                                                text: "Custom Override"
                                                variant: modal.editSnapIgnoreMode === "custom" ? "amber" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: modal.switchSnapIgnoreMode("custom")
                                            }
                                        }

                                        Rectangle {
                                            visible: modal.editSnapIgnoreMode !== "inherit"
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 140
                                            color: blaze.themeBgFrame
                                            radius: blaze.themeRadiusControl
                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusControl
                                                color: blaze.themeBgInput
                                                border.color: srvSnapIgnoreEdit.activeFocus ? blaze.accentBright : blaze.themeBorder
                                                border.width: 1
                                                clip: true

                                                Flickable {
                                                    id: srvIgnoreFlick
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    contentWidth: width
                                                    contentHeight: srvSnapIgnoreEdit.implicitHeight
                                                    clip: true
                                                    boundsBehavior: Flickable.StopAtBounds
                                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                                    TextArea {
                                                        id: srvSnapIgnoreEdit
                                                        width: srvIgnoreFlick.width - 10
                                                        height: Math.max(srvIgnoreFlick.height, implicitHeight)
                                                        placeholderText: "# One .gitignore pattern per line, e.g.\nplugins/dynmap/**\n!plugins/dynmap/configuration.txt"
                                                        placeholderTextColor: blaze.themeTextDim
                                                        color: blaze.themeTextPrimary
                                                        selectionColor: blaze.accentColor
                                                        selectedTextColor: "#FFFFFF"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 11
                                                        wrapMode: TextEdit.NoWrap
                                                        background: null
                                                        padding: 4
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item { implicitHeight: 14 }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

            // Modal Footer
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: "Changes save directly to server.properties (restart running server to apply)."
                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11; Layout.fillWidth: true
                }
                TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; implicitHeight: 38; onClicked: modal.close() }
                TactileButton {
                    text: "Save All Settings"
                    variant: "primary"
                    fontSize: 11; implicitWidth: 180; implicitHeight: 38
                    enabledButton: modal.networkModeDraft !== "port_forward" || modal.wasPortForwardOriginally || modal.pfRiskAcceptedDraft
                    onClicked: modal.saveAll()
                }
            }
        }
    }
}
