import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    signal requestBack()
    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)
    signal requestPickInstanceInstall(string platform, string projectId, string projectType, string versionId, string title, string slug, string iconKey, string iconUrl)

    property bool scopedToInstance: true
    property bool scopedToServer: false
    readonly property bool isScopedTarget: scopedToInstance || scopedToServer
    readonly property string targetName: scopedToServer ? ((blaze.selectedServerConfig && blaze.selectedServerConfig.name) ? blaze.selectedServerConfig.name : "Server") : blaze.selectedName
    readonly property string targetLoader: scopedToServer ? ((blaze.selectedServerConfig && blaze.selectedServerConfig.platform) ? blaze.selectedServerConfig.platform : "") : blaze.selectedLoader
    readonly property string targetVersion: scopedToServer ? ((blaze.selectedServerConfig && blaze.selectedServerConfig.mcVersion) ? blaze.selectedServerConfig.mcVersion : "") : blaze.selectedVersion
    readonly property var serverInstalledItem: {
        if (!scopedToServer) return null
        var list = blaze.serverContentItems || []
        var pid = (d && d.projectId) ? String(d.projectId) : ""
        var sl = (d && d.slug) ? String(d.slug) : ""
        for (var i = 0; i < list.length; ++i) {
            var it = list[i]
            if ((pid.length > 0 && it.projectId === pid) || (sl.length > 0 && it.slug === sl)) {
                return it
            }
        }
        return null
    }
    readonly property string effectiveInstalledVersion: scopedToServer
                                                        ? (serverInstalledItem ? (serverInstalledItem.installedVersion || "") : "")
                                                        : (d.installedVersion || "")
    readonly property string effectiveLatestVersion: scopedToServer
                                                     ? (serverInstalledItem ? (serverInstalledItem.latestVersion || "") : "")
                                                     : (d.latestVersion || "")
    readonly property string primaryAuthorName: {
        if (d && d.author && String(d.author).length > 0) return String(d.author)
        var mem = membersList || []
        for (var i = 0; i < mem.length; ++i) {
            if (String(mem[i].role || "").toLowerCase() === "owner" && mem[i].username) return String(mem[i].username)
        }
        return mem.length > 0 ? String(mem[0].username || "") : ""
    }
    function versionMatchesTarget(v) {
        if (!scopedToServer) return Boolean(v.matchesInstance)
        var plat = targetLoader.toLowerCase()
        var larr = v.loadersRaw || []
        var ldrOk = false
        if (plat === "paper") {
            ldrOk = larr.indexOf("paper") >= 0 || larr.indexOf("spigot") >= 0 || larr.indexOf("bukkit") >= 0
        } else if (plat === "purpur") {
            ldrOk = larr.indexOf("purpur") >= 0 || larr.indexOf("paper") >= 0 || larr.indexOf("spigot") >= 0 || larr.indexOf("bukkit") >= 0
        } else if (plat.length > 0) {
            ldrOk = larr.indexOf(plat) >= 0
        } else {
            ldrOk = true
        }
        if (!ldrOk) return false
        var gvs = v.gameVersionsLabel || ""
        return targetVersion.length === 0 || gvs.indexOf(targetVersion) >= 0
    }
    function versionIsInstalledOnTarget(v) {
        if (scopedToServer) {
            return Boolean(serverInstalledItem && serverInstalledItem.versionId && v.versionId && serverInstalledItem.versionId === v.versionId)
        }
        return scopedToInstance && Boolean(v.isInstalled)
    }

    property string activeTab: "description"
    property int lastDetailTabIdx: 0
    readonly property var detailTabOrder: ["description", "gallery", "changelog", "versions"]
    onActiveTabChanged: {
        var nextIdx = detailTabOrder.indexOf(activeTab)
        if (nextIdx < 0) nextIdx = 0
        var dir = (nextIdx >= lastDetailTabIdx) ? 1 : -1
        lastDetailTabIdx = nextIdx
        detailTabAnim.stop()
        detailTabSlideX.from = dir * 16
        detailTabAnim.restart()
    }
    property string channelFilter: "all"
    property string loaderFilter: "all"
    property bool compatibleOnly: false
    property string versionSearch: ""
    property bool showAllGameVersions: false
    property int versionsLimit: 25
    property string expandedVersionId: ""
    property int lightboxIndex: 0
    property bool copiedIdFlash: false

    readonly property var d: blaze.projectDetails || ({})
    readonly property bool isModpack: (d.projectType || "") === "modpack"
    readonly property string installState: {
        if (isModpack || !isScopedTarget) return "none"
        if (scopedToServer) {
            if (!serverInstalledItem) return "none"
            return Boolean(serverInstalledItem.hasUpdate) ? "update" : "installed"
        }
        return d.installState || "none"
    }
    readonly property bool isProjectBusy: scopedToServer
                                          ? ((blaze.serverHubInstallingId === (d.projectId || "") && (d.projectId || "").length > 0) || blaze.serverContentUpdating)
                                          : (blaze.modsBusy && blaze.busyProjectId === (d.projectId || ""))
    readonly property var galleryList: d.gallery || []
    readonly property var versionsList: d.versions || []
    readonly property var changelogsList: d.changelogs || []
    readonly property var membersList: d.members || []
    readonly property var linksList: d.links || []
    readonly property var donationList: d.donationLinks || []
    readonly property var depsList: d.dependencies || []
    readonly property var categoriesList: d.categories || []
    readonly property var loadersList: d.loaders || []
    readonly property var loadersRawList: d.loadersRaw || []
    readonly property var gameVersionsList: d.gameVersions || []

    readonly property var filteredVersions: {
        var src = root.versionsList || []
        var ch = root.channelFilter
        var ldr = root.loaderFilter
        var compat = root.compatibleOnly
        var q = root.versionSearch.trim().toLowerCase()
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var v = src[i]
            if (ch !== "all" && (v.versionType || "release") !== ch) continue
            if (compat && !root.versionMatchesTarget(v)) continue
            if (ldr !== "all") {
                var larr = v.loadersRaw || []
                if (larr.indexOf(ldr) < 0) continue
            }
            if (q.length > 0) {
                var hay = ((v.name || "") + " " + (v.versionNumber || "") + " " +
                           (v.fileName || "") + " " + (v.gameVersionsLabel || "") + " " +
                           (v.loadersLabel || "")).toLowerCase()
                if (hay.indexOf(q) < 0) continue
            }
            out.push(v)
        }
        return out
    }

    function resetViewState() {
        activeTab = "description"
        channelFilter = "all"
        loaderFilter = "all"
        compatibleOnly = false
        versionSearch = ""
        showAllGameVersions = false
        versionsLimit = 25
        expandedVersionId = ""
        copiedIdFlash = false
        lightboxPopup.close()
        detailScroll.ScrollBar.vertical.position = 0
    }

    function openLightbox(idx) {
        if (!galleryList || galleryList.length === 0) return
        lightboxIndex = Math.max(0, Math.min(galleryList.length - 1, idx))
        lightboxPopup.open()
    }

    function projectTypeLabel(pt) {
        if (pt === "modpack") return "MODPACK"
        if (pt === "plugin") return "PLUGIN"
        if (pt === "resourcepack") return "RESOURCE PACK"
        if (pt === "shader") return "SHADER"
        if (pt === "datapack") return "DATA PACK"
        return "MOD"
    }

    function envLabel(val) {
        if (val === "required") return "Required"
        if (val === "optional") return "Optional"
        if (val === "unsupported") return "Unsupported"
        return "Unknown"
    }

    function envColor(val) {
        if (val === "required") return blaze.themeSuccessFg
        if (val === "optional") return "#FFBE66"
        if (val === "unsupported") return "#F2747E"
        return blaze.themeTextMuted
    }

    function depBadgeColor(dtype) {
        if (dtype === "required") return "#FF9642"
        if (dtype === "incompatible") return "#F26D78"
        return "#8AB4F8"
    }

    Timer {
        id: copiedResetTimer
        interval: 1500
        onTriggered: root.copiedIdFlash = false
    }

    // Reusable Beveled Detail Tab Pill
    component DetailTabPill: Rectangle {
        id: tabPill
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool isActive: root.activeTab === tabId

        implicitWidth: tabRow.implicitWidth + (blaze.isModernTheme ? 32 : 28)
        implicitHeight: 36
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: tabPill.isActive
                   ? blaze.accentTint
                   : (tabHover.containsMouse ? blaze.themeBgCardHover : (blaze.isModernTheme ? "transparent" : blaze.themeBgCard))
            border.width: blaze.isModernTheme ? (tabPill.isActive ? 1 : 0) : 1
            border.color: tabPill.isActive
                          ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright)
                          : (tabHover.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            RowLayout {
                id: tabRow
                anchors.centerIn: parent
                spacing: 8

                Text {
                    text: tabPill.label
                    color: tabPill.isActive ? blaze.accentSoft : (tabHover.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 11
                    font.hintingPreference: Font.PreferFullHinting
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: tabPill.badgeCount >= 0
                    Layout.alignment: Qt.AlignVCenter
                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                    color: tabPill.isActive ? blaze.accentColor : blaze.themeBadgeBg
                    border.width: blaze.isModernTheme ? 0 : 1
                    border.color: tabPill.isActive ? blaze.accentSoft : blaze.themeBorder
                    implicitWidth: Math.max(20, tabBadgeTxt.implicitWidth + 10)
                    implicitHeight: 18
                    Text {
                        id: tabBadgeTxt
                        anchors.centerIn: parent
                        text: String(tabPill.badgeCount)
                        color: tabPill.isActive ? "#FFFFFF" : blaze.themeBadgeFg
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }
        }

        MouseArea {
            id: tabHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activeTab = tabPill.tabId
        }
    }

    // Reusable Mini Filter Chip (for Versions tab)
    component MiniFilterChip: Rectangle {
        id: mchip
        property string label: ""
        property bool active: false
        signal picked()

        implicitWidth: mchipTxt.implicitWidth + 20
        implicitHeight: 30
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: mchip.active ? blaze.accentTint : (mchipHover.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
            border.width: 1
            border.color: mchip.active ? blaze.accentBright : (mchipHover.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 100 } }
        }

        Text {
            id: mchipTxt
            anchors.centerIn: parent
            text: mchip.label
            color: mchip.active ? blaze.accentSoft : blaze.themeTextSecondary
            font.family: blaze.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        MouseArea {
            id: mchipHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mchip.picked()
        }
    }

    // Reusable Beveled Sidebar Section Card
    component SidebarCard: Rectangle {
        id: scard
        property string title: ""
        default property alias bodyContent: scardCol.data

        Layout.fillWidth: true
        Layout.maximumWidth: 286
        implicitWidth: 286
        implicitHeight: scardInner.implicitHeight + 28
        color: blaze.themeBgFrame
        clip: true

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.width: 1
            border.color: blaze.themeBorder

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 2
                color: blaze.themeBorder
            }

            ColumnLayout {
                id: scardInner
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                Text {
                    visible: scard.title.length > 0
                    text: scard.title
                    color: "#9AA2B8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    font.hintingPreference: Font.PreferFullHinting
                }

                ColumnLayout {
                    id: scardCol
                    Layout.fillWidth: true
                    spacing: 8
                }
            }
        }
    }

    // =========================================================================
    // MAIN SCROLLABLE DETAIL PAGE
    // =========================================================================
    ScrollView {
        id: detailScroll
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            width: Math.max(600, detailScroll.availableWidth - 48)
            x: 24
            y: 20
            spacing: 16

            // =================================================================
            // 1. PROJECT HEADER BANNER (Back | Icon | Title/Summary/Stats | Install)
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: headerRow.implicitHeight + 36
                color: blaze.themeBgFrame

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.width: 1
                    border.color: blaze.themeBorder

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 2
                        color: "#363E56"
                    }

                    RowLayout {
                        id: headerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 16

                        // Back Button
                        TactileButton {
                            text: ""
                            iconKind: "arrow_left"
                            variant: "ghost"
                            implicitWidth: 40
                            implicitHeight: 40
                            Layout.alignment: Qt.AlignTop
                            ToolTip.visible: isHovered
                            ToolTip.delay: 250
                            ToolTip.text: "Go back"
                            onClicked: root.requestBack()
                        }

                        // Project 76x76 Icon
                        Rectangle {
                            Layout.preferredWidth: 76
                            Layout.preferredHeight: 76
                            Layout.alignment: Qt.AlignTop
                            color: blaze.themeBgFrame

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardHover
                                border.color: "#363E56"
                                border.width: 1
                                clip: true

                                Image {
                                    id: projIconImg
                                    anchors.fill: parent
                                    source: (root.d.iconKey || "").length > 0 ? ("image://modicon/" + root.d.iconKey) : ""
                                    asynchronous: true
                                    smooth: true
                                    fillMode: Image.PreserveAspectCrop
                                    visible: status === Image.Ready
                                }

                                Text {
                                    visible: projIconImg.status !== Image.Ready
                                    anchors.centerIn: parent
                                    text: (root.d.title || "MC").substring(0, 2).toUpperCase()
                                    color: blaze.accentSoft
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 18
                                }
                            }
                        }

                        // Title, Type/Platform/Installed Badges, Summary, Categories & Stats
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: root.d.title || "Loading project..."
                                    color: "#F6F7FA"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 18
                                    font.hintingPreference: Font.PreferFullHinting
                                }

                                // Project Type Badge
                                Rectangle {
                                    color: blaze.themeBgFrame
                                    implicitWidth: ptTxt.implicitWidth + 16
                                    implicitHeight: 22
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: blaze.accentTint
                                        border.color: blaze.accentBorderMuted
                                        border.width: 1
                                    }
                                    Text {
                                        id: ptTxt
                                        anchors.centerIn: parent
                                        text: root.projectTypeLabel(root.d.projectType || "mod")
                                        color: blaze.accentSoft
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 9
                                    }
                                }

                                // Platform Badge
                                Rectangle {
                                    color: blaze.themeBgFrame
                                    implicitWidth: platTxt.implicitWidth + 16
                                    implicitHeight: 22
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: (root.d.platform || "modrinth") === "modrinth" ? blaze.themeSuccessBg : "#261810"
                                        border.color: (root.d.platform || "modrinth") === "modrinth" ? "#298A4E" : "#B86624"
                                        border.width: 1
                                    }
                                    Text {
                                        id: platTxt
                                        anchors.centerIn: parent
                                        text: ((root.d.platform || "modrinth") === "curseforge") ? "CURSEFORGE" : "MODRINTH"
                                        color: (root.d.platform || "modrinth") === "modrinth" ? "#6EE69D" : blaze.accentSoft
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                // Installed Version Badge when present in selected instance or server
                                Rectangle {
                                    visible: root.isScopedTarget && root.effectiveInstalledVersion.length > 0
                                    color: blaze.themeBgFrame
                                    implicitWidth: instVerTxt.implicitWidth + 16
                                    implicitHeight: 22
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: root.installState === "update" ? "#2A1F0E" : "#122B1C"
                                        border.color: root.installState === "update" ? "#D68213" : "#28A857"
                                        border.width: 1
                                    }
                                    Text {
                                        id: instVerTxt
                                        anchors.centerIn: parent
                                        text: "Installed: " + root.effectiveInstalledVersion
                                        color: root.installState === "update" ? "#FFCC7A" : "#74F0A3"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            Text {
                                visible: (root.d.summary || "").length > 0
                                text: root.d.summary || ""
                                color: blaze.themeTextSecondary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            // Stats & Categories Strip
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    color: blaze.themeBgInput
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                    implicitWidth: statDlTxt.implicitWidth + 14
                                    implicitHeight: 22
                                    Text {
                                        id: statDlTxt
                                        anchors.centerIn: parent
                                        text: (root.d.downloadsLabel || "-") + " downloads"
                                        color: blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                Rectangle {
                                    color: blaze.themeBgInput
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                    implicitWidth: statFolTxt.implicitWidth + 14
                                    implicitHeight: 22
                                    Text {
                                        id: statFolTxt
                                        anchors.centerIn: parent
                                        text: (root.d.followersLabel || "-") + " followers"
                                        color: blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                Repeater {
                                    model: root.categoriesList
                                    delegate: Rectangle {
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                                        color: blaze.themeBadgeBg
                                        border.color: blaze.themeBorder
                                        border.width: 1
                                        implicitWidth: catTxt.implicitWidth + 14
                                        implicitHeight: 22
                                        Text {
                                            id: catTxt
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                        }
                                    }
                                }
                            }
                        }

                        // Right Actions: Install/Update/Installed + Open on Web
                        ColumnLayout {
                            Layout.alignment: Qt.AlignTop
                            spacing: 8

                            TactileButton {
                                Layout.alignment: Qt.AlignRight
                                text: {
                                    if (root.isModpack) return root.isProjectBusy ? "Installing" : "Install Pack"
                                    if (root.isProjectBusy) return root.installState === "update" ? "Updating" : "Installing"
                                    if (root.installState === "modpack") return "Modpack"
                                    if (root.installState === "installed") return "Installed"
                                    if (root.installState === "update") return "Update"
                                    return "Install"
                                }
                                iconKind: (!root.isModpack && !root.isProjectBusy && (root.installState === "installed" || root.installState === "modpack")) ? "check" : ""
                                variant: {
                                    if (root.isModpack) return "emerald"
                                    if (root.isProjectBusy) return "ghost"
                                    if (root.installState === "installed" || root.installState === "modpack") return "installed"
                                    if (root.installState === "update") return "amber"
                                    return "primary"
                                }
                                fontSize: 12
                                enabledButton: !(root.scopedToServer ? (blaze.serverHubInstallingId.length > 0 || blaze.serverContentUpdating || blaze.serverRunning || blaze.serverBusy) : blaze.modsBusy) &&
                                               Boolean(root.d.projectId) &&
                                               (root.isModpack || (root.installState !== "installed" && root.installState !== "modpack"))
                                implicitWidth: 146
                                implicitHeight: 40
                                ToolTip.visible: isHovered && !root.isModpack
                                ToolTip.delay: 250
                                ToolTip.text: root.installState === "modpack"
                                              ? ("Included in '" + root.targetName + "' modpack. Enable 'Edit modpack as instance' in Settings -> Installation to modify.")
                                              : (root.installState === "update"
                                                 ? ("Update in '" + root.targetName + "' (" + root.effectiveInstalledVersion + " -> " + (root.effectiveLatestVersion || "latest") + ")")
                                                 : (root.installState === "installed"
                                                    ? ("Already installed in '" + root.targetName + "'. Pick another version in the Versions tab.")
                                                    : ("Install compatible version into '" + root.targetName + "' (" + root.targetLoader + " " + root.targetVersion + ")")))
                                onClicked: {
                                    if (root.scopedToServer) {
                                        blaze.installServerHubProject(
                                            root.d.projectId || "",
                                            root.d.title || "",
                                            root.d.slug || "",
                                            root.d.iconUrl || "",
                                            root.primaryAuthorName,
                                            (root.installState === "update" && root.serverInstalledItem) ? (root.serverInstalledItem.latestVersionId || "") : ""
                                        )
                                    } else if (root.isModpack) {
                                        blaze.installModpackFromHub(root.d.platform || "modrinth", root.d.projectId || "", "", root.d.iconUrl || "", root.d.title || "")
                                    } else if (!root.scopedToInstance || (root.d.projectType || "") === "datapack") {
                                        root.requestPickInstanceInstall(
                                            root.d.platform || "modrinth",
                                            root.d.projectId || "",
                                            root.d.projectType || "mod",
                                            "",
                                            root.d.title || "",
                                            root.d.slug || "",
                                            root.d.iconKey || "",
                                            root.d.iconUrl || ""
                                        )
                                    } else {
                                        blaze.installOrUpdateProject(
                                            root.d.platform || "modrinth",
                                            root.d.projectId || "",
                                            root.d.projectType || "mod",
                                            root.d.title || "",
                                            root.d.slug || "",
                                            root.d.installedFileName || "",
                                            root.d.iconUrl || ""
                                        )
                                    }
                                }
                            }

                            TactileButton {
                                visible: (root.d.projectUrl || "").length > 0
                                Layout.alignment: Qt.AlignRight
                                text: "Open Web"
                                iconKind: "external"
                                variant: "ghost"
                                fontSize: 10
                                implicitWidth: 146
                                implicitHeight: 32
                                onClicked: blaze.openUrl(root.d.projectUrl)
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 2. CONTENT TABS BAR + TARGET INSTANCE CONTEXT (with gliding active bar)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Item {
                    id: detailTabStripWrap
                    implicitWidth: detailTabPillsRow.implicitWidth + (blaze.isModernTheme ? 8 : 0)
                    implicitHeight: blaze.isModernTheme ? 44 : 38

                    Rectangle {
                        visible: blaze.isModernTheme
                        anchors.fill: parent
                        radius: Math.round(height / 2)
                        color: blaze.themeBgCard
                        border.width: 1
                        border.color: blaze.themeBorder
                    }

                    readonly property Item activePillItem: {
                        if (root.activeTab === "description") return dtDesc
                        if (root.activeTab === "gallery") return dtGal
                        if (root.activeTab === "changelog") return dtChg
                        if (root.activeTab === "versions") return dtVer
                        return dtDesc
                    }

                    RowLayout {
                        id: detailTabPillsRow
                        anchors.fill: parent
                        anchors.margins: blaze.isModernTheme ? 4 : 0
                        spacing: blaze.isModernTheme ? 4 : 8

                        DetailTabPill { id: dtDesc; tabId: "description"; label: "Description" }
                        DetailTabPill { id: dtGal;  tabId: "gallery";     label: "Gallery";   badgeCount: root.galleryList.length }
                        DetailTabPill { id: dtChg;  tabId: "changelog";   label: "Changelog"; badgeCount: root.changelogsList.length }
                        DetailTabPill { id: dtVer;  tabId: "versions";    label: "Versions";  badgeCount: root.versionsList.length }
                    }

                    Rectangle {
                        visible: !blaze.isModernTheme
                        z: 5
                        x: detailTabStripWrap.activePillItem ? (detailTabStripWrap.activePillItem.x + 3) : 3
                        y: parent.height - 5
                        width: detailTabStripWrap.activePillItem ? Math.max(0, detailTabStripWrap.activePillItem.width - 6) : 0
                        height: 2
                        color: blaze.accentBright
                        Behavior on x { NumberAnimation { duration: 155; easing.type: Easing.OutQuart } }
                        Behavior on width { NumberAnimation { duration: 155; easing.type: Easing.OutQuart } }
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: !root.isModpack
                    text: root.isScopedTarget
                          ? ("Target: " + root.targetName + " (" + root.targetLoader + " " + root.targetVersion + ")")
                          : "Choose an instance when installing"
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }

            // Loading / Error Banner
            Rectangle {
                visible: blaze.projectDetailsBusy || blaze.projectDetailsError.length > 0
                Layout.fillWidth: true
                implicitHeight: 40
                color: blaze.themeBgFrame

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.projectDetailsError.length > 0 ? "#2B1217" : "#221910"
                    border.width: 1
                    border.color: blaze.projectDetailsError.length > 0 ? "#C62D39" : blaze.accentColor
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    BlazeSpinner {
                        visible: blaze.projectDetailsBusy && blaze.projectDetailsError.length === 0
                        size: 24
                        running: blaze.projectDetailsBusy
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Text {
                        text: blaze.projectDetailsError.length > 0
                              ? blaze.projectDetailsError
                              : "Fetching full description, gallery, team, dependencies, and versions..."
                        color: blaze.projectDetailsError.length > 0 ? "#FFD2D6" : "#FFD5AD"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    TactileButton {
                        visible: blaze.projectDetailsError.length > 0
                        text: "Retry"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 26
                        onClicked: blaze.fetchProjectDetails(
                            root.d.platform || "modrinth",
                            root.d.projectId || "",
                            root.d.title || "",
                            root.d.iconKey || "",
                            root.d.projectType || "mod"
                        )
                    }
                }
            }

            // =================================================================
            // 3. TWO-COLUMN BODY (Main Content Left ~75% | Metadata Sidebar Right 286px)
            // =================================================================
            Item {
                id: bodySplitRow
                Layout.fillWidth: true
                implicitHeight: Math.max(mainStageCol.implicitHeight, rightSidebarCol.implicitHeight)

                // -------------------------------------------------------------
                // LEFT MAIN STAGE
                // -------------------------------------------------------------
                ColumnLayout {
                    id: mainStageCol
                    anchors.left: parent.left
                    anchors.right: rightSidebarCol.left
                    anchors.rightMargin: 16
                    anchors.top: parent.top
                    spacing: 14
                    transform: Translate { id: detailTabSlide; x: 0 }

                    ParallelAnimation {
                        id: detailTabAnim
                        NumberAnimation { target: mainStageCol; property: "opacity"; from: 0.74; to: 1.0; duration: 110; easing.type: Easing.OutCubic }
                        NumberAnimation { id: detailTabSlideX; target: detailTabSlide; property: "x"; from: 16; to: 0; duration: 145; easing.type: Easing.OutQuart }
                    }

                    // --- TAB 1: DESCRIPTION ---
                    Rectangle {
                        visible: root.activeTab === "description"
                        Layout.fillWidth: true
                        implicitWidth: mainStageCol.width
                        implicitHeight: descCol.implicitHeight + 44
                        color: blaze.themeBgFrame
                        clip: true

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgCard
                            border.width: 1
                            border.color: blaze.themeBorder

                            ColumnLayout {
                                id: descCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 20
                                spacing: 16

                                Text {
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: Math.max(300, mainStageCol.width - 44)
                                    text: {
                                        var b = root.d.body || ""
                                        if (b.length > 0) return b
                                        if (blaze.projectDetailsBusy) return "Loading project description..."
                                        return (root.d.summary || "No detailed description provided by the author.")
                                    }
                                    textFormat: Boolean(root.d.bodyIsHtml) ? Text.RichText : Text.MarkdownText
                                    wrapMode: Text.WordWrap
                                    color: "#D8DFED"
                                    linkColor: blaze.accentSoft
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 14
                                    lineHeight: 1.45
                                    onLinkActivated: function(link) { blaze.openUrl(link) }
                                }

                                // Featured Gallery Teaser Strip inside Description
                                ColumnLayout {
                                    visible: root.galleryList.length > 0
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: blaze.themeBorder }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "FEATURED SCREENSHOTS"
                                            color: "#9AA2B8"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 10
                                            Layout.fillWidth: true
                                        }
                                        TactileButton {
                                            text: "Open Gallery (" + root.galleryList.length + ")"
                                            variant: "link"
                                            fontSize: 10
                                            onClicked: root.activeTab = "gallery"
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Repeater {
                                            model: Math.min(3, root.galleryList.length)
                                            delegate: Rectangle {
                                                readonly property var gitem: root.galleryList[index]
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 132
                                                color: blaze.themeBgFrame

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusCard
                                                    color: blaze.themeBgInput
                                                    border.width: 1
                                                    border.color: teaserMouse.containsMouse ? blaze.accentBright : blaze.themeBorder
                                                    clip: true

                                                    Image {
                                                        anchors.fill: parent
                                                        source: (gitem && gitem.thumbKey) ? ("image://modicon/" + gitem.thumbKey) : ""
                                                        sourceSize.width: 480
                                                        cache: false
                                                        asynchronous: true
                                                        smooth: true
                                                        fillMode: Image.PreserveAspectCrop
                                                    }
                                                }

                                                MouseArea {
                                                    id: teaserMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.openLightbox(index)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --- TAB 2: GALLERY ---
                    ColumnLayout {
                        visible: root.activeTab === "gallery"
                        Layout.fillWidth: true
                        spacing: 12

                        GridLayout {
                            id: galleryGrid
                            visible: root.galleryList.length > 0
                            Layout.fillWidth: true
                            columns: mainStageCol.width >= 560 ? 2 : 1
                            rowSpacing: 14
                            columnSpacing: 14

                            readonly property real cardWidth: Math.max(240, (mainStageCol.width - (columns - 1) * columnSpacing) / columns)

                            Repeater {
                                model: root.galleryList
                                delegate: Rectangle {
                                    id: galCard
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: galleryGrid.cardWidth
                                    Layout.alignment: Qt.AlignTop
                                    implicitHeight: galCardCol.implicitHeight + 8
                                    color: blaze.themeBgFrame
                                    clip: true

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: galMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                                        border.width: 1
                                        border.color: galMouse.containsMouse ? blaze.accentBright : "#282E40"
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                        Behavior on border.color { ColorAnimation { duration: 100 } }
                                    }

                                    ColumnLayout {
                                        id: galCardCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 4
                                        spacing: 0

                                        // 16:9 High-Res Screenshot Thumbnail
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: Math.round(Math.max(168, Math.min(248, galleryGrid.cardWidth * 0.5625)))
                                            color: blaze.themeBgTopbar
                                            clip: true

                                            Image {
                                                id: galThumbImg
                                                anchors.fill: parent
                                                source: (modelData.thumbKey || "").length > 0
                                                        ? ("image://modicon/" + modelData.thumbKey)
                                                        : ""
                                                sourceSize.width: 720
                                                cache: false
                                                asynchronous: true
                                                smooth: true
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            ColumnLayout {
                                                visible: galThumbImg.status === Image.Loading
                                                anchors.centerIn: parent
                                                spacing: 6

                                                BlazeSpinner {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    size: 34
                                                    running: galThumbImg.status === Image.Loading
                                                }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: "Loading screenshot..."
                                                    color: "#7E869B"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                }
                                            }

                                            // Featured Badge
                                            Rectangle {
                                                visible: Boolean(modelData.featured)
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.margins: 8
                                                color: "#CC050608"
                                                border.color: blaze.accentBright
                                                border.width: 1
                                                implicitWidth: featTxt.implicitWidth + 12
                                                implicitHeight: 20
                                                Text {
                                                    id: featTxt
                                                    anchors.centerIn: parent
                                                    text: "FEATURED"
                                                    color: blaze.accentSoft
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 8
                                                }
                                            }
                                        }

                                        // Caption Footer
                                        ColumnLayout {
                                            visible: (modelData.title || "").length > 0 || (modelData.description || "").length > 0 || (modelData.created || "").length > 0
                                            Layout.fillWidth: true
                                            Layout.margins: 10
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    text: (modelData.title || "").length > 0 ? modelData.title : ("Screenshot #" + (index + 1))
                                                    color: "#F0F2F7"
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    visible: (modelData.created || "").length > 0
                                                    text: modelData.created || ""
                                                    color: "#767E92"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                }
                                            }

                                            Text {
                                                visible: (modelData.description || "").length > 0
                                                text: modelData.description || ""
                                                color: blaze.themeTextMuted
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 12
                                                wrapMode: Text.WordWrap
                                                maximumLineCount: 3
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: galMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openLightbox(index)
                                    }
                                }
                            }
                        }

                        // Empty Gallery Card
                        Rectangle {
                            visible: root.galleryList.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 160
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard
                                border.color: blaze.themeBorder
                                border.width: 1
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    BlazeSpinner {
                                        visible: blaze.projectDetailsBusy
                                        Layout.alignment: Qt.AlignHCenter
                                        size: 42
                                        running: blaze.projectDetailsBusy
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: blaze.projectDetailsBusy ? "Loading gallery..." : "This project does not have gallery screenshots."
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 13
                                    }
                                }
                            }
                        }
                    }

                    // --- TAB 3: CHANGELOG ---
                    ColumnLayout {
                        visible: root.activeTab === "changelog"
                        Layout.fillWidth: true
                        spacing: 10

                        Repeater {
                            model: root.changelogsList
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: chInnerCol.implicitHeight + 28
                                color: blaze.themeBgFrame

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard
                                    border.width: 1
                                    border.color: "#272D3E"
                                }

                                ColumnLayout {
                                    id: chInnerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Rectangle {
                                            readonly property string vt: modelData.versionType || "release"
                                            Layout.preferredWidth: 22
                                            Layout.preferredHeight: 22
                                            color: vt === "release" ? "#153622" : (vt === "beta" ? "#33240F" : "#36161B")
                                            border.width: 1
                                            border.color: vt === "release" ? "#28C764" : (vt === "beta" ? "#E89B2D" : "#E04856")
                                            Text {
                                                anchors.centerIn: parent
                                                text: (parent.vt === "release") ? "R" : (parent.vt === "beta" ? "B" : "A")
                                                color: (parent.vt === "release") ? "#6EF0A0" : (parent.vt === "beta" ? "#FFD080" : "#FF96A0")
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                            }
                                        }

                                        Text {
                                            text: modelData.name || modelData.versionNumber || ""
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: (modelData.loadersLabel || "").length > 0
                                            text: modelData.loadersLabel
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                        }

                                        Text {
                                            text: modelData.datePublished || ""
                                            color: "#858DA2"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#232939" }

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.changelog || ""
                                        textFormat: Text.MarkdownText
                                        wrapMode: Text.WordWrap
                                        color: "#CFD6E6"
                                        linkColor: blaze.accentSoft
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 13
                                        lineHeight: 1.42
                                        onLinkActivated: function(link) { blaze.openUrl(link) }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: root.changelogsList.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 150
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard
                                border.color: blaze.themeBorder
                                border.width: 1
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    BlazeSpinner {
                                        visible: blaze.projectDetailsBusy
                                        Layout.alignment: Qt.AlignHCenter
                                        size: 42
                                        running: blaze.projectDetailsBusy
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: blaze.projectDetailsBusy ? "Loading release changelogs..." : "No release changelogs published for this project."
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 13
                                    }
                                }
                            }
                        }
                    }

                    // --- TAB 4: VERSIONS ---
                    ColumnLayout {
                        visible: root.activeTab === "versions"
                        Layout.fillWidth: true
                        spacing: 10

                        // Filter Toolbar Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: verFilterCol.implicitHeight + 24
                            color: blaze.themeBgFrame

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard
                                border.width: 1
                                border.color: "#272D3E"
                            }

                            ColumnLayout {
                                id: verFilterCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 12
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    MiniFilterChip { label: "All";     active: root.channelFilter === "all";     onPicked: root.channelFilter = "all" }
                                    MiniFilterChip { label: "Release"; active: root.channelFilter === "release"; onPicked: root.channelFilter = "release" }
                                    MiniFilterChip { label: "Beta";    active: root.channelFilter === "beta";    onPicked: root.channelFilter = "beta" }
                                    MiniFilterChip { label: "Alpha";   active: root.channelFilter === "alpha";   onPicked: root.channelFilter = "alpha" }

                                    Item { Layout.fillWidth: true }

                                    CheckBox {
                                        id: compatCheck
                                        visible: !root.isModpack
                                        checked: root.compatibleOnly
                                        text: "Match " + root.targetLoader + " " + root.targetVersion
                                        onCheckedChanged: root.compatibleOnly = checked
                                        indicator: Rectangle {
                                            implicitWidth: 18; implicitHeight: 18
                                            y: parent.height / 2 - height / 2
                                            color: blaze.themeBgFrame
                                            Rectangle {
                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusCard
                                                color: compatCheck.checked ? blaze.accentColor : blaze.themeBgPopup
                                                border.color: compatCheck.checked ? blaze.accentSoft : blaze.themeBorderStrong
                                                border.width: 1
                                                Canvas {
                                                    visible: compatCheck.checked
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
                                            text: compatCheck.text
                                            color: "#CFD6E6"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            leftPadding: compatCheck.indicator.width + 8
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                }

                                // Loader Filter Pills + Full-Width Search Input
                                Flow {
                                    visible: root.loadersRawList.length > 1
                                    Layout.fillWidth: true
                                    spacing: 6
                                    MiniFilterChip {
                                        label: "All Loaders"
                                        active: root.loaderFilter === "all"
                                        onPicked: root.loaderFilter = "all"
                                    }
                                    Repeater {
                                        model: root.loadersList.length
                                        delegate: MiniFilterChip {
                                            label: root.loadersList[index]
                                            active: root.loaderFilter === (root.loadersRawList[index] || "")
                                            onPicked: root.loaderFilter = root.loadersRawList[index] || "all"
                                        }
                                    }
                                }

                                TextField {
                                    id: verSearchField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    text: root.versionSearch
                                    onTextChanged: root.versionSearch = text
                                    placeholderText: "Filter by version number, MC version, or filename..."
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    leftPadding: 12
                                    background: Rectangle {
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: blaze.themeBgInput
                                            border.width: 1
                                            border.color: verSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            text: "Showing " + root.filteredVersions.length + " of " + root.versionsList.length + " versions"
                            color: "#868EA3"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                        }

                        // Filtered Version Rows (lazy-capped for instant tab switching)
                        Repeater {
                            model: Math.min(root.filteredVersions.length, root.versionsLimit)
                            delegate: Rectangle {
                                id: verCard
                                readonly property var v: root.filteredVersions[index]
                                readonly property bool isExp: root.expandedVersionId === (v.versionId || "")
                                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyVersionId === (v.versionId || "")
                                Layout.fillWidth: true
                                implicitHeight: verCardCol.implicitHeight + 22
                                color: blaze.themeBgFrame

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: vRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCard
                                    border.width: 1
                                    border.color: v.isInstalled
                                                  ? "#28804A"
                                                  : (v.matchesInstance ? "#313A50" : blaze.themeBorderSubtle)
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                }

                                HoverHandler { id: vRowHover }

                                ColumnLayout {
                                    id: verCardCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 11
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        // Channel Badge (R / B / A)
                                        Rectangle {
                                            readonly property string vt: v.versionType || "release"
                                            Layout.preferredWidth: 26
                                            Layout.preferredHeight: 26
                                            Layout.alignment: Qt.AlignVCenter
                                            color: vt === "release" ? "#153622" : (vt === "beta" ? "#33240F" : "#36161B")
                                            border.width: 1
                                            border.color: vt === "release" ? "#28C764" : (vt === "beta" ? "#E89B2D" : "#E04856")
                                            Text {
                                                anchors.centerIn: parent
                                                text: (parent.vt === "release") ? "R" : (parent.vt === "beta" ? "B" : "A")
                                                color: (parent.vt === "release") ? "#6EF0A0" : (parent.vt === "beta" ? "#FFD080" : "#FF96A0")
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 160
                                            spacing: 3

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Text {
                                                    text: v.name || v.versionNumber || ""
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                    Layout.maximumWidth: Math.max(160, verCard.width - 420)
                                                }
                                                Text {
                                                    visible: (v.versionNumber || "") !== (v.name || "")
                                                    text: v.versionNumber || ""
                                                    color: blaze.themeTextMuted
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                    Layout.maximumWidth: 160
                                                }
                                                Rectangle {
                                                    visible: !root.isModpack && root.versionMatchesTarget(v)
                                                    color: "#11291A"
                                                    border.color: "#28804A"
                                                    border.width: 1
                                                    implicitWidth: compatDotTxt.implicitWidth + 10
                                                    implicitHeight: 18
                                                    Text {
                                                        id: compatDotTxt
                                                        anchors.centerIn: parent
                                                        text: "COMPATIBLE"
                                                        color: "#6EE69D"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 9
                                                        font.weight: Font.Bold
                                                    }
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            Text {
                                                text: ((v.loadersLabel || "").length > 0 ? (v.loadersLabel + "  |  ") : "") +
                                                      ((v.gameVersionsLabel || "").length > 0 ? ("MC " + v.gameVersionsLabel + "  |  ") : "") +
                                                      (v.datePublished || "") + "  |  " +
                                                      (v.downloadsLabel || "0") + " dl  |  " +
                                                      (v.fileSizeLabel || "-")
                                                color: blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        TactileButton {
                                            visible: (v.changelog || "").length > 0
                                            text: verCard.isExp ? "Hide" : "Notes"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            implicitWidth: 72
                                            onClicked: {
                                                root.expandedVersionId = verCard.isExp ? "" : (v.versionId || "")
                                            }
                                        }

                                        TactileButton {
                                            readonly property bool isVerInstalled: root.versionIsInstalledOnTarget(v)
                                            text: {
                                                if (verCard.isThisBusy) return "Installing"
                                                if (isVerInstalled) return "Installed"
                                                return root.isModpack ? "Install Pack" : "Install"
                                            }
                                            iconKind: (!verCard.isThisBusy && isVerInstalled) ? "check" : ""
                                            variant: {
                                                if (verCard.isThisBusy) return "ghost"
                                                if (isVerInstalled) return "installed"
                                                return root.isModpack ? "emerald" : "primary"
                                            }
                                            fontSize: 10
                                            enabledButton: !(root.scopedToServer ? (blaze.serverHubInstallingId.length > 0 || blaze.serverContentUpdating || blaze.serverRunning || blaze.serverBusy) : blaze.modsBusy) && !isVerInstalled
                                            implicitWidth: root.isModpack ? 116 : 104
                                            implicitHeight: 32
                                            onClicked: {
                                                if (root.scopedToServer) {
                                                    blaze.installServerHubProject(
                                                        root.d.projectId || "",
                                                        root.d.title || "",
                                                        root.d.slug || "",
                                                        root.d.iconUrl || "",
                                                        root.primaryAuthorName,
                                                        v.versionId || ""
                                                    )
                                                } else if (!root.isModpack && !root.scopedToInstance) {
                                                    root.requestPickInstanceInstall(
                                                        root.d.platform || "modrinth",
                                                        root.d.projectId || "",
                                                        root.d.projectType || "mod",
                                                        v.versionId || "",
                                                        root.d.title || "",
                                                        root.d.slug || "",
                                                        root.d.iconKey || "",
                                                        root.d.iconUrl || ""
                                                    )
                                                } else {
                                                    blaze.installSpecificProjectVersion(
                                                        root.d.platform || "modrinth",
                                                        root.d.projectId || "",
                                                        root.d.projectType || "mod",
                                                        v.versionId || "",
                                                        root.d.title || "",
                                                        root.d.slug || "",
                                                        root.d.iconUrl || ""
                                                    )
                                                }
                                            }
                                        }
                                    }

                                    // Expandable Inline Changelog Drawer
                                    Rectangle {
                                        visible: verCard.isExp && (v.changelog || "").length > 0
                                        Layout.fillWidth: true
                                        implicitHeight: expChText.implicitHeight + 20
                                        color: blaze.themeBgInput
                                        border.color: blaze.themeBorderSubtle
                                        border.width: 1

                                        Text {
                                            id: expChText
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 10
                                            text: v.changelog || ""
                                            textFormat: Text.MarkdownText
                                            wrapMode: Text.WordWrap
                                            color: "#CBD3E4"
                                            linkColor: blaze.accentSoft
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            lineHeight: 1.4
                                            onLinkActivated: function(link) { blaze.openUrl(link) }
                                        }
                                    }
                                }
                            }
                        }

                        TactileButton {
                            visible: root.filteredVersions.length > root.versionsLimit
                            Layout.alignment: Qt.AlignHCenter
                            text: "Show More Versions (" + root.versionsLimit + " / " + root.filteredVersions.length + ")"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 34
                            onClicked: root.versionsLimit += 30
                        }

                        Rectangle {
                            visible: root.filteredVersions.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 130
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard
                                border.color: blaze.themeBorder
                                border.width: 1
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    BlazeSpinner {
                                        visible: blaze.projectDetailsBusy
                                        Layout.alignment: Qt.AlignHCenter
                                        size: 42
                                        running: blaze.projectDetailsBusy
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: blaze.projectDetailsBusy ? "Loading versions..." : "No versions match your active filters."
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 13
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // RIGHT METADATA SIDEBAR (Fixed 286px: Compatibility, Links, Creators, Deps, Details)
                // -------------------------------------------------------------
                ColumnLayout {
                    id: rightSidebarCol
                    anchors.right: parent.right
                    anchors.top: parent.top
                    width: 286
                    spacing: 12

                    // 1. Compatibility Card
                    SidebarCard {
                        title: "COMPATIBILITY"

                        // Client / Server Environment Strip (Modrinth)
                        RowLayout {
                            visible: (root.d.clientSide || "").length > 0 && (root.d.clientSide || "") !== "unknown"
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 42
                                color: blaze.themeBgInput
                                border.color: blaze.themeBorderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "CLIENT"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: root.envLabel(root.d.clientSide || "")
                                        color: root.envColor(root.d.clientSide || "")
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 42
                                color: blaze.themeBgInput
                                border.color: blaze.themeBorderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "SERVER"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: root.envLabel(root.d.serverSide || "")
                                        color: root.envColor(root.d.serverSide || "")
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                        }

                        // Loaders
                        Text {
                            visible: root.loadersList.length > 0
                            text: "Loaders"
                            color: "#8B93A8"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Flow {
                            visible: root.loadersList.length > 0
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: root.loadersList
                                delegate: Rectangle {
                                    readonly property bool isSelLdr: modelData.toLowerCase() === root.targetLoader.toLowerCase()
                                    color: isSelLdr ? blaze.accentTint : "#1C212F"
                                    border.color: isSelLdr ? blaze.accentBright : "#30384E"
                                    border.width: 1
                                    implicitWidth: ldrChipTxt.implicitWidth + 14
                                    implicitHeight: 22
                                    Text {
                                        id: ldrChipTxt
                                        anchors.centerIn: parent
                                        text: modelData
                                        color: parent.isSelLdr ? blaze.accentSoft : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }

                        // Supported Minecraft Versions
                        Text {
                            visible: root.gameVersionsList.length > 0
                            text: "Minecraft Versions"
                            color: "#8B93A8"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Flow {
                            visible: root.gameVersionsList.length > 0
                            Layout.fillWidth: true
                            spacing: 5
                            Repeater {
                                model: root.showAllGameVersions
                                       ? root.gameVersionsList.length
                                       : Math.min(14, root.gameVersionsList.length)
                                delegate: Rectangle {
                                    readonly property string gv: root.gameVersionsList[index]
                                    readonly property bool isCurMc: gv === blaze.selectedVersion
                                    color: isCurMc ? blaze.accentTint : blaze.themeBgInput
                                    border.color: isCurMc ? blaze.accentBright : "#282F42"
                                    border.width: 1
                                    implicitWidth: gvTxt.implicitWidth + 12
                                    implicitHeight: 21
                                    Text {
                                        id: gvTxt
                                        anchors.centerIn: parent
                                        text: parent.gv
                                        color: parent.isCurMc ? blaze.accentSoft : "#B8C0D4"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: parent.isCurMc ? Font.Bold : Font.Normal
                                    }
                                }
                            }
                        }

                        TactileButton {
                            visible: root.gameVersionsList.length > 14
                            text: root.showAllGameVersions
                                  ? "Show fewer versions"
                                  : ("Show all " + root.gameVersionsList.length + " versions")
                            variant: "link"
                            fontSize: 10
                            onClicked: root.showAllGameVersions = !root.showAllGameVersions
                        }
                    }

                    // 2. External Links & Donations Card
                    SidebarCard {
                        visible: root.linksList.length > 0 || root.donationList.length > 0
                        title: "LINKS"

                        Repeater {
                            model: root.linksList
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 32
                                color: lkMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                border.color: lkMouse.containsMouse ? blaze.accentBright : blaze.themeBorderSubtle
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    Text {
                                        text: modelData.label || "Link"
                                        color: lkMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: "->"
                                        color: lkMouse.containsMouse ? blaze.accentSoft : blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                }

                                MouseArea {
                                    id: lkMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.openUrl(modelData.url || "")
                                }
                            }
                        }

                        Text {
                            visible: root.donationList.length > 0
                            text: "SUPPORT / DONATE"
                            color: "#D99A4E"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                            Layout.topMargin: 4
                        }

                        Flow {
                            visible: root.donationList.length > 0
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: root.donationList
                                delegate: Rectangle {
                                    color: dnMouse.containsMouse ? "#332211" : "#24190E"
                                    border.color: dnMouse.containsMouse ? blaze.accentSoft : "#9E6424"
                                    border.width: 1
                                    implicitWidth: dnTxt.implicitWidth + 16
                                    implicitHeight: 26
                                    Text {
                                        id: dnTxt
                                        anchors.centerIn: parent
                                        text: modelData.label || "Donate"
                                        color: "#FFD29E"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        id: dnMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.openUrl(modelData.url || "")
                                    }
                                }
                            }
                        }
                    }

                    // 3. Creators / Team Members Card
                    SidebarCard {
                        visible: root.membersList.length > 0
                        title: "CREATORS"

                        Repeater {
                            model: Math.min(root.membersList.length, 12)
                            delegate: RowLayout {
                                readonly property var mb: root.membersList[index]
                                Layout.fillWidth: true
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 30
                                    Layout.preferredHeight: 30
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        color: blaze.themeBgCardHover
                                        border.color: "#323A4F"
                                        border.width: 1
                                        clip: true
                                        Image {
                                            id: memAv
                                            anchors.fill: parent
                                            source: (mb.avatarKey || "").length > 0 ? ("image://modicon/" + mb.avatarKey) : ""
                                            sourceSize: Qt.size(64, 64)
                                            cache: false
                                            asynchronous: true
                                            smooth: true
                                            fillMode: Image.PreserveAspectCrop
                                            visible: status === Image.Ready
                                        }
                                        Text {
                                            visible: memAv.status !== Image.Ready
                                            anchors.centerIn: parent
                                            text: (mb.username || "?").substring(0, 1).toUpperCase()
                                            color: blaze.accentSoft
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 11
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: mb.username || ""
                                        color: "#EFF2F8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: mb.role || "Member"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    // 4. Dependencies Card (Clickable to open dependency's detail page!)
                    SidebarCard {
                        visible: root.depsList.length > 0
                        title: "DEPENDENCIES"

                        Repeater {
                            model: Math.min(root.depsList.length, 10)
                            delegate: Rectangle {
                                readonly property var dep: root.depsList[index]
                                Layout.fillWidth: true
                                implicitHeight: 44
                                color: depMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                border.color: depMouse.containsMouse ? blaze.accentBright : blaze.themeBorderSubtle
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 100 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Rectangle {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: 28
                                        color: "#1B202E"
                                        border.color: "#323A4F"
                                        border.width: 1
                                        clip: true
                                        Image {
                                            id: depImg
                                            anchors.fill: parent
                                            source: (dep.iconKey || "").length > 0 ? ("image://modicon/" + dep.iconKey) : ""
                                            sourceSize: Qt.size(64, 64)
                                            cache: false
                                            asynchronous: true
                                            smooth: true
                                            fillMode: Image.PreserveAspectCrop
                                            visible: status === Image.Ready
                                        }
                                        Text {
                                            visible: depImg.status !== Image.Ready
                                            anchors.centerIn: parent
                                            text: (dep.title || "?").substring(0, 2).toUpperCase()
                                            color: blaze.accentSoft
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 9
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: dep.title || ""
                                            color: "#F0F2F7"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: (dep.dependencyType || "optional").toUpperCase()
                                            color: root.depBadgeColor(dep.dependencyType || "optional")
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                MouseArea {
                                    id: depMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.requestOpenProject(
                                        dep.platform || "modrinth",
                                        dep.projectId || "",
                                        dep.title || "",
                                        dep.iconKey || "",
                                        dep.projectType || "mod"
                                    )
                                }
                            }
                        }
                    }

                    // 5. Technical Details Card (License, Published, Updated, Copy Project ID)
                    SidebarCard {
                        title: "DETAILS"

                        RowLayout {
                            visible: (root.d.licenseName || "").length > 0
                            Layout.fillWidth: true
                            Text {
                                text: "License"
                                color: "#858DA2"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.d.licenseName || ""
                                color: (root.d.licenseUrl || "").length > 0 ? blaze.accentSoft : blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                font.underline: (root.d.licenseUrl || "").length > 0 && licMouse.containsMouse
                                elide: Text.ElideRight
                                Layout.maximumWidth: 165
                                MouseArea {
                                    id: licMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: (root.d.licenseUrl || "").length > 0
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: blaze.openUrl(root.d.licenseUrl)
                                }
                            }
                        }

                        RowLayout {
                            visible: (root.d.published || "").length > 0
                            Layout.fillWidth: true
                            Text {
                                text: "Published"
                                color: "#858DA2"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.d.published || ""
                                color: blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                        }

                        RowLayout {
                            visible: (root.d.updated || "").length > 0
                            Layout.fillWidth: true
                            Text {
                                text: "Updated"
                                color: "#858DA2"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.d.updated || ""
                                color: blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                        }

                        RowLayout {
                            visible: (root.d.projectId || "").length > 0
                            Layout.fillWidth: true
                            Text {
                                text: "Project ID"
                                color: "#858DA2"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            Rectangle {
                                color: pidMouse.containsMouse ? blaze.themeBorderSubtle : blaze.themeBgInput
                                border.color: root.copiedIdFlash ? "#28C764" : blaze.themeBorder
                                border.width: 1
                                implicitWidth: pidTxt.implicitWidth + 12
                                implicitHeight: 22
                                Text {
                                    id: pidTxt
                                    anchors.centerIn: parent
                                    text: root.copiedIdFlash ? "Copied!" : (root.d.projectId || "")
                                    color: root.copiedIdFlash ? "#6EF0A0" : blaze.themeTextSecondary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: pidMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        blaze.copyToClipboard(root.d.projectId || "")
                                        root.copiedIdFlash = true
                                        copiedResetTimer.restart()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 20 }
        }
    }

    // =========================================================================
    // FULL-SCREEN GALLERY LIGHTBOX VIEWER
    // =========================================================================
    Popup {
        id: lightboxPopup
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: parent ? Math.min(parent.width - 48, 1120) : 960
        height: parent ? Math.min(parent.height - 48, 740) : 640
        modal: true
        focus: true
        padding: 0
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        readonly property var curImg: (root.galleryList && root.lightboxIndex >= 0 && root.lightboxIndex < root.galleryList.length)
                                      ? root.galleryList[root.lightboxIndex]
                                      : null

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 90 }
        }

        Overlay.modal: Rectangle { color: "#D6050608" }

        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCardAlt
                border.color: "#363E56"
                border.width: 1
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            focus: lightboxPopup.opened
            Keys.onLeftPressed: {
                if (root.galleryList.length > 1) {
                    root.lightboxIndex = (root.lightboxIndex - 1 + root.galleryList.length) % root.galleryList.length
                }
            }
            Keys.onRightPressed: {
                if (root.galleryList.length > 1) {
                    root.lightboxIndex = (root.lightboxIndex + 1) % root.galleryList.length
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Text {
                    text: (lightboxPopup.curImg && lightboxPopup.curImg.title && lightboxPopup.curImg.title.length > 0)
                          ? lightboxPopup.curImg.title
                          : ((root.d.title || "Gallery") + " — Screenshot " + (root.lightboxIndex + 1))
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: (root.lightboxIndex + 1) + " / " + Math.max(1, root.galleryList.length)
                    color: "#9AA2B8"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                }

                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    onClicked: lightboxPopup.close()
                }
            }

            // Full-Resolution Image Canvas with Prev / Next Navigation
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgRail
                border.color: "#242A3B"
                border.width: 1
                clip: true

                Image {
                    id: fullImg
                    anchors.fill: parent
                    anchors.margins: 8
                    source: (lightboxPopup.curImg && lightboxPopup.curImg.rawKey)
                            ? ("image://modicon/" + lightboxPopup.curImg.rawKey)
                            : ""
                    sourceSize.width: 1920
                    cache: false
                    asynchronous: true
                    smooth: true
                    fillMode: Image.PreserveAspectFit
                }

                ColumnLayout {
                    visible: fullImg.status === Image.Loading
                    anchors.centerIn: parent
                    spacing: 10

                    BlazeSpinner {
                        Layout.alignment: Qt.AlignHCenter
                        size: 54
                        running: fullImg.status === Image.Loading
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Loading full resolution image..."
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                    }
                }

                TactileButton {
                    visible: root.galleryList.length > 1
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    iconKind: "arrow_left"
                    variant: "ghost"
                    implicitWidth: 42
                    implicitHeight: 42
                    onClicked: root.lightboxIndex = (root.lightboxIndex - 1 + root.galleryList.length) % root.galleryList.length
                }

                TactileButton {
                    visible: root.galleryList.length > 1
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    iconKind: "arrow_right"
                    variant: "ghost"
                    implicitWidth: 42
                    implicitHeight: 42
                    onClicked: root.lightboxIndex = (root.lightboxIndex + 1) % root.galleryList.length
                }
            }

            Text {
                visible: Boolean(lightboxPopup.curImg && lightboxPopup.curImg.description && lightboxPopup.curImg.description.length > 0)
                text: (lightboxPopup.curImg && lightboxPopup.curImg.description) ? lightboxPopup.curImg.description : ""
                color: blaze.themeTextSecondary
                font.family: blaze.uiFontFamily
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }
}
