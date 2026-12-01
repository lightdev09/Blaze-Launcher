import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    signal requestBackToInstance()
    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)

    property string activePlatform: "modrinth"
    // Instance-scoped only: "mod", "resourcepack", "shader", "datapack" (NO modpacks!)
    property string activeType: "mod"
    onActiveTypeChanged: if (visible) blaze.setDiscordUiContext("instance_browse", activeType)
    property bool filterToInstance: true
    property string activeSort: "downloads"
    property string activeEnvironment: ""
    property var selectedCategories: []
    property bool showCategoriesTray: false
    property var instanceWorlds: []
    property string targetWorldFolder: ""
    property int currentPage: 1

    function refreshTargetWorlds() {
        var ws = blaze.getWorldsForInstance(blaze.selectedId) || []
        instanceWorlds = ws
        if (ws.length === 0) {
            targetWorldFolder = ""
            return
        }
        for (var i = 0; i < ws.length; ++i) {
            if (ws[i].folderName === targetWorldFolder) return
        }
        targetWorldFolder = ws[0].folderName || ""
    }

    readonly property var environmentFilterOptions: [
        { label: "Any Side",    value: "" },
        { label: "Client",      value: "client" },
        { label: "Server",      value: "server" },
        { label: "Client Only", value: "client_only" },
        { label: "Server Only", value: "server_only" }
    ]

    readonly property var categoryTagsForType: {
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
                { label: "Decoration",   value: "decoration" }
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
                { label: "Path-Tracing",   value: "path-tracing" }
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
                { label: "Food",         value: "food" }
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
            { label: "Transportation", value: "transportation" }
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

    function openForSelected(projectType, preferredWorldFolder) {
        if (projectType === "resourcepack" || projectType === "resourcepacks") activeType = "resourcepack"
        else if (projectType === "shader" || projectType === "shaderpacks" || projectType === "shaders") activeType = "shader"
        else if (projectType === "datapack" || projectType === "datapacks") activeType = "datapack"
        else activeType = "mod"

        searchField.text = ""
        filterToInstance = true
        activeEnvironment = ""
        selectedCategories = []
        showCategoriesTray = false
        if (preferredWorldFolder && preferredWorldFolder.length > 0) {
            targetWorldFolder = preferredWorldFolder
        }
        refreshTargetWorlds()
        blaze.checkInstalledContentUpdates()
        triggerSearch(1)
    }

    function switchType(pt) {
        if (root.activeType === pt) return
        root.activeType = pt
        root.selectedCategories = []
        if (pt === "datapack") root.refreshTargetWorlds()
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

    function switchPlatform(plat) {
        if (root.activePlatform === plat) return
        root.activePlatform = plat
        root.activeSort = (plat === "curseforge") ? "popularity" : "downloads"
        triggerSearch(1)
    }

    function triggerSearch(page) {
        var targetPage = (page !== undefined && page >= 1) ? page : 1
        root.currentPage = targetPage
        var ver = root.filterToInstance ? blaze.selectedVersion : ""
        var ldr = (root.filterToInstance && root.activeType === "mod") ? blaze.selectedLoader : ""
        var effEnv = (root.activePlatform === "modrinth" && root.activeType === "mod") ? root.activeEnvironment : ""
        blaze.searchMods(root.activePlatform, searchField.text, root.activeType, ver, ldr, root.activeSort, targetPage, root.selectedCategories, effEnv)
        resultsList.positionViewAtBeginning()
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

        // Top Instance-Scoped Header: [ <- ]  [Icon] Add Content to 'Instance'  [LOADER VER]
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            TactileButton {
                text: ""
                iconKind: "arrow_left"
                variant: "ghost"
                implicitWidth: 40
                implicitHeight: 40
                ToolTip.visible: isHovered
                ToolTip.delay: 250
                ToolTip.text: "Back to " + blaze.selectedName
                onClicked: root.requestBackToInstance()
            }

            Rectangle {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCardAlt
                    border.color: blaze.themeBorderStrong
                    border.width: 1
                    Image {
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        source: blaze.selectedIconUrl
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                RowLayout {
                    spacing: 10
                    Text {
                        text: "Add Content — " + blaze.selectedName
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 16
                        font.hintingPreference: Font.PreferFullHinting
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        color: blaze.themeBgFrame
                        implicitWidth: badgeLbl.implicitWidth + 18
                        implicitHeight: 24
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: blaze.accentTint
                            border.color: blaze.accentBorderMuted
                            border.width: 1
                        }
                        Text {
                            id: badgeLbl
                            anchors.centerIn: parent
                            text: (blaze.selectedLoader + " " + blaze.selectedVersion).toUpperCase()
                            color: blaze.accentSoft
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                        }
                    }
                }

                Text {
                    text: "Browse Mods, Resource Packs, and Shaders compatible with this instance. Installed items and updates are tracked automatically."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                text: blaze.contentSyncing ? "Checking..." : "Check Updates"
                variant: "ghost"
                fontSize: 10
                enabledButton: !blaze.contentSyncing
                implicitHeight: 38
                onClicked: blaze.checkInstalledContentUpdates()
            }
        }

        // Platform + Instance-Compatible Content Types ONLY (NO Modpacks tab!)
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

            Rectangle { Layout.preferredWidth: 2; Layout.preferredHeight: 22; color: "#252A38"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

            FilterChip {
                label: "Mods"
                activeChip: root.activeType === "mod"
                onPicked: root.switchType("mod")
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

            Rectangle { Layout.preferredWidth: 2; Layout.preferredHeight: 22; color: "#252A38"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

            FilterChip {
                label: root.selectedCategories.length > 0
                       ? ("Tags (" + root.selectedCategories.length + ")")
                       : "Tags"
                activeChip: root.showCategoriesTray || root.selectedCategories.length > 0
                onPicked: root.showCategoriesTray = !root.showCategoriesTray
            }

            Item { Layout.fillWidth: true }

            OreComboBox {
                visible: root.activeType === "mod" && root.activePlatform === "modrinth"
                Layout.preferredWidth: 146
                implicitHeight: 36
                label: "SIDE"
                model: root.environmentFilterOptions
                textRole: "label"
                displayValue: {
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
                onActivated: function(index) {
                    if (index >= 0 && index < root.environmentFilterOptions.length) {
                        root.activeEnvironment = root.environmentFilterOptions[index].value
                        root.triggerSearch(1)
                    }
                }
            }

            CheckBox {
                id: matchInstCheck
                checked: root.filterToInstance
                text: "MC " + blaze.selectedVersion
                onCheckedChanged: {
                    root.filterToInstance = checked
                    root.triggerSearch(1)
                }
                indicator: Rectangle {
                    implicitWidth: 20
                    implicitHeight: 20
                    y: parent.height / 2 - height / 2
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: matchInstCheck.checked ? blaze.accentColor : blaze.themeBgPopup
                        border.color: matchInstCheck.checked ? blaze.accentSoft : blaze.themeBorderStrong
                        border.width: 1
                        Canvas {
                            visible: matchInstCheck.checked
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
                    text: matchInstCheck.text
                    color: "#D0D6E5"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: matchInstCheck.indicator.width + 8
                    verticalAlignment: Text.AlignVCenter
                }
            }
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
                                 (root.activeType === "mod" ? " mods for " : (root.activeType === "resourcepack" ? " resource packs for " : " shaders for ")) +
                                 blaze.selectedName + "..."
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

        // Collapsible Category Tag Chips Tray
        Rectangle {
            visible: root.showCategoriesTray || root.selectedCategories.length > 0
            Layout.fillWidth: true
            implicitHeight: instCatFlow.implicitHeight + 18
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
                id: instCatFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 6

                Repeater {
                    model: root.categoryTagsForType
                    delegate: Rectangle {
                        id: instTagPill
                        readonly property bool isSel: root.selectedCategories.indexOf(modelData.value) >= 0
                        implicitWidth: instTagLbl.implicitWidth + 16
                        implicitHeight: 26
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            color: instTagPill.isSel ? blaze.accentTint : (instTagMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
                            border.width: 1
                            border.color: instTagPill.isSel ? blaze.accentBright : (instTagMouse.containsMouse ? "#3D4660" : blaze.themeBorder)
                        }

                        Text {
                            id: instTagLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: instTagPill.isSel ? blaze.accentSoft : (instTagMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                            font.weight: instTagPill.isSel ? Font.Bold : Font.Normal
                        }

                        MouseArea {
                            id: instTagMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleCategoryTag(modelData.value)
                        }
                    }
                }
            }
        }

        // Target World Selector Strip when browsing Data Packs
        Rectangle {
            visible: root.activeType === "datapack"
            Layout.fillWidth: true
            implicitHeight: 52
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgPopup
                border.color: root.instanceWorlds.length > 0 ? blaze.accentBorderMuted : "#B87822"
                border.width: 1
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 12
                spacing: 12

                Text {
                    text: root.instanceWorlds.length > 0
                          ? "TARGET WORLD FOR DATA PACKS:"
                          : "No singleplayer worlds exist in '" + blaze.selectedName + "' yet. Create a world in Minecraft first to install data packs."
                    color: root.instanceWorlds.length > 0 ? "#D4DCEA" : "#FFD29E"
                    font.family: root.instanceWorlds.length > 0 ? blaze.pixelFontFamily : "Segoe UI"
                    font.pixelSize: root.instanceWorlds.length > 0 ? 10 : 12
                    elide: Text.ElideRight
                    Layout.fillWidth: root.instanceWorlds.length === 0
                }

                OreComboBox {
                    visible: root.instanceWorlds.length > 0
                    Layout.fillWidth: true
                    Layout.maximumWidth: 320
                    implicitHeight: 38
                    model: root.instanceWorlds
                    textRole: "displayName"
                    displayValue: {
                        for (var i = 0; i < root.instanceWorlds.length; ++i) {
                            if (root.instanceWorlds[i].folderName === root.targetWorldFolder) {
                                return root.instanceWorlds[i].displayName || root.instanceWorlds[i].folderName
                            }
                        }
                        return root.targetWorldFolder
                    }
                    currentIndex: {
                        for (var i = 0; i < root.instanceWorlds.length; ++i) {
                            if (root.instanceWorlds[i].folderName === root.targetWorldFolder) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) {
                        if (idx >= 0 && idx < root.instanceWorlds.length) {
                            root.targetWorldFolder = root.instanceWorlds[idx].folderName || ""
                        }
                    }
                }

                Item { visible: root.instanceWorlds.length > 0; Layout.fillWidth: true }

                TactileButton {
                    text: "Refresh Worlds"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: root.refreshTargetWorlds()
                }
            }
        }

        // Loader Notice if Instance is Vanilla and browsing Mods
        Rectangle {
            visible: root.activeType === "mod" && blaze.selectedLoader === "Vanilla"
            Layout.fillWidth: true
            implicitHeight: 44
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: "#251A10"
                border.color: blaze.accentBright
                border.width: 1
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 14
                spacing: 10
                Text {
                    text: "'" + blaze.selectedName + "' is currently Vanilla. Switch to Fabric, Quilt, Forge, or NeoForge to run mods."
                    color: "#FFD8B0"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "Switch to Fabric"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 30
                    onClicked: {
                        blaze.setInstanceLoader(blaze.selectedId, "Fabric", "")
                        blaze.checkInstalledContentUpdates()
                        root.triggerSearch()
                    }
                }
            }
        }

        // Instance-Scoped Search Results with Live Installed / Update / Install Buttons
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

                readonly property string itemState: modelData.installState || "none"
                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyProjectId === modelData.projectId

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: rowHover.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                    border.color: itemState === "update"
                                  ? "#B87822"
                                  : (itemState === "installed"
                                     ? "#255939"
                                     : (rowHover.containsMouse ? "#3B435B" : blaze.themeBorder))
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
                                Layout.maximumWidth: resultsList.width * 0.40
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
                            if (parent.parent.isThisBusy) return parent.parent.itemState === "update" ? "Updating" : "Installing"
                            if (parent.parent.itemState === "modpack") return "Modpack"
                            if (parent.parent.itemState === "installed") return "Installed"
                            if (parent.parent.itemState === "update") return "Update"
                            return "Install"
                        }
                        iconKind: (!parent.parent.isThisBusy && (parent.parent.itemState === "installed" || parent.parent.itemState === "modpack")) ? "check" : ""
                        variant: {
                            if (parent.parent.isThisBusy) return "ghost"
                            if (parent.parent.itemState === "modpack") return "installed"
                            if (parent.parent.itemState === "installed") return "installed"
                            if (parent.parent.itemState === "update") return "amber"
                            return "primary"
                        }
                        fontSize: 11
                        enabledButton: !blaze.modsBusy &&
                                       (root.activeType === "datapack"
                                        ? root.targetWorldFolder.length > 0
                                        : (parent.parent.itemState !== "installed" && parent.parent.itemState !== "modpack"))
                        implicitWidth: 124
                        implicitHeight: 38
                        ToolTip.visible: isHovered && (root.activeType === "datapack" ? root.targetWorldFolder.length === 0 : (parent.parent.itemState === "modpack" || parent.parent.itemState === "update" || parent.parent.itemState === "installed"))
                        ToolTip.delay: 200
                        ToolTip.text: root.activeType === "datapack"
                                      ? "Create a singleplayer world in this instance first to install data packs."
                                      : (parent.parent.itemState === "modpack"
                                         ? ("Included in this modpack (" + (modelData.installedVersion || modelData.installedFileName || "managed") + "). Enable 'Edit modpack as instance' in Settings to modify.")
                                         : (parent.parent.itemState === "update"
                                            ? ("Update available: " + (modelData.installedVersion || "current") + " -> " + (modelData.latestVersion || "latest"))
                                            : ("Already installed (" + (modelData.installedVersion || modelData.installedFileName || "latest") + ")")))
                        onClicked: {
                            if (root.activeType === "datapack") {
                                blaze.installDatapackToWorld(
                                    blaze.selectedId,
                                    root.targetWorldFolder,
                                    modelData.platform,
                                    modelData.projectId,
                                    "",
                                    modelData.title
                                )
                            } else {
                                blaze.installOrUpdateProject(
                                    modelData.platform,
                                    modelData.projectId,
                                    modelData.projectType,
                                    modelData.title,
                                    modelData.slug || "",
                                    modelData.installedFileName || "",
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
                          : "Try broadening your search or toggling off the version filter."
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
