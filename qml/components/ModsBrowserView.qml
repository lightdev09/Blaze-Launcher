import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: root
    color: blaze.themeBgPage

    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)
    signal requestPickInstanceInstall(string platform, string projectId, string projectType, string title, string slug, string iconKey, string iconUrl)

    property string activePlatform: "modrinth"
    property string activeType: "mod"
    onActiveTypeChanged: if (visible) blaze.setDiscordUiContext("discover", activeType)
    property string activeSort: "downloads"
    property string activeMcVersion: ""
    property string activeLoader: ""
    property string activeEnvironment: ""
    property var selectedCategories: []
    property bool showCategoriesTray: false
    property int currentPage: 1

    readonly property int activeFilterCount:
        (activeMcVersion.length > 0 ? 1 : 0) +
        ((activeType === "mod" || activeType === "modpack") && activeLoader.length > 0 ? 1 : 0) +
        (activePlatform === "modrinth" && (activeType === "mod" || activeType === "modpack") && activeEnvironment.length > 0 ? 1 : 0) +
        selectedCategories.length

    readonly property var mcVersionFilterOptions: ["Any Version"].concat(blaze.versionOptions)

    readonly property var loaderFilterOptions: [
        { label: "Any Loader", value: "" },
        { label: "Fabric",     value: "fabric" },
        { label: "NeoForge",   value: "neoforge" },
        { label: "Forge",      value: "forge" },
        { label: "Quilt",      value: "quilt" }
    ]

    readonly property var environmentFilterOptions: [
        { label: "Any Side",    value: "" },
        { label: "Client",      value: "client" },
        { label: "Server",      value: "server" },
        { label: "Client Only", value: "client_only" },
        { label: "Server Only", value: "server_only" }
    ]

    readonly property var categoryTagsForType: {
        if (activeType === "modpack") {
            return [
                { label: "Optimization", value: "optimization" },
                { label: "Technology",   value: "technology" },
                { label: "Magic",        value: "magic" },
                { label: "Adventure",    value: "adventure" },
                { label: "Exploration",  value: "exploration" },
                { label: "Quests",       value: "quests" },
                { label: "Combat",       value: "combat" },
                { label: "Multiplayer",  value: "multiplayer" },
                { label: "Vanilla+",     value: "vanilla-like" },
                { label: "Challenging",  value: "challenging" }
            ]
        }
        if (activeType === "resourcepack") {
            return [
                { label: "Vanilla-Like", value: "vanilla-like" },
                { label: "Realistic",    value: "realistic" },
                { label: "Simplistic",   value: "simplistic" },
                { label: "Medieval",     value: "medieval" },
                { label: "Themed",       value: "themed" },
                { label: "Modded",       value: "modded" },
                { label: "Animated",     value: "animated" },
                { label: "Utility",      value: "utility" },
                { label: "Decoration",   value: "decoration" },
                { label: "Combat",       value: "combat" }
            ]
        }
        if (activeType === "shader") {
            return [
                { label: "Realistic",      value: "realistic" },
                { label: "Semi-Realistic", value: "semi-realistic" },
                { label: "Vanilla-Like",   value: "vanilla-like" },
                { label: "Fantasy",        value: "fantasy" },
                { label: "Cartoon",        value: "cartoon" },
                { label: "Atmosphere",     value: "atmosphere" },
                { label: "Bloom",          value: "bloom" },
                { label: "PBR",            value: "pbr" },
                { label: "Path-Tracing",   value: "path-tracing" },
                { label: "Shadows",        value: "shadows" }
            ]
        }
        if (activeType === "datapack") {
            return [
                { label: "Worldgen",     value: "worldgen" },
                { label: "Adventure",    value: "adventure" },
                { label: "Magic",        value: "magic" },
                { label: "Utility",      value: "utility" },
                { label: "Mobs",         value: "mobs" },
                { label: "Storage",      value: "storage" },
                { label: "Optimization", value: "optimization" },
                { label: "Decoration",   value: "decoration" },
                { label: "Equipment",    value: "equipment" },
                { label: "Food",         value: "food" },
                { label: "Cursed",       value: "cursed" },
                { label: "Minigame",     value: "minigame" }
            ]
        }
        return [
            { label: "Optimization",   value: "optimization" },
            { label: "Technology",     value: "technology" },
            { label: "Magic",          value: "magic" },
            { label: "Adventure",      value: "adventure" },
            { label: "Worldgen",       value: "worldgen" },
            { label: "Storage",        value: "storage" },
            { label: "Mobs",           value: "mobs" },
            { label: "Decoration",     value: "decoration" },
            { label: "Equipment",      value: "equipment" },
            { label: "Food",           value: "food" },
            { label: "Library",        value: "library" },
            { label: "Utility",        value: "utility" },
            { label: "Transportation", value: "transportation" },
            { label: "Social",         value: "social" },
            { label: "Economy",        value: "economy" }
        ]
    }

    readonly property var modrinthSortOptions: [
        { label: "Downloads", value: "downloads" },
        { label: "Relevance", value: "relevance" },
        { label: "Release Date", value: "newest" }
    ]

    readonly property var curseforgeSortOptions: [
        { label: "Popularity", value: "popularity" },
        { label: "Featured", value: "featured" },
        { label: "Total Downloads", value: "downloads" },
        { label: "Last Updated", value: "updated" },
        { label: "Release Date", value: "newest" },
        { label: "Name (A-Z)", value: "name" },
        { label: "Author (A-Z)", value: "author" }
    ]

    readonly property var sortOptions: activePlatform === "curseforge" ? curseforgeSortOptions : modrinthSortOptions

    function openWithType(pt) {
        if (activeType !== pt) {
            activeType = pt
            selectedCategories = []
        }
        triggerSearch(1)
    }

    function switchType(pt) {
        if (root.activeType === pt) return
        root.activeType = pt
        root.selectedCategories = []
        triggerSearch(1)
    }

    function switchPlatform(plat) {
        if (root.activePlatform === plat) return
        root.activePlatform = plat
        root.activeSort = (plat === "curseforge") ? "popularity" : "downloads"
        triggerSearch(1)
    }

    function toggleCategoryTag(tagVal) {
        var next = root.selectedCategories.slice()
        var idx = next.indexOf(tagVal)
        if (idx >= 0) next.splice(idx, 1)
        else next.push(tagVal)
        root.selectedCategories = next
        triggerSearch(1)
    }

    function resetFilters() {
        root.activeMcVersion = ""
        root.activeLoader = ""
        root.activeEnvironment = ""
        root.selectedCategories = []
        triggerSearch(1)
    }

    function triggerSearch(page) {
        var targetPage = (page !== undefined && page >= 1) ? page : 1
        root.currentPage = targetPage
        var effLoader = (root.activeType === "mod" || root.activeType === "modpack") ? root.activeLoader : ""
        var effEnv = (root.activePlatform === "modrinth" && (root.activeType === "mod" || root.activeType === "modpack"))
                     ? root.activeEnvironment : ""
        blaze.searchMods(root.activePlatform, searchField.text, root.activeType, root.activeMcVersion, effLoader, root.activeSort, targetPage, root.selectedCategories, effEnv)
        resultsList.positionViewAtBeginning()
    }

    Component.onCompleted: {
        if (blaze.modSearchResults.length === 0 && !blaze.searchBusy) {
            triggerSearch(1)
        }
    }

    onVisibleChanged: {
        if (visible) {
            if (blaze.modSearchResults.length === 0 && !blaze.searchBusy) {
                triggerSearch(1)
            }
        }
    }

    Loader {
        id: localPackDialog
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerPackDlg
                FileDialog {
                    id: innerPackDlg
                    title: "Import Modpack or Instance (.mrpack / .zip)"
                    nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
                    onAccepted: {
                        blaze.importModpackFile(selectedFile.toString())
                        Qt.callLater(function() { localPackDialog.active = false })
                    }
                    onRejected: Qt.callLater(function() { localPackDialog.active = false })
                }
            }
        }
    }

    // Beveled OreUI Filter Chip
    component FilterChip: Rectangle {
        id: chip
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: chipTxt.implicitWidth + 28
        implicitHeight: 36
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: chip.activeChip ? blaze.accentTint : (chipMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
            border.width: (blaze.isModernTheme && !chip.activeChip && !chipMouse.containsMouse) ? 0 : 1
            border.color: chip.activeChip ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright) : (chipMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)

            Rectangle {
                visible: chip.activeChip && blaze.isVolcanicTheme
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: blaze.accentBright
            }
        }

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.label
            color: chip.activeChip ? blaze.accentSoft : (chipMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
            font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
            font.hintingPreference: Font.PreferFullHinting
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.picked()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 14

        // Top Header (Worry-free discovery — pick target instance when clicking Install)
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Discover Content"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: root.activeType === "modpack"
                          ? "Install any Modrinth or CurseForge modpack directly as a ready-to-play instance."
                          : "Explore mods, modpacks, resource packs, and shaders freely — choose an instance when you click Install."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                text: "Import .mrpack"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 42
                onClicked: localPackDialog.open()
            }
        }

        // Platform + Content Type Beveled Chips
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            FilterChip {
                label: "Modrinth"
                activeChip: root.activePlatform === "modrinth"
                onPicked: root.switchPlatform("modrinth")
            }
            FilterChip {
                label: "CurseForge"
                activeChip: root.activePlatform === "curseforge"
                onPicked: root.switchPlatform("curseforge")
            }

            Rectangle { width: 2; height: 22; color: "#252A38"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

            FilterChip {
                label: "Mods"
                activeChip: root.activeType === "mod"
                onPicked: root.switchType("mod")
            }
            FilterChip {
                label: "Modpacks"
                activeChip: root.activeType === "modpack"
                onPicked: root.switchType("modpack")
            }
            FilterChip {
                label: "Resource Packs"
                activeChip: root.activeType === "resourcepack"
                onPicked: root.switchType("resourcepack")
            }
            FilterChip {
                label: "Shaders"
                activeChip: root.activeType === "shader"
                onPicked: root.switchType("shader")
            }
            FilterChip {
                label: "Data Packs"
                activeChip: root.activeType === "datapack"
                onPicked: root.switchType("datapack")
            }

            Item { Layout.fillWidth: true }
        }

        // Search Input + Sort Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TextField {
                id: searchField
                Layout.fillWidth: true
                implicitHeight: 46
                placeholderText: "Search " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") +
                                 " (Sodium, Iris, Complementary, Cobblemon, JEI)..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 14
                onAccepted: root.triggerSearch(1)
                background: Rectangle {
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput
                        border.color: searchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                }
            }

            OreComboBox {
                id: sortCombo
                Layout.preferredWidth: 196
                implicitHeight: 46
                label: "SORT BY"
                model: root.sortOptions
                textRole: "label"
                displayValue: {
                    var opts = root.sortOptions
                    for (var i = 0; i < opts.length; ++i) {
                        if (opts[i].value === root.activeSort) return opts[i].label
                    }
                    return opts.length > 0 ? opts[0].label : ""
                }
                currentIndex: {
                    var opts = root.sortOptions
                    for (var i = 0; i < opts.length; ++i) {
                        if (opts[i].value === root.activeSort) return i
                    }
                    return 0
                }
                onActivated: function(index) {
                    var opts = root.sortOptions
                    if (index >= 0 && index < opts.length) {
                        root.activeSort = opts[index].value
                        root.triggerSearch(1)
                    }
                }
            }

            TactileButton {
                text: blaze.searchBusy ? "Searching" : "Search"
                variant: "primary"
                fontSize: 12
                enabledButton: !blaze.searchBusy
                implicitWidth: 120
                implicitHeight: 46
                onClicked: root.triggerSearch(1)
            }
        }

        // Rich Discover Filters Row (MC Version, Loader, Side/Environment, Category Tags, Reset)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            OreComboBox {
                id: verFilterCombo
                Layout.preferredWidth: 176
                implicitHeight: 40
                label: "MC VERSION"
                model: root.mcVersionFilterOptions
                displayValue: root.activeMcVersion.length > 0 ? root.activeMcVersion : "Any Version"
                currentIndex: {
                    if (root.activeMcVersion.length === 0) return 0
                    var idx = root.mcVersionFilterOptions.indexOf(root.activeMcVersion)
                    return idx >= 0 ? idx : 0
                }
                onActivated: function(index) {
                    root.activeMcVersion = (index <= 0) ? "" : root.mcVersionFilterOptions[index]
                    root.triggerSearch(1)
                }
            }

            OreComboBox {
                id: ldrFilterCombo
                visible: root.activeType === "mod" || root.activeType === "modpack"
                Layout.preferredWidth: 162
                implicitHeight: 40
                label: "LOADER"
                model: root.loaderFilterOptions
                textRole: "label"
                displayValue: {
                    for (var i = 0; i < root.loaderFilterOptions.length; ++i) {
                        if (root.loaderFilterOptions[i].value === root.activeLoader) return root.loaderFilterOptions[i].label
                    }
                    return "Any Loader"
                }
                currentIndex: {
                    for (var i = 0; i < root.loaderFilterOptions.length; ++i) {
                        if (root.loaderFilterOptions[i].value === root.activeLoader) return i
                    }
                    return 0
                }
                onActivated: function(index) {
                    if (index >= 0 && index < root.loaderFilterOptions.length) {
                        root.activeLoader = root.loaderFilterOptions[index].value
                        root.triggerSearch(1)
                    }
                }
            }

            OreComboBox {
                id: envFilterCombo
                visible: root.activeType === "mod" || root.activeType === "modpack"
                enabled: root.activePlatform === "modrinth"
                opacity: enabled ? 1.0 : 0.52
                Layout.preferredWidth: 160
                implicitHeight: 40
                label: "ENVIRONMENT"
                model: root.environmentFilterOptions
                textRole: "label"
                displayValue: {
                    if (root.activePlatform !== "modrinth") return "Modrinth Only"
                    for (var i = 0; i < root.environmentFilterOptions.length; ++i) {
                        if (root.environmentFilterOptions[i].value === root.activeEnvironment) return root.environmentFilterOptions[i].label
                    }
                    return "Any Side"
                }
                currentIndex: {
                    for (var i = 0; i < root.environmentFilterOptions.length; ++i) {
                        if (root.environmentFilterOptions[i].value === root.activeEnvironment) return i
                    }
                    return 0
                }
                ToolTip.visible: hovered && !enabled
                ToolTip.delay: 200
                ToolTip.text: "Client/Server environment filtering is supported on Modrinth."
                onActivated: function(index) {
                    if (index >= 0 && index < root.environmentFilterOptions.length) {
                        root.activeEnvironment = root.environmentFilterOptions[index].value
                        root.triggerSearch(1)
                    }
                }
            }

            FilterChip {
                implicitHeight: 40
                label: root.selectedCategories.length > 0
                       ? ("Categories (" + root.selectedCategories.length + ")")
                       : (root.showCategoriesTray ? "Hide Tags" : "Categories")
                activeChip: root.showCategoriesTray || root.selectedCategories.length > 0
                onPicked: root.showCategoriesTray = !root.showCategoriesTray
            }

            Item { Layout.fillWidth: true }

            TactileButton {
                visible: root.activeFilterCount > 0
                text: "Reset (" + root.activeFilterCount + ")"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 38
                onClicked: root.resetFilters()
            }
        }

        // Collapsible Category Tag Chips Tray
        Rectangle {
            visible: root.showCategoriesTray || root.selectedCategories.length > 0
            Layout.fillWidth: true
            implicitHeight: catTagFlow.implicitHeight + 18
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCardAlt
                border.color: "#262C3D"
                border.width: 1
            }

            Flow {
                id: catTagFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 6

                Repeater {
                    model: root.categoryTagsForType
                    delegate: Rectangle {
                        id: tagPill
                        readonly property bool isSel: root.selectedCategories.indexOf(modelData.value) >= 0
                        implicitWidth: tagLbl.implicitWidth + 18
                        implicitHeight: 28
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            color: tagPill.isSel ? blaze.accentTint : (tagMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
                            border.width: 1
                            border.color: tagPill.isSel ? blaze.accentBright : (tagMouse.containsMouse ? "#3D4660" : blaze.themeBorder)
                            Behavior on color { ColorAnimation { duration: 90 } }
                        }

                        Text {
                            id: tagLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: tagPill.isSel ? blaze.accentSoft : (tagMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: tagPill.isSel ? Font.Bold : Font.Normal
                        }

                        MouseArea {
                            id: tagMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleCategoryTag(modelData.value)
                        }
                    }
                }
            }
        }

        // Mod & Modpack Results List (with native WIC WebP + PNG/SVG ModIconProvider!)
        ListView {
            id: resultsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            model: blaze.modSearchResults

            delegate: Rectangle {
                width: resultsList.width
                height: 88
                color: blaze.themeBgFrame

                readonly property bool isModpackRow: modelData.projectType === "modpack"
                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyProjectId === modelData.projectId

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: rowHover.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                    border.color: rowHover.containsMouse ? "#3B435B" : blaze.themeBorder
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }
                }

                MouseArea {
                    id: rowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestOpenProject(
                        modelData.platform || "modrinth",
                        modelData.projectId || "",
                        modelData.title || "",
                        modelData.iconKey || "",
                        modelData.projectType || "mod"
                    )
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    // Sharp Beveled Mod Icon Thumbnail (supports .webp, .png, .jpg, .svg!)
                    Rectangle {
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgCardHover
                            border.color: "#32384C"
                            border.width: 1
                            clip: true

                            Image {
                                id: modIconImg
                                anchors.fill: parent
                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                sourceSize: Qt.size(96, 96)
                                cache: false
                                asynchronous: true
                                smooth: true
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }

                            Text {
                                visible: modIconImg.status !== Image.Ready
                                anchors.centerIn: parent
                                text: (modelData.title || "MC").substring(0, 2).toUpperCase()
                                color: blaze.accentSoft
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: modelData.title
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                                font.hintingPreference: Font.PreferFullHinting
                                elide: Text.ElideRight
                                Layout.maximumWidth: resultsList.width * 0.42
                            }
                            Text {
                                visible: (modelData.author || "").length > 0
                                text: "by " + modelData.author
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                color: blaze.themeBgInput
                                border.color: "#2B3144"
                                border.width: 1
                                implicitWidth: dlTxt.implicitWidth + 12
                                implicitHeight: 20
                                Text {
                                    id: dlTxt
                                    anchors.centerIn: parent
                                    text: modelData.downloadsLabel
                                    color: "#B4BCD0"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            text: modelData.summary
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: {
                            if (parent.parent.isModpackRow) return parent.parent.isThisBusy ? "Installing" : "Install Pack"
                            if (parent.parent.isThisBusy) return "Installing"
                            return "Install"
                        }
                        variant: {
                            if (parent.parent.isModpackRow) return "emerald"
                            if (parent.parent.isThisBusy) return "ghost"
                            return "primary"
                        }
                        fontSize: 11
                        enabledButton: !blaze.modsBusy
                        implicitWidth: parent.parent.isModpackRow ? 136 : 120
                        implicitHeight: 38
                        onClicked: {
                            if (parent.parent.isModpackRow) {
                                blaze.installModpackFromHub(modelData.platform, modelData.projectId, "", modelData.iconUrl || "", modelData.title || "")
                            } else {
                                root.requestPickInstanceInstall(
                                    modelData.platform || "modrinth",
                                    modelData.projectId || "",
                                    modelData.projectType || "mod",
                                    modelData.title || "",
                                    modelData.slug || "",
                                    modelData.iconKey || "",
                                    modelData.iconUrl || ""
                                )
                            }
                        }
                    }
                }
            }

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                visible: blaze.searchBusy || blaze.modSearchResults.length === 0
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 40)
                spacing: 10

                BlazeSpinner {
                    visible: blaze.searchBusy
                    Layout.alignment: Qt.AlignHCenter
                    size: 52
                    running: blaze.searchBusy
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: blaze.searchBusy
                          ? (root.currentPage > 1 ? ("Loading page " + root.currentPage + "...") : "Loading projects...")
                          : (blaze.modsError.length > 0 ? "Configuration Notice" : "No matching projects")
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }
                Text {
                    visible: !blaze.searchBusy
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsError.length > 0
                          ? blaze.modsError
                          : "Try broadening your search or changing filters."
                    color: "#8E95A8"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                }
            }
        }

        PaginationBar {
            Layout.fillWidth: true
            visible: blaze.modSearchResults.length > 0 || blaze.modsTotalPages > 1 || blaze.searchBusy
            currentPage: blaze.modsPage
            totalPages: blaze.modsTotalPages
            totalHits: blaze.modsTotalHits
            pageSize: blaze.modsPageSize
            busy: blaze.searchBusy
            onPageRequested: function(page) { root.triggerSearch(page) }
        }
    }
}
