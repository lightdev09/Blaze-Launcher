import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher
import "MaterialList.js" as Materials

Rectangle {
    id: homeRoot
    color: blaze.themeBgPage

    signal requestBackToHome()
    signal requestNewInstance()
    signal requestOpenTab(string tabId)
    signal requestBrowseHub(string projectType, string worldFolder)
    signal requestInstanceSettings(string section)
    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)
    signal requestOpenVersionChangelog(string platform, string projectId, string versionId, string projectTitle, string versionNumber, string iconKey, string author, string projectType)
    signal requestOpenCrashDiagnosis()
    signal requestHostInstanceAsServer(string instanceId)

    // Default directly to Mods workspace (All Instances duplicate grid & Java tab removed)
    property string activeSubTab: "mods"
    property string editingFileRelPath: ""
    property bool creatingFolderInline: false
    property string filesSearchQuery: ""
    property string fileClipMode: ""
    property string fileClipRelPath: ""
    property string fileClipName: ""
    property string menuTargetName: ""
    property string menuTargetRelPath: ""
    property bool menuTargetIsDir: false
    property bool menuTargetSnapshotIgnored: false
    property bool menuConfirmingDelete: false
    property string renamingOldName: ""
    property bool renamingScreenshotMode: false
    property string logSearchQuery: ""
    property bool confirmingHeroDelete: false

    // Per-instance Data Packs state
    property var selectedInstanceWorlds: []
    property string selectedDpWorldFolder: ""
    property var selectedWorldDatapacks: []

    // Screenshots Gallery state
    property string screenshotSearchQuery: ""
    property int lightboxIdx: 0
    property bool confirmingLightboxDelete: false
    readonly property var filteredScreenshots: {
        var src = blaze.instanceScreenshots || []
        var q = homeRoot.screenshotSearchQuery.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var s = src[i]
            if ((s.fileName || "").toLowerCase().indexOf(q) >= 0 ||
                (s.dateLabel || "").toLowerCase().indexOf(q) >= 0) {
                out.push(s)
            }
        }
        return out
    }

    // 3D Schematics Browser state
    property string schematicSearchQuery: ""
    property string activeSchematicPath: ""
    property string activeSchematicTitle: ""
    property bool showSchematicMaterials: false
    property string schematicMaterialsSearch: ""
    property string schemMenuTargetPath: ""
    property string schemMenuTargetName: ""
    property string materialUnit: "Stacks"
    property string materialOrder: "Highest first"
    readonly property var orderedMaterials: Materials.sorted(schematicViewer3d ? schematicViewer3d.materialList : [], materialOrder)
    readonly property var filteredSchematicMaterials: {
        var src = orderedMaterials
        var q = homeRoot.schematicMaterialsSearch.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var it = src[i]
            if ((it.displayName || "").toLowerCase().indexOf(q) >= 0 ||
                (it.blockId || "").toLowerCase().indexOf(q) >= 0) {
                out.push(it)
            }
        }
        return out
    }
    readonly property var filteredSchematics: {
        var src = blaze.instanceSchematics || []
        var q = homeRoot.schematicSearchQuery.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var s = src[i]
            if ((s.fileName || "").toLowerCase().indexOf(q) >= 0 ||
                (s.relPath || "").toLowerCase().indexOf(q) >= 0 ||
                (s.format || "").toLowerCase().indexOf(q) >= 0) {
                out.push(s)
            }
        }
        return out
    }

    // Inline Mod Rollback / Version Switcher state
    property string swCategory: "mods"
    property string swPlatform: "modrinth"
    property string swProjectId: ""
    property string swTitle: ""
    property string swSlug: ""

    // Shared Content Row Three-Dot Menu state (Switch, Pin/Unpin, Changelog, Project Page)
    property string cmCategory: "mods"
    property string cmHubType: "mod"
    property string cmPlatform: "modrinth"
    property string cmProjectId: ""
    property string cmVersionId: ""
    property string cmTitle: ""
    property string cmDisplayName: ""
    property string cmFileName: ""
    property string cmInstalledVersion: ""
    property string cmIconKey: ""
    property string cmIconUrl: ""
    property string cmSlug: ""
    property string cmAuthor: ""
    property bool cmPinned: false
    property bool cmLocked: false
    property string swOldFileName: ""
    property string swIconUrl: ""
    property string swCurrentVersionId: ""
    property string swCurrentVersion: ""
    property bool swCompatibleOnly: true
    property string swSearchQuery: ""
    property string swSolutionHint: ""
    property bool swPinAfter: true

    // Mod Transfer (Move / Copy / Replace with configs) state
    property var trFiles: []
    property string trTitleLabel: ""
    property string trTargetId: ""
    property bool trMoveMode: true
    property bool trIncludeConfigs: true
    property bool trReplaceExisting: true
    property var trPreview: ({})
    property var trOnDone: null
    readonly property var trTargetInstances: {
        var all = blaze.instances || []
        var curId = blaze.selectedId
        var out = []
        for (var i = 0; i < all.length; ++i) {
            if (all[i].id !== curId) out.push(all[i])
        }
        return out
    }

    readonly property var filteredSwitchVersions: {
        var src = blaze.itemVersions || []
        var compat = homeRoot.swCompatibleOnly
        var q = homeRoot.swSearchQuery.trim().toLowerCase()
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var v = src[i]
            if (compat && !v.matchesInstance) continue
            if (q.length > 0) {
                var hay = ((v.name || "") + " " + (v.versionNumber || "") + " " +
                           (v.gameVersionsLabel || "") + " " + (v.fileName || "")).toLowerCase()
                if (hay.indexOf(q) < 0) continue
            }
            out.push(v)
        }
        return out
    }

    function refreshInstanceDatapacks() {
        var ws = blaze.getWorldsForInstance(blaze.selectedId) || []
        selectedInstanceWorlds = ws
        if (ws.length === 0) {
            selectedDpWorldFolder = ""
            selectedWorldDatapacks = []
            return
        }
        var found = false
        for (var i = 0; i < ws.length; ++i) {
            if (ws[i].folderName === selectedDpWorldFolder) { found = true; break }
        }
        if (!found) selectedDpWorldFolder = ws[0].folderName || ""
        selectedWorldDatapacks = selectedDpWorldFolder.length > 0
                                 ? blaze.listWorldDatapacks(blaze.selectedId, selectedDpWorldFolder)
                                 : []
    }

    function openVersionSwitcher(category, hubType, rowModel) {
        swCategory = category
        swPlatform = (rowModel.platform && rowModel.platform.length > 0) ? rowModel.platform : "modrinth"
        swProjectId = rowModel.projectId || ""
        swTitle = (rowModel.projectTitle && rowModel.projectTitle.length > 0) ? rowModel.projectTitle : (rowModel.displayName || "")
        swSlug = rowModel.slug || ""
        swOldFileName = (rowModel.fileName && rowModel.fileName.length > 0) ? rowModel.fileName : (rowModel.displayName || "")
        swIconUrl = rowModel.iconUrl || ""
        swCurrentVersionId = rowModel.versionId || ""
        swCurrentVersion = rowModel.installedVersion || ""
        swCompatibleOnly = true
        swSearchQuery = rowModel.targetSearchHint || ""
        swSolutionHint = rowModel.exactSolution || ""
        swPinAfter = true
        blaze.fetchItemVersions(swPlatform, swProjectId, hubType, swCurrentVersionId)
        versionSwitcherPopup.open()
    }

    function openScreenshotLightbox(idx) {
        var list = filteredScreenshots || []
        if (list.length === 0) return
        lightboxIdx = Math.max(0, Math.min(list.length - 1, idx))
        confirmingLightboxDelete = false
        screenshotLightboxPopup.open()
    }

    function refreshTransferPreview() {
        if (!trTargetId || trTargetId.length === 0 || !trFiles || trFiles.length === 0) {
            trPreview = ({})
            return
        }
        trPreview = blaze.previewTransferModsToInstance(trTargetId, trFiles) || ({})
    }

    function openTransferModsPopup(fileNames, titleLabel, onDoneCallback) {
        if (!fileNames || fileNames.length === 0) return
        trFiles = fileNames
        trTitleLabel = titleLabel || (fileNames.length === 1 ? fileNames[0] : (fileNames.length + " selected mods"))
        trMoveMode = true
        trIncludeConfigs = true
        trReplaceExisting = true
        trOnDone = onDoneCallback || null

        var targets = trTargetInstances || []
        var bestId = ""
        for (var i = 0; i < targets.length; ++i) {
            var inst = targets[i]
            if ((inst.loader || "").toLowerCase() === (blaze.selectedLoader || "").toLowerCase() &&
                inst.mcVersion === blaze.selectedVersion) {
                bestId = inst.id
                break
            }
        }
        if (bestId.length === 0 && targets.length > 0) bestId = targets[0].id
        trTargetId = bestId
        refreshTransferPreview()
        transferModsPopup.open()
    }

    function openContentItemMenu(anchorBtn, category, hubType, rowModel, isLocked) {
        cmCategory = category
        cmHubType = hubType
        cmPlatform = (rowModel.platform && rowModel.platform.length > 0) ? rowModel.platform : "modrinth"
        cmProjectId = rowModel.projectId || ""
        cmVersionId = rowModel.versionId || ""
        cmTitle = (rowModel.projectTitle && rowModel.projectTitle.length > 0) ? rowModel.projectTitle : (rowModel.displayName || "")
        cmDisplayName = rowModel.displayName || ""
        cmFileName = rowModel.fileName || rowModel.displayName || ""
        cmInstalledVersion = rowModel.installedVersion || ""
        cmIconKey = rowModel.iconKey || ""
        cmIconUrl = rowModel.iconUrl || ""
        cmSlug = rowModel.slug || ""
        cmAuthor = rowModel.author || ""
        cmPinned = Boolean(rowModel.pinned)
        cmLocked = Boolean(isLocked)

        var ov = Overlay.overlay
        if (ov && anchorBtn) {
            var pt = anchorBtn.mapToItem(ov, anchorBtn.width - contentItemMenu.width, anchorBtn.height + 4)
            contentItemMenu.x = Math.max(8, Math.min(ov.width - contentItemMenu.width - 8, pt.x))
            var visibleItems = 0
            if (!cmLocked && cmProjectId.length > 0) visibleItems += 1
            if (!cmLocked) visibleItems += 1
            if (cmCategory === "mods") visibleItems += 1
            var estH = Math.max(48, visibleItems * 36 + 16)
            contentItemMenu.y = (pt.y + estH > ov.height - 8)
                ? Math.max(8, pt.y - anchorBtn.height - estH - 8)
                : Math.max(8, pt.y)
        }
        contentItemMenu.open()
    }

    function openFileItemMenu(anchorBtn, itemData) {
        menuTargetName = itemData.name || ""
        menuTargetRelPath = itemData.relPath || ""
        menuTargetIsDir = Boolean(itemData.isDir)
        menuTargetSnapshotIgnored = Boolean(itemData.snapshotIgnored)
        menuConfirmingDelete = false
        var ov = Overlay.overlay
        if (ov && anchorBtn) {
            var pt = anchorBtn.mapToItem(ov, anchorBtn.width - fileItemMenu.width, anchorBtn.height + 4)
            fileItemMenu.x = Math.max(8, Math.min(ov.width - fileItemMenu.width - 8, pt.x))
            var estH = 240
            fileItemMenu.y = (pt.y + estH > ov.height - 8)
                ? Math.max(8, pt.y - anchorBtn.height - estH - 8)
                : Math.max(8, pt.y)
        }
        fileItemMenu.open()
    }

    function openRenamePopup(oldName, isScreenshot) {
        renamingOldName = oldName
        renamingScreenshotMode = Boolean(isScreenshot)
        renameInputField.text = oldName
        renameFilePopup.open()
        renameInputField.forceActiveFocus()
        renameInputField.selectAll()
    }

    onVisibleChanged: {
        if (visible) {
            if (homeRoot.activeSubTab === "files") blaze.refreshInstanceFiles()
            else if (homeRoot.activeSubTab === "logs") blaze.refreshInstanceLogs()
            else if (homeRoot.activeSubTab === "snapshots") blaze.refreshInstanceSnapshots()
            else if (homeRoot.activeSubTab === "screenshots") blaze.refreshInstanceScreenshots()
            else if (homeRoot.activeSubTab === "schematics") blaze.refreshInstanceSchematics()
            else if (homeRoot.activeSubTab === "datapacks") homeRoot.refreshInstanceDatapacks()
        }
    }

    property int lastSubTabIdx: 0
    readonly property var subTabOrder: ["mods", "resourcepacks", "shaderpacks", "datapacks", "screenshots", "schematics", "files", "logs", "snapshots"]

    onActiveSubTabChanged: {
        if (visible) blaze.setDiscordUiContext("instance", activeSubTab)
        var nextIdx = subTabOrder.indexOf(activeSubTab)
        if (nextIdx < 0) nextIdx = 0
        var dir = (nextIdx >= lastSubTabIdx) ? 1 : -1
        lastSubTabIdx = nextIdx
        subTabAnim.stop()
        subTabSlideX.from = dir * 16
        subTabAnim.restart()
    }

    property string lastLoadedInstId: ""

    Connections {
        target: blaze
        function onStateChanged() {
            // Reset inline editor if user switched selected instance
            if (homeRoot.editingFileRelPath.length > 0 && blaze.currentFilesSubpath.length === 0) {
                homeRoot.editingFileRelPath = ""
            }
            if (blaze.selectedId !== homeRoot.lastLoadedInstId) {
                homeRoot.lastLoadedInstId = blaze.selectedId
                homeRoot.activeSchematicPath = ""
                homeRoot.showSchematicMaterials = false
                homeRoot.refreshInstanceDatapacks()
                if (homeRoot.activeSubTab === "files") blaze.refreshInstanceFiles()
                else if (homeRoot.activeSubTab === "logs") blaze.refreshInstanceLogs()
                else if (homeRoot.activeSubTab === "snapshots") blaze.refreshInstanceSnapshots()
                else if (homeRoot.activeSubTab === "screenshots") blaze.refreshInstanceScreenshots()
                else if (homeRoot.activeSubTab === "schematics") blaze.refreshInstanceSchematics()
            }
        }
        function onDatapacksChanged() {
            homeRoot.refreshInstanceDatapacks()
        }
        function onWorldsChanged() {
            homeRoot.refreshInstanceDatapacks()
        }
    }

    Loader {
        id: localDropFileDlg
        property string targetCategory: "mods"
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerDropDlg
                FileDialog {
                    id: innerDropDlg
                    title: "Add File to Instance"
                    nameFilters: localDropFileDlg.targetCategory === "mods" ? ["Minecraft Mods (*.jar)", "All files (*)"] : ["Packs (*.zip)", "All files (*)"]
                    onAccepted: {
                        blaze.importLocalContentFile(localDropFileDlg.targetCategory, selectedFile.toString())
                        Qt.callLater(function() { localDropFileDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { localDropFileDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: instDpImportDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerDpDlg
                FileDialog {
                    id: innerDpDlg
                    title: "Add Data Pack (.zip)"
                    nameFilters: ["Data Packs (*.zip)", "All files (*)"]
                    onAccepted: {
                        blaze.importWorldDatapack(blaze.selectedId, homeRoot.selectedDpWorldFolder, selectedFile.toString())
                        Qt.callLater(function() { instDpImportDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { instDpImportDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: fileManagerImportDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerFmDlg
                FileDialog {
                    id: innerFmDlg
                    title: "Import File into Current Folder"
                    nameFilters: ["All files (*)"]
                    onAccepted: {
                        blaze.importFileToCurrentDir(selectedFile.toString())
                        Qt.callLater(function() { fileManagerImportDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { fileManagerImportDlg.active = false })
                }
            }
        }
    }

    // Beveled OreUI Sub-Tab Button (Optically Centered Text + Badge)
    component SubTabPill: Rectangle {
        id: stp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool activePill: homeRoot.activeSubTab === tabId

        implicitWidth: stpRow.implicitWidth + 28
        implicitHeight: 38
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            id: pillInner
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: stp.activePill ? blaze.accentTint : (stpMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
            border.width: (blaze.isModernTheme && !stp.activePill && !stpMouse.containsMouse) ? 0 : 1
            border.color: stp.activePill ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright) : (stpMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            RowLayout {
                id: stpRow
                anchors.centerIn: parent
                spacing: 8

                Text {
                    text: stp.label
                    color: stp.activePill ? blaze.accentSoft : (stpMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 11
                    font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                    font.hintingPreference: Font.PreferFullHinting
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: stp.badgeCount >= 0
                    Layout.alignment: Qt.AlignVCenter
                    radius: blaze.isModernTheme ? 9 : blaze.themeRadiusSmall
                    color: stp.activePill ? blaze.accentColor : blaze.themeBadgeBg
                    border.width: blaze.isModernTheme ? 0 : 1
                    border.color: stp.activePill ? blaze.accentSoft : blaze.themeBorder
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }
                    implicitWidth: Math.max(20, bTxt.implicitWidth + 10)
                    implicitHeight: 18
                    Text {
                        id: bTxt
                        anchors.centerIn: parent
                        text: String(stp.badgeCount)
                        color: stp.activePill ? "#FFFFFF" : blaze.themeBadgeFg
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }
        }

        MouseArea {
            id: stpMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (homeRoot.activeSubTab === stp.tabId) return
                homeRoot.editingFileRelPath = ""
                if (stp.tabId === "files") blaze.refreshInstanceFiles()
                else if (stp.tabId === "logs") blaze.refreshInstanceLogs()
                else if (stp.tabId === "snapshots") blaze.refreshInstanceSnapshots()
                else if (stp.tabId === "screenshots") blaze.refreshInstanceScreenshots()
                else if (stp.tabId === "schematics") blaze.refreshInstanceSchematics()
                else if (stp.tabId === "datapacks") homeRoot.refreshInstanceDatapacks()
                homeRoot.activeSubTab = stp.tabId
            }
        }
    }

    // Reusable Beveled Text Input Background
    component OreFieldBg: Rectangle {
        property bool focused: false
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: blaze.themeBgInput
            border.width: 1
            border.color: parent.focused ? blaze.accentBright : blaze.themeBorder
        }
    }

    // Reusable Beveled Three-Dots Menu Row
    component MenuRowItem: Rectangle {
        id: mri
        property string label: ""
        property bool dangerItem: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 34
        color: mriHover.containsMouse ? (dangerItem ? "#2B1418" : blaze.accentTint) : blaze.themeBgPopup
        border.width: mriHover.containsMouse ? 1 : 0
        border.color: dangerItem ? "#C62D39" : blaze.accentBorderMuted

        Rectangle {
            visible: mriHover.containsMouse
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 3
            color: mri.dangerItem ? "#FF6E7A" : blaze.accentBright
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            text: mri.label
            color: mri.dangerItem
                   ? (mriHover.containsMouse ? "#FF9AA2" : "#F26D78")
                   : (mriHover.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.pixelFontFamily
            font.pixelSize: 10
            font.hintingPreference: Font.PreferFullHinting
        }

        MouseArea {
            id: mriHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mri.triggered()
        }
    }

    // Reusable Compact Source Filter Pill (All / Modpack / Added by Me)
    component SourceFilterBtn: Rectangle {
        id: sfb
        property string label: ""
        property int count: 0
        property bool active: false
        signal picked()

        implicitWidth: sfbRow.implicitWidth + 18
        implicitHeight: 38
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: sfb.active ? blaze.accentTint : (sfbMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
            border.width: 1
            border.color: sfb.active ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright) : (sfbMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 110 } }
            Behavior on border.color { ColorAnimation { duration: 110 } }

            Rectangle {
                visible: sfb.active && blaze.isVolcanicTheme
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: blaze.accentBright
            }
        }

        RowLayout {
            id: sfbRow
            anchors.centerIn: parent
            spacing: 6

            Text {
                text: sfb.label
                color: sfb.active ? blaze.accentSoft : (sfbMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
                font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                font.hintingPreference: Font.PreferFullHinting
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                radius: blaze.isModernTheme ? 8 : blaze.themeRadiusSmall
                color: sfb.active ? blaze.accentColor : blaze.themeBadgeBg
                border.width: blaze.isModernTheme ? 0 : 1
                border.color: sfb.active ? blaze.accentSoft : blaze.themeBorder
                implicitWidth: Math.max(18, sfbCnt.implicitWidth + 8)
                implicitHeight: 16
                Text {
                    id: sfbCnt
                    anchors.centerIn: parent
                    text: String(sfb.count)
                    color: sfb.active ? "#FFFFFF" : blaze.themeBadgeFg
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 9
                    font.weight: Font.Bold
                }
            }
        }

        MouseArea {
            id: sfbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sfb.picked()
        }
    }

    // Reusable Beveled OreUI Voxel Checkbox (supports checked + indeterminate dash)
    component PackCheckBox: Rectangle {
        id: pcb
        property bool checked: false
        property bool partial: false
        property string tipText: ""
        signal toggled()

        implicitWidth: 20
        implicitHeight: 20
        color: blaze.themeBgFrame

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: (pcb.checked || pcb.partial)
                   ? blaze.accentColor
                   : (pcbMouse.containsMouse ? "#1F2536" : blaze.themeBgCardAlt)
            border.width: 1
            border.color: (pcb.checked || pcb.partial)
                          ? blaze.accentSoft
                          : (pcbMouse.containsMouse ? "#495470" : blaze.themeBorderStrong)
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            Canvas {
                visible: pcb.checked || pcb.partial
                anchors.centerIn: parent
                width: 10
                height: 8
                property bool isChk: pcb.checked
                property bool isPart: pcb.partial
                onIsChkChanged: requestPaint()
                onIsPartChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.fillStyle = "#FFFFFF"
                    if (isChk) {
                        ctx.fillRect(0, 4, 2, 2)
                        ctx.fillRect(2, 6, 2, 2)
                        ctx.fillRect(4, 4, 2, 2)
                        ctx.fillRect(6, 2, 2, 2)
                        ctx.fillRect(8, 0, 2, 2)
                    } else if (isPart) {
                        ctx.fillRect(1, 3, 8, 2)
                    }
                }
            }
        }

        MouseArea {
            id: pcbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
                mouse.accepted = true
                pcb.toggled()
            }
        }

        ToolTip.visible: pcb.tipText.length > 0 && pcbMouse.containsMouse
        ToolTip.delay: 250
        ToolTip.text: pcb.tipText
    }

    // Reusable Inline Content Manager (Mods / Resource Packs / Shaders)
    // Uses an in-place ListModel sync so toggling one switch animates smoothly with ZERO flicker on sibling rows!
    component InlinePackManager: ColumnLayout {
        id: ipm
        property string category: "mods"
        property string hubType: "mod"
        property string emptyHint: "No mods installed in this instance yet."
        property var itemsList: []
        // Quick source filter on modpack instances: "all", "modpack", "custom"
        property string sourceFilter: "all"
        property int modpackCount: 0
        property int customCount: 0
        property int updatableCount: 0
        property bool selectionMode: false
        property var selectedMap: ({})
        property int selectedCount: 0
        property int selectedUpdatableCount: 0
        property int selectedRemovableCount: 0
        property bool confirmingBulkDelete: false
        property string lastInstId: ""
        readonly property string categoryLabel: category === "resourcepacks"
                                                ? "resource packs"
                                                : (category === "shaderpacks" ? "shaders" : "mods")
        spacing: 10

        ListModel { id: packListModel }

        function recomputeSelectionStats() {
            var cnt = 0
            var updCnt = 0
            var remCnt = 0
            for (var i = 0; i < packListModel.count; ++i) {
                var row = packListModel.get(i)
                if (ipm.selectedMap[row.displayName]) {
                    ++cnt
                    var locked = blaze.selectedModpackLocked && Boolean(row.fromModpack)
                    if (!locked) {
                        ++remCnt
                        if (row.hasUpdate && !row.pinned && row.projectId.length > 0) ++updCnt
                    }
                }
            }
            ipm.selectedCount = cnt
            ipm.selectedUpdatableCount = updCnt
            ipm.selectedRemovableCount = remCnt
            if (cnt === 0) ipm.confirmingBulkDelete = false
        }

        function toggleSelected(displayName) {
            var next = Object.assign({}, ipm.selectedMap)
            if (next[displayName]) delete next[displayName]
            else next[displayName] = true
            ipm.selectedMap = next
            ipm.confirmingBulkDelete = false
            ipm.recomputeSelectionStats()
        }

        function toggleSelectAllVisible() {
            var next = {}
            if (packListModel.count > 0 && ipm.selectedCount < packListModel.count) {
                for (var i = 0; i < packListModel.count; ++i) {
                    next[packListModel.get(i).displayName] = true
                }
            }
            ipm.selectedMap = next
            ipm.confirmingBulkDelete = false
            ipm.recomputeSelectionStats()
        }

        function clearSelection() {
            ipm.selectedMap = ({})
            ipm.confirmingBulkDelete = false
            ipm.recomputeSelectionStats()
        }

        function exitSelectionMode() {
            ipm.selectionMode = false
            ipm.clearSelection()
        }

        function selectedFileNamesList() {
            var out = []
            for (var i = 0; i < packListModel.count; ++i) {
                var row = packListModel.get(i)
                if (ipm.selectedMap[row.displayName]) {
                    out.push(row.fileName)
                }
            }
            return out
        }

        Connections {
            target: blaze
            function onStateChanged() {
                if (!blaze.selectedIsModpack && ipm.sourceFilter !== "all") {
                    ipm.sourceFilter = "all"
                }
                if (blaze.selectedId !== ipm.lastInstId) {
                    ipm.lastInstId = blaze.selectedId
                    ipm.exitSelectionMode()
                }
            }
        }

        function setSourceFilter(fk) {
            if (ipm.sourceFilter !== fk) {
                ipm.sourceFilter = fk
                ipm.syncPackModel()
                packListView.positionViewAtBeginning()
            }
        }

        function syncPackModel() {
            if (!ipm.visible) return
            var q = localFilter.text.trim().toLowerCase()
            var src = ipm.itemsList || []
            var mpCnt = 0
            var custCnt = 0
            var updCnt = 0
            var effFilter = blaze.selectedIsModpack ? ipm.sourceFilter : "all"
            var filtered = []
            for (var i = 0; i < src.length; ++i) {
                var it = src[i]
                var isMp = Boolean(it.fromModpack)
                var isPinned = Boolean(it.pinned)
                if (isMp) ++mpCnt
                else ++custCnt
                if (Boolean(it.hasUpdate) && !isPinned && (it.projectId || "").length > 0 && !(blaze.selectedModpackLocked && isMp)) {
                    ++updCnt
                }

                if (effFilter === "modpack" && !isMp) continue
                if (effFilter === "custom" && isMp) continue

                var dn = (it.displayName || "").toLowerCase()
                var pt = (it.projectTitle || "").toLowerCase()
                if (q.length === 0 || dn.indexOf(q) >= 0 || pt.indexOf(q) >= 0) {
                    filtered.push({
                        fileName: String(it.fileName || ""),
                        displayName: String(it.displayName || ""),
                        projectTitle: String(it.projectTitle || ""),
                        author: String(it.author || ""),
                        iconUrl: String(it.iconUrl || ""),
                        iconKey: String(it.iconKey || ""),
                        sizeLabel: String(it.sizeLabel || ""),
                        enabled: Boolean(it.enabled),
                        fromModpack: isMp,
                        pinned: isPinned,
                        hasUpdate: Boolean(it.hasUpdate),
                        platform: String(it.platform || ""),
                        projectId: String(it.projectId || ""),
                        slug: String(it.slug || ""),
                        versionId: String(it.versionId || ""),
                        installedVersion: String(it.installedVersion || ""),
                        latestVersion: String(it.latestVersion || "")
                    })
                }
            }
            ipm.modpackCount = mpCnt
            ipm.customCount = custCnt
            ipm.updatableCount = updCnt

            // In-place update when row keys match -> preserves every delegate & prevents sibling flicker!
            var sameOrder = (packListModel.count === filtered.length)
            if (sameOrder) {
                for (var j = 0; j < filtered.length; ++j) {
                    if (packListModel.get(j).displayName !== filtered[j].displayName) {
                        sameOrder = false
                        break
                    }
                }
            }
            if (sameOrder) {
                for (var k = 0; k < filtered.length; ++k) {
                    var cur = packListModel.get(k)
                    var nxt = filtered[k]
                    if (cur.fileName !== nxt.fileName) packListModel.setProperty(k, "fileName", nxt.fileName)
                    if (cur.enabled !== nxt.enabled) packListModel.setProperty(k, "enabled", nxt.enabled)
                    if (cur.fromModpack !== nxt.fromModpack) packListModel.setProperty(k, "fromModpack", nxt.fromModpack)
                    if (cur.pinned !== nxt.pinned) packListModel.setProperty(k, "pinned", nxt.pinned)
                    if (cur.projectTitle !== nxt.projectTitle) packListModel.setProperty(k, "projectTitle", nxt.projectTitle)
                    if (cur.author !== nxt.author) packListModel.setProperty(k, "author", nxt.author)
                    if (cur.iconUrl !== nxt.iconUrl) packListModel.setProperty(k, "iconUrl", nxt.iconUrl)
                    if (cur.iconKey !== nxt.iconKey) packListModel.setProperty(k, "iconKey", nxt.iconKey)
                    if (cur.sizeLabel !== nxt.sizeLabel) packListModel.setProperty(k, "sizeLabel", nxt.sizeLabel)
                    if (cur.hasUpdate !== nxt.hasUpdate) packListModel.setProperty(k, "hasUpdate", nxt.hasUpdate)
                    if (cur.platform !== nxt.platform) packListModel.setProperty(k, "platform", nxt.platform)
                    if (cur.projectId !== nxt.projectId) packListModel.setProperty(k, "projectId", nxt.projectId)
                    if (cur.slug !== nxt.slug) packListModel.setProperty(k, "slug", nxt.slug)
                    if (cur.versionId !== nxt.versionId) packListModel.setProperty(k, "versionId", nxt.versionId)
                    if (cur.installedVersion !== nxt.installedVersion) packListModel.setProperty(k, "installedVersion", nxt.installedVersion)
                    if (cur.latestVersion !== nxt.latestVersion) packListModel.setProperty(k, "latestVersion", nxt.latestVersion)
                }
                ipm.recomputeSelectionStats()
                return
            }

            packListModel.clear()
            for (var m = 0; m < filtered.length; ++m) {
                packListModel.append(filtered[m])
            }
            ipm.recomputeSelectionStats()
        }

        onItemsListChanged: syncPackModel()
        onVisibleChanged: {
            if (visible) syncPackModel()
            else exitSelectionMode()
        }
        Component.onCompleted: if (visible) syncPackModel()

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            PackCheckBox {
                visible: ipm.selectionMode && packListModel.count > 0
                Layout.alignment: Qt.AlignVCenter
                checked: packListModel.count > 0 && ipm.selectedCount === packListModel.count
                partial: ipm.selectedCount > 0 && ipm.selectedCount < packListModel.count
                tipText: (packListModel.count > 0 && ipm.selectedCount === packListModel.count)
                         ? "Deselect all visible"
                         : "Select all visible (" + packListModel.count + ")"
                onToggled: ipm.toggleSelectAllVisible()
            }

            TextField {
                id: localFilter
                visible: ipm.itemsList.length > 0
                Layout.fillWidth: true
                implicitHeight: 38
                placeholderText: "Search installed " + ipm.category + "..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 12
                leftPadding: 14
                onTextChanged: ipm.syncPackModel()
                background: OreFieldBg { focused: localFilter.activeFocus }
            }

            Item {
                visible: ipm.itemsList.length === 0
                Layout.fillWidth: true
            }

            // Quick Modpack vs Added-by-Me Source Filter (Mods, Resource Packs & Shaders!)
            RowLayout {
                visible: blaze.selectedIsModpack && ipm.itemsList.length > 0
                spacing: 4

                SourceFilterBtn {
                    label: "All"
                    count: ipm.itemsList.length
                    active: ipm.sourceFilter === "all"
                    onPicked: ipm.setSourceFilter("all")
                }
                SourceFilterBtn {
                    label: "Modpack"
                    count: ipm.modpackCount
                    active: ipm.sourceFilter === "modpack"
                    onPicked: ipm.setSourceFilter("modpack")
                }
                SourceFilterBtn {
                    label: "Added by Me"
                    count: ipm.customCount
                    active: ipm.sourceFilter === "custom"
                    onPicked: ipm.setSourceFilter("custom")
                }
            }

            TactileButton {
                visible: ipm.updatableCount > 0
                text: blaze.modsBusy ? "Updating..." : ("Update All (" + ipm.updatableCount + ")")
                variant: "amber"
                fontSize: 11
                enabledButton: !blaze.modsBusy
                implicitHeight: 38
                ToolTip.visible: isHovered
                ToolTip.delay: 200
                ToolTip.text: "Update all " + ipm.updatableCount + " outdated " + ipm.categoryLabel + " in one click"
                onClicked: blaze.updateAllContent(ipm.category)
            }

            TactileButton {
                text: "Browse Hub"
                iconKind: "plus"
                variant: "primary"
                fontSize: 11
                implicitHeight: 38
                onClicked: homeRoot.requestBrowseHub(ipm.hubType, "")
            }

            Item {
                implicitWidth: 38
                implicitHeight: 38

                TactileButton {
                    id: packMoreBtn
                    anchors.fill: parent
                    text: ""
                    iconKind: "dots"
                    variant: "ghost"
                    implicitHeight: 38
                    ToolTip.visible: isHovered
                    ToolTip.delay: 250
                    ToolTip.text: "More options"
                    onClicked: packMorePopup.open()
                }

                Popup {
                    id: packMorePopup
                    x: packMoreBtn.width - width
                    y: packMoreBtn.height + 4
                    width: 210
                    padding: 6
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                    enter: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 125; easing.type: Easing.OutCubic }
                        }
                    }
                    exit: Transition {
                        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
                    }

                    background: Rectangle {
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgPopup
                            border.color: blaze.themeBorderStrong
                            border.width: 1
                        }
                    }

                    contentItem: ColumnLayout {
                        spacing: 2

                        MenuRowItem {
                            visible: ipm.itemsList.length > 0
                            label: ipm.selectionMode ? "Exit selection mode" : "Select items"
                            onTriggered: {
                                packMorePopup.close()
                                if (ipm.selectionMode) ipm.exitSelectionMode()
                                else ipm.selectionMode = true
                            }
                        }

                        MenuRowItem {
                            label: ipm.category === "mods" ? "Add local .jar..." : "Add local .zip..."
                            onTriggered: {
                                packMorePopup.close()
                                localDropFileDlg.targetCategory = ipm.category
                                localDropFileDlg.open()
                            }
                        }

                        MenuRowItem {
                            label: "Open " + ipm.category + " folder"
                            onTriggered: {
                                packMorePopup.close()
                                blaze.openInstanceSubfolder(ipm.category)
                            }
                        }
                    }
                }
            }
        }

        // Bulk Multi-Select Actions Bar (visible when "Select items" is active from the three-dots menu)
        Rectangle {
            visible: ipm.selectionMode
            Layout.fillWidth: true
            implicitHeight: 46
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: blaze.accentTint
                border.color: blaze.accentBorderMuted
                border.width: 1

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 3
                    color: blaze.accentBright
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 8

                Text {
                    text: ipm.selectedCount + " SELECTED"
                    color: "#FFFFFF"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                }

                TactileButton {
                    visible: packListModel.count > 0
                    text: (ipm.selectedCount === packListModel.count && packListModel.count > 0) ? "Deselect All" : "Select All"
                    variant: "link"
                    fontSize: 10
                    onClicked: ipm.toggleSelectAllVisible()
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    visible: ipm.category === "mods"
                    text: "Move / Copy"
                    variant: "primary"
                    fontSize: 10
                    enabledButton: ipm.selectedCount > 0 && homeRoot.trTargetInstances.length > 0
                    implicitHeight: 30
                    ToolTip.visible: isHovered
                    ToolTip.delay: 200
                    ToolTip.text: homeRoot.trTargetInstances.length === 0
                                  ? "Create another instance first to transfer mods"
                                  : "Move or copy selected mods (exact versions + configs) to another instance"
                    onClicked: {
                        var files = ipm.selectedFileNamesList()
                        homeRoot.openTransferModsPopup(
                            files,
                            files.length + " selected mod" + (files.length === 1 ? "" : "s"),
                            function() { ipm.exitSelectionMode() }
                        )
                    }
                }

                TactileButton {
                    text: "Enable"
                    variant: "emerald"
                    fontSize: 10
                    enabledButton: ipm.selectedCount > 0
                    implicitHeight: 30
                    onClicked: blaze.bulkSetContentEnabled(ipm.category, ipm.selectedFileNamesList(), true)
                }

                TactileButton {
                    text: "Disable"
                    variant: "ghost"
                    fontSize: 10
                    enabledButton: ipm.selectedCount > 0
                    implicitHeight: 30
                    onClicked: blaze.bulkSetContentEnabled(ipm.category, ipm.selectedFileNamesList(), false)
                }

                TactileButton {
                    visible: ipm.selectedUpdatableCount > 0
                    text: "Update (" + ipm.selectedUpdatableCount + ")"
                    variant: "amber"
                    fontSize: 10
                    enabledButton: !blaze.modsBusy
                    implicitHeight: 30
                    onClicked: blaze.bulkUpdateContent(ipm.category, ipm.selectedFileNamesList())
                }

                TactileButton {
                    visible: !ipm.confirmingBulkDelete
                    text: "Remove"
                    variant: "danger"
                    fontSize: 10
                    enabledButton: ipm.selectedRemovableCount > 0
                    implicitHeight: 30
                    ToolTip.visible: isHovered && ipm.selectedCount > 0 && ipm.selectedRemovableCount === 0
                    ToolTip.delay: 200
                    ToolTip.text: "All selected items are managed by this modpack. Enable 'Edit modpack as instance' in Settings to remove them."
                    onClicked: ipm.confirmingBulkDelete = true
                }

                TactileButton {
                    visible: ipm.confirmingBulkDelete
                    text: "Confirm Remove (" + ipm.selectedRemovableCount + ")?"
                    variant: "danger"
                    fontSize: 10
                    implicitHeight: 30
                    onClicked: {
                        var files = ipm.selectedFileNamesList()
                        ipm.clearSelection()
                        blaze.bulkDeleteContent(ipm.category, files)
                    }
                }

                TactileButton {
                    text: "Done"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 30
                    onClicked: ipm.exitSelectionMode()
                }
            }
        }

        // Sharp OreUI Drop Zone + Virtualized Items ListView (Zero-Freeze on 100+ Modpacks!)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 220
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: dropArea.containsDrag ? blaze.accentTint : blaze.themeBgCard
                border.width: 1
                border.color: dropArea.containsDrag ? blaze.accentBright : blaze.themeBorder
                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on border.color { ColorAnimation { duration: 120 } }
            }

            DropArea {
                id: dropArea
                anchors.fill: parent
                onDropped: function(drop) {
                    if (drop.hasUrls) {
                        for (var i = 0; i < drop.urls.length; ++i) {
                            blaze.importLocalContentFile(ipm.category, drop.urls[i].toString())
                        }
                    }
                }
            }

            ListView {
                id: packListView
                visible: packListModel.count > 0
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                clip: true
                cacheBuffer: 260
                boundsBehavior: Flickable.StopAtBounds
                model: packListModel

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                delegate: Rectangle {
                    id: packRow
                    readonly property bool itemManagedLocked: blaze.selectedModpackLocked && Boolean(model.fromModpack)
                    readonly property bool isRowSelected: ipm.selectionMode && Boolean(ipm.selectedMap[model.displayName])
                    width: packListView.width - (packListView.ScrollBar.vertical.visible ? 10 : 0)
                    height: 62
                    color: blaze.themeBgFrame

                    HoverHandler { id: pRowHover }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: (ipm.selectionMode || model.projectId.length > 0) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (ipm.selectionMode) {
                                    ipm.toggleSelected(model.displayName)
                                    return
                                }
                                if (model.projectId.length > 0) {
                                    homeRoot.requestOpenProject(
                                        model.platform.length > 0 ? model.platform : "modrinth",
                                        model.projectId,
                                        model.projectTitle.length > 0 ? model.projectTitle : model.displayName,
                                        model.iconKey || "",
                                        ipm.hubType
                                    )
                                }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: packRow.isRowSelected
                                   ? blaze.accentTint
                                   : (pRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCard)
                            border.width: 1
                            border.color: packRow.isRowSelected
                                          ? blaze.accentBright
                                          : (model.hasUpdate && blaze.isVolcanicTheme
                                             ? "#B87822"
                                             : (pRowHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            PackCheckBox {
                                visible: ipm.selectionMode
                                Layout.alignment: Qt.AlignVCenter
                                checked: packRow.isRowSelected
                                onToggled: ipm.toggleSelected(model.displayName)
                            }

                            // Left: Mod / Resource Pack / Shader Icon Thumbnail
                            Rectangle {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBgFrame
                                opacity: model.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgPopup
                                    border.color: model.enabled ? blaze.themeBorderStrong : "#242836"
                                    border.width: 1
                                    clip: true

                                    Image {
                                        id: rowModIcon
                                        anchors.fill: parent
                                        source: model.iconKey.length > 0 ? ("image://modicon/" + model.iconKey) : ""
                                        sourceSize: Qt.size(72, 72)
                                        cache: false
                                        asynchronous: true
                                        smooth: true
                                        fillMode: Image.PreserveAspectCrop
                                        visible: status === Image.Ready
                                    }

                                    // Clean monogram fallback when mod has no online icon
                                    Text {
                                        visible: rowModIcon.status !== Image.Ready
                                        anchors.centerIn: parent
                                        text: (model.projectTitle.length > 0 ? model.projectTitle : model.displayName).substring(0, 2).toUpperCase()
                                        color: blaze.accentSoft
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 12
                                    }
                                }
                            }

                            // Center-Left: Modrinth-style <Name> / by <Author>
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 180
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 3
                                opacity: model.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Text {
                                    text: model.projectTitle.length > 0 ? model.projectTitle : model.displayName
                                    color: pRowHover.hovered ? blaze.themeTextPrimary : blaze.themeTextPrimary
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                    font.hintingPreference: Font.PreferFullHinting
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: model.author.length > 0
                                              ? ("by " + model.author)
                                              : (model.projectId.length > 0 ? model.sizeLabel : ("Local file  |  " + model.sizeLabel))
                                        color: "#8E97AD"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: 260
                                    }

                                    Rectangle {
                                        visible: blaze.selectedIsModpack && !model.fromModpack
                                        color: "#15251C"
                                        border.color: "#2B6A44"
                                        border.width: 1
                                        implicitWidth: custLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: custLbl
                                            anchors.centerIn: parent
                                            text: "ADDED"
                                            color: "#7CE8A5"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        visible: Boolean(model.pinned)
                                        color: "#1B2038"
                                        border.color: "#5C78E6"
                                        border.width: 1
                                        implicitWidth: pinBadgeLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: pinBadgeLbl
                                            anchors.centerIn: parent
                                            text: "PINNED"
                                            color: "#9DB2FF"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        visible: !model.enabled
                                        color: "#222634"
                                        border.color: blaze.themeBorderStrong
                                        border.width: 1
                                        implicitWidth: disLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: disLbl
                                            anchors.centerIn: parent
                                            text: "DISABLED"
                                            color: "#98A0B5"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }

                            // Center-Right: Modrinth-style Clickable <Version> + [Switch] + [Pin] + Subtle Filename
                            ColumnLayout {
                                Layout.preferredWidth: 276
                                Layout.minimumWidth: 180
                                Layout.maximumWidth: 300
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                opacity: model.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: 20

                                        Text {
                                            id: verLinkTxt
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.min(parent.width, implicitWidth)
                                            text: model.installedVersion.length > 0
                                                  ? model.installedVersion
                                                  : model.sizeLabel
                                            color: (model.versionId.length > 0 && verLinkMouse.containsMouse)
                                                   ? blaze.accentSoft
                                                   : (model.hasUpdate && !model.pinned ? "#FFBE5C" : blaze.themeTextSecondary)
                                            Behavior on color { ColorAnimation { duration: 100 } }
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            font.underline: model.versionId.length > 0 && verLinkMouse.containsMouse
                                            elide: Text.ElideRight
                                        }

                                        MouseArea {
                                            id: verLinkMouse
                                            anchors.fill: verLinkTxt
                                            hoverEnabled: true
                                            enabled: model.versionId.length > 0
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: function(mouse) {
                                                mouse.accepted = true
                                                homeRoot.requestOpenVersionChangelog(
                                                    model.platform.length > 0 ? model.platform : "modrinth",
                                                    model.projectId,
                                                    model.versionId,
                                                    model.projectTitle.length > 0 ? model.projectTitle : model.displayName,
                                                    model.installedVersion,
                                                    model.iconKey || "",
                                                    model.author || "",
                                                    ipm.hubType
                                                )
                                            }
                                        }

                                        ToolTip.visible: model.versionId.length > 0 && verLinkMouse.containsMouse
                                        ToolTip.delay: 220
                                        ToolTip.text: "View changes for " + (model.installedVersion || "this version")
                                    }
                                }

                                Text {
                                    text: model.displayName
                                    color: "#677086"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            // Right: [Update?]  [Smooth Toggle Switch]  [Remove]
                            TactileButton {
                                visible: !packRow.itemManagedLocked && !model.pinned && model.hasUpdate && model.projectId.length > 0
                                text: (blaze.modsBusy && blaze.busyProjectId === model.projectId) ? "Updating" : "Update"
                                variant: "amber"
                                fontSize: 11
                                enabledButton: !blaze.modsBusy
                                implicitHeight: 32
                                ToolTip.visible: isHovered
                                ToolTip.delay: 200
                                ToolTip.text: "Update from " + (model.installedVersion || "current") + " to " + (model.latestVersion || "latest")
                                onClicked: blaze.installOrUpdateProject(
                                    model.platform,
                                    model.projectId,
                                    ipm.hubType,
                                    model.projectTitle || model.displayName,
                                    model.slug || "",
                                    model.displayName,
                                    model.iconUrl || ""
                                )
                            }

                            // Theme-Adaptive Toggle Switch (Voxel square in Volcanic, Flat in Classic, Pill + Circle in Modern)
                            Rectangle {
                                id: toggleSwitch
                                Layout.preferredWidth: 46
                                Layout.preferredHeight: 26
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBgFrame
                                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

                                property bool animateReady: false
                                Component.onCompleted: Qt.callLater(function() { toggleSwitch.animateReady = true })

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                    color: model.enabled
                                           ? (swMouse.containsMouse ? "#25BA52" : (blaze.isModernTheme ? "#1BD96A" : "#1FA347"))
                                           : (swMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
                                    border.width: blaze.isModernTheme ? (model.enabled ? 0 : 1) : 1
                                    border.color: model.enabled ? "#5CE083" : blaze.themeBorder
                                    Behavior on color {
                                        enabled: toggleSwitch.animateReady
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on border.color {
                                        enabled: toggleSwitch.animateReady
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }
                                }

                                Rectangle {
                                    id: switchThumb
                                    y: blaze.isModernTheme ? 3 : 4
                                    width: blaze.isModernTheme ? 20 : 18
                                    height: blaze.isModernTheme ? 20 : 18
                                    radius: blaze.isModernTheme ? 10 : (blaze.isClassicTheme ? 2 : 0)
                                    x: model.enabled ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
                                    color: "#FFFFFF"
                                    border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
                                    border.width: blaze.isVolcanicTheme ? 1 : 0

                                    // Subtle top inner specular highlight on thumb (Volcanic only)
                                    Rectangle {
                                        visible: blaze.isVolcanicTheme
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 1
                                        height: 2
                                        color: "#FFFFFF"
                                    }

                                    Behavior on x {
                                        enabled: toggleSwitch.animateReady
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                }

                                MouseArea {
                                    id: swMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var targetFile = model.fileName
                                        packListModel.setProperty(index, "enabled", !model.enabled)
                                        blaze.toggleContentItem(ipm.category, targetFile)
                                    }
                                }

                                ToolTip.visible: swMouse.containsMouse
                                ToolTip.delay: 300
                                ToolTip.text: model.enabled ? "Disable" : "Enable"
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 11
                                enabledButton: !packRow.itemManagedLocked
                                implicitHeight: 32
                                ToolTip.visible: isHovered && packRow.itemManagedLocked
                                ToolTip.delay: 200
                                ToolTip.text: "Bundled by this modpack â€” disable with the toggle switch, or enable 'Edit modpack as instance' in Settings -> Installation to remove."
                                onClicked: blaze.deleteContentItem(ipm.category, model.fileName)
                            }

                            TactileButton {
                                id: rowMoreBtn
                                visible: ipm.category === "mods" || (!packRow.itemManagedLocked && model.projectId.length > 0)
                                text: ""
                                iconKind: "dots"
                                variant: "ghost"
                                implicitWidth: 32
                                implicitHeight: 32
                                ToolTip.visible: isHovered
                                ToolTip.delay: 250
                                ToolTip.text: ipm.category === "mods" ? "Mod actions" : "Version actions"
                                onClicked: homeRoot.openContentItemMenu(rowMoreBtn, ipm.category, ipm.hubType, model, packRow.itemManagedLocked)
                            }
                        }
                }
            }

            ColumnLayout {
                visible: packListModel.count === 0
                anchors.centerIn: parent
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        if (ipm.itemsList.length === 0) return ipm.emptyHint
                        if (localFilter.text.trim().length > 0) return "No matching " + ipm.categoryLabel + " found."
                        if (ipm.sourceFilter === "custom") return "No " + ipm.categoryLabel + " added by you yet."
                        if (ipm.sourceFilter === "modpack") return "No modpack-bundled " + ipm.categoryLabel + " here."
                        return ipm.emptyHint
                    }
                    color: blaze.themeTextSecondary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        if (localFilter.text.trim().length > 0) return "Try clearing your search filter or switching tabs."
                        if (ipm.sourceFilter === "custom") return "Click '+ Browse Hub' or drag and drop files here to add on top of this modpack."
                        if (ipm.sourceFilter === "modpack") return "Switch to 'All' or 'Added by Me' to view your own additions."
                        return "Drag and drop files here, or browse Modrinth and CurseForge."
                    }
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                TactileButton {
                    visible: ipm.itemsList.length === 0 || (ipm.sourceFilter === "custom" && localFilter.text.trim().length === 0)
                    Layout.alignment: Qt.AlignHCenter
                    text: "Browse Modrinth & CurseForge"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: homeRoot.requestBrowseHub(ipm.hubType, "")
                }
            }
        }
    }

    ColumnLayout {
        id: pageMainCol
        visible: homeRoot.activeSchematicPath.length === 0
        anchors.fill: parent
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        anchors.topMargin: 18
        anchors.bottomMargin: 16
        spacing: 14

            // =================================================================
            // 1. EXPANDED BLAZE HERO BANNER (Zero Overlap, Playtime, Settings + Three Dots)
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 226
                color: blaze.themeBgFrame
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.width: 1
                    border.color: "#2C3244"

                    // Optional User Custom Banner Image
                    Image {
                        visible: blaze.selectedBannerUrl.length > 0
                        anchors.fill: parent
                        anchors.margins: 1
                        source: blaze.selectedBannerUrl
                        sourceSize.width: 1400
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                    }

                    // Readability vignette over custom banner
                    Rectangle {
                        visible: blaze.selectedBannerUrl.length > 0
                        anchors.fill: parent
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#DE10131B" }
                            GradientStop { position: 0.55; color: "#A812151E" }
                            GradientStop { position: 1.0; color: "#7812151E" }
                        }
                    }

                    // Default Stepped Volcanic Horizon Artwork when no custom banner is set
                    Canvas {
                        visible: blaze.selectedBannerUrl.length === 0
                        anchors.fill: parent
                        property bool lightMode: blaze.isLightTheme
                        onLightModeChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            var w = width
                            var h = height
                            ctx.clearRect(0, 0, w, h)

                            var grad = ctx.createRadialGradient(w * 0.78, h * 0.48, 12, w * 0.78, h * 0.48, w * 0.52)
                            grad.addColorStop(0.0, lightMode ? "rgba(220, 78, 2, 0.16)" : "rgba(255, 138, 36, 0.30)")
                            grad.addColorStop(0.48, lightMode ? "rgba(220, 78, 2, 0.06)" : "rgba(223, 98, 20, 0.13)")
                            grad.addColorStop(1.0, lightMode ? "rgba(255, 255, 255, 0.0)" : "rgba(21, 24, 33, 0.0)")
                            ctx.fillStyle = grad
                            ctx.fillRect(0, 0, w, h)

                            ctx.fillStyle = lightMode ? "rgba(220, 78, 2, 0.10)" : "rgba(255, 152, 56, 0.18)"
                            ctx.fillRect(w - 256, 36, 72, 72)
                            ctx.fillStyle = lightMode ? "rgba(235, 132, 42, 0.22)" : "rgba(255, 196, 102, 0.34)"
                            ctx.fillRect(w - 244, 48, 48, 48)

                            ctx.fillStyle = lightMode ? "rgba(220, 78, 2, 0.08)" : "rgba(255, 168, 88, 0.12)"
                            ctx.fillRect(w - 370, 44, 64, 10)
                            ctx.fillRect(w - 354, 34, 32, 10)
                            ctx.fillRect(w - 144, 58, 56, 10)

                            var px = 12
                            ctx.fillStyle = lightMode ? "#E2E7F0" : "#1D212E"
                            for (var x1 = Math.floor(w * 0.38); x1 < w; x1 += px) {
                                var i1 = Math.floor(x1 / px)
                                var bh1 = Math.floor(3 + 2.4 * Math.sin(i1 * 0.24) + 1.5 * Math.cos(i1 * 0.41))
                                ctx.fillRect(x1, h - bh1 * px, px, bh1 * px)
                            }

                            ctx.fillStyle = lightMode ? "#D4DCE8" : "#10131B"
                            for (var x2 = Math.floor(w * 0.48); x2 < w; x2 += px) {
                                var i2 = Math.floor(x2 / px)
                                var bh2 = Math.floor(1.8 + 1.5 * Math.cos(i2 * 0.33))
                                ctx.fillRect(x2, h - bh2 * px, px, bh2 * px)
                            }

                            ctx.fillStyle = lightMode ? "rgba(220, 78, 2, 0.35)" : "rgba(255, 174, 84, 0.55)"
                            var sparks = [[0.64, 0.30], [0.71, 0.56], [0.85, 0.24], [0.91, 0.48], [0.76, 0.18]]
                            for (var s = 0; s < sparks.length; ++s) {
                                ctx.fillRect(Math.floor(w * sparks[s][0]), Math.floor(h * sparks[s][1]), 6, 6)
                            }
                        }
                    }

                    // Top inner specular highlight edge (Volcanic only)
                    Rectangle {
                        visible: blaze.isVolcanicTheme
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 2
                        color: "#363E54"
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 26
                        anchors.rightMargin: 26
                        anchors.topMargin: 22
                        anchors.bottomMargin: 22
                        spacing: 14

                        // Row 1: Back-to-Home + Loader + RAM Badges Left | Modrinth-Style [Settings] + [...] Right!
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            TactileButton {
                                text: ""
                                iconKind: "arrow_left"
                                variant: "ghost"
                                implicitWidth: 30
                                implicitHeight: 28
                                ToolTip.visible: isHovered
                                ToolTip.delay: 250
                                ToolTip.text: "Back to Home"
                                onClicked: homeRoot.requestBackToHome()
                            }

                            // Live Running / Preparing Badge ONLY when THIS instance is active
                            Rectangle {
                                visible: blaze.selectedRunning || blaze.selectedLaunching
                                color: blaze.themeBgFrame
                                implicitWidth: runRow.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusControl
                                    color: blaze.selectedRunning ? "#11291A" : blaze.accentTint
                                    border.width: 1
                                    border.color: blaze.selectedRunning ? "#29D66B" : blaze.accentBright
                                }
                                RowLayout {
                                    id: runRow
                                    anchors.centerIn: parent
                                    spacing: 8
                                    BlazeSpinner {
                                        visible: blaze.selectedLaunching && !blaze.selectedRunning
                                        size: 18
                                        running: blaze.selectedLaunching && !blaze.selectedRunning
                                    }
                                    Rectangle {
                                        visible: blaze.selectedRunning
                                        width: 8; height: 8
                                        color: "#2AE86E"
                                    }
                                    Text {
                                        text: blaze.selectedRunning ? "PLAYING NOW" : "PREPARING"
                                        color: "#F0F2F7"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Rectangle {
                                color: blaze.themeBgFrame
                                implicitWidth: ldrLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusControl
                                    color: blaze.accentTint
                                    border.width: 1
                                    border.color: blaze.accentBorderMuted
                                }
                                Text {
                                    id: ldrLbl
                                    anchors.centerIn: parent
                                    text: (blaze.selectedLoader + " " + blaze.selectedVersion).toUpperCase()
                                    color: blaze.accentSoft
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            Rectangle {
                                color: blaze.themeBgFrame
                                implicitWidth: ramLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusControl
                                    color: blaze.themeBadgeBg
                                    border.width: 1
                                    border.color: blaze.themeBorder
                                }
                                Text {
                                    id: ramLbl
                                    anchors.centerIn: parent
                                    text: (blaze.selectedRamMb / 1024).toFixed(1) + " GB RAM"
                                    color: blaze.themeBadgeFg
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }

                            // Clickable Modpack Update Notification Pill (visible when a newer modpack release exists)
                            TactileButton {
                                visible: blaze.selectedHasModpackUpdate && !blaze.selectedLaunching && !blaze.selectedRunning
                                text: "UPDATE: " + (blaze.selectedModpackLatestVersionName.length > 0 ? blaze.selectedModpackLatestVersionName : "NEW")
                                variant: "amber"
                                fontSize: 10
                                enabledButton: !blaze.modsBusy
                                implicitHeight: 28
                                ToolTip.visible: isHovered
                                ToolTip.delay: 200
                                ToolTip.text: "Update modpack to " + (blaze.selectedModpackLatestVersionName || "latest version") +
                                              " (preserves worlds, settings, and your added mods)"
                                onClicked: blaze.reinstallOrSwitchModpack(blaze.selectedModpackLatestVersionId)
                            }

                            // Clickable Crash Diagnosis Pill (visible when an instance crash was diagnosed)
                            TactileButton {
                                visible: Boolean(blaze.crashDiagnosis && blaze.crashDiagnosis.hasCrash)
                                text: "CRASH: " + (blaze.crashDiagnosis.categoryLabel || "DIAGNOSIS")
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 28
                                ToolTip.visible: isHovered
                                ToolTip.delay: 200
                                ToolTip.text: (blaze.crashDiagnosis.title || "Crash detected") + " â€” click to open crash diagnosis popup"
                                onClicked: homeRoot.requestOpenCrashDiagnosis()
                            }

                            Item { Layout.fillWidth: true }

                            // Collapsed Modrinth-Style [ Settings ] + [ ... ] Buttons!
                            TactileButton {
                                text: "Settings"
                                iconKind: "gear"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 38
                                onClicked: homeRoot.requestInstanceSettings("general")
                            }

                            Item {
                                implicitWidth: 38
                                implicitHeight: 38

                                TactileButton {
                                    id: threeDotsBtn
                                    anchors.fill: parent
                                    text: ""
                                    iconKind: "dots"
                                    variant: "ghost"
                                    implicitHeight: 38
                                    onClicked: {
                                        homeRoot.confirmingHeroDelete = false
                                        moreActionsPopup.open()
                                    }
                                }

                                Popup {
                                    id: moreActionsPopup
                                    x: threeDotsBtn.width - width
                                    y: threeDotsBtn.height + 4
                                    width: 236
                                    padding: 6
                                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                    enter: Transition {
                                        ParallelAnimation {
                                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
                                            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 125; easing.type: Easing.OutCubic }
                                        }
                                    }
                                    exit: Transition {
                                        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
                                    }

                                    background: Rectangle {
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: blaze.themeBgPopup
                                            border.color: blaze.themeBorderStrong
                                            border.width: 1
                                        }
                                    }

                                    contentItem: ColumnLayout {
                                        spacing: 2

                                        MenuRowItem {
                                            visible: Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                            enabled: !blaze.syncBusy && !blaze.selectedRunning
                                            opacity: enabled ? 1.0 : 0.45
                                            label: Boolean(blaze.selectedInstanceConfig.hasSyncUpdate)
                                                   ? "Sync from Origin (Update)"
                                                   : "Sync from Origin"
                                            onTriggered: { moreActionsPopup.close(); blaze.pullInstanceFromOrigin(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Host as Dedicated Server..."
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestHostInstanceAsServer(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Open Instance Folder"
                                            onTriggered: { moreActionsPopup.close(); blaze.openInstanceFolder(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Create Desktop Shortcut"
                                            onTriggered: { moreActionsPopup.close(); blaze.createDesktopShortcut(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Duplicate Instance"
                                            onTriggered: { moreActionsPopup.close(); blaze.duplicateInstance(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Export Portable .zip..."
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestInstanceSettings("general") }
                                        }
                                        MenuRowItem {
                                            label: "Export as .mrpack..."
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestInstanceSettings("mrpack") }
                                        }
                                        MenuRowItem {
                                            label: "Verify / Reinstall Files"
                                            onTriggered: { moreActionsPopup.close(); blaze.reinstallOrSwitchModpack("") }
                                        }
                                        Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }
                                        MenuRowItem {
                                            visible: blaze.instances.length > 1 && !homeRoot.confirmingHeroDelete
                                            label: "Delete Instance"
                                            dangerItem: true
                                            onTriggered: homeRoot.confirmingHeroDelete = true
                                        }
                                        MenuRowItem {
                                            visible: blaze.instances.length > 1 && homeRoot.confirmingHeroDelete
                                            label: "Confirm Delete?"
                                            dangerItem: true
                                            onTriggered: {
                                                homeRoot.confirmingHeroDelete = false
                                                moreActionsPopup.close()
                                                blaze.deleteInstance(blaze.selectedId)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Row 2: Instance Icon + Generously Spaced Title & Playtime/Last-Played Subtitle (ZERO overlap!)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                Layout.preferredWidth: 54
                                Layout.preferredHeight: 54
                                Layout.alignment: Qt.AlignVCenter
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
                                        width: 40
                                        height: 40
                                        sourceSize: Qt.size(80, 80)
                                        asynchronous: true
                                        source: blaze.selectedIconUrl
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 8

                                Text {
                                    text: blaze.selectedName
                                    color: blaze.selectedBannerUrl.length > 0 ? "#FFFFFF" : blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 24
                                    font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.Bold
                                    font.hintingPreference: Font.PreferFullHinting
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: blaze.instanceMods.length + (blaze.instanceMods.length === 1 ? " mod" : " mods") +
                                          (blaze.showPlaytime ? ("  |  " + blaze.selectedPlayTime) : "") +
                                          "  |  Last played: " + blaze.selectedLastPlayed
                                    color: blaze.selectedBannerUrl.length > 0 ? "#D6DCE8" : blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Sharp Voxel Progress Bar when Preparing THIS instance
                        Rectangle {
                            visible: blaze.selectedLaunching
                            Layout.fillWidth: true
                            height: 10
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgInput
                                Rectangle {
                                    width: parent.width * (blaze.progressPercent / 100.0)
                                    height: parent.height
                                    color: blaze.accentBright
                                    Behavior on width { NumberAnimation { duration: 120 } }
                                }
                            }
                        }

                        // Row 3: Clean Bottom Action Bar -> Stacked VERSION OreComboBox + Chunky Play Right!
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                visible: blaze.selectedLaunching
                                text: blaze.statusText
                                color: blaze.selectedBannerUrl.length > 0 ? "#FFCA99" : blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Item {
                                visible: !blaze.selectedLaunching
                                Layout.fillWidth: true
                            }

                            OreComboBox {
                                id: heroVerCombo
                                Layout.preferredWidth: 228
                                implicitHeight: 48
                                enabled: !blaze.selectedLaunching && !blaze.selectedRunning && !blaze.selectedModpackLocked
                                opacity: blaze.selectedModpackLocked ? 0.62 : 1.0
                                label: "VERSION"
                                displayValue: blaze.selectedLoader.toLowerCase() + "-" + blaze.selectedVersion
                                model: blaze.versionOptions
                                currentIndex: {
                                    var idx = blaze.versionOptions.indexOf(blaze.selectedVersion)
                                    return idx >= 0 ? idx : 0
                                }
                                ToolTip.visible: hovered && blaze.selectedModpackLocked
                                ToolTip.delay: 200
                                ToolTip.text: "Locked by modpack. Switch modpack version or enable 'Edit modpack as instance' in Settings -> Installation."
                                onActivated: function(index) {
                                    if (index >= 0 && index < blaze.versionOptions.length)
                                        blaze.changeSelectedVersion(blaze.versionOptions[index])
                                }
                            }

                            TactileButton {
                                Layout.preferredWidth: 178
                                implicitHeight: 48
                                text: blaze.selectedRunning ? "Stop" : (blaze.selectedLaunching ? "Cancel" : "Play")
                                variant: (blaze.selectedRunning || blaze.selectedLaunching) ? "danger" : "emerald"
                                enabledButton: !blaze.isBusy || blaze.selectedLaunching || blaze.selectedRunning
                                fontSize: 16
                                showPlayTriangle: !blaze.selectedRunning && !blaze.selectedLaunching
                                onClicked: blaze.playSelected()
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 2. MODRINTH-STYLE INSTANCE WORKSPACE TABS (with gliding active bar)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Item {
                    id: subTabStripWrap
                    implicitWidth: subTabPillsRow.implicitWidth
                    implicitHeight: 38

                    readonly property Item activePillItem: {
                        if (homeRoot.activeSubTab === "mods") return pillMods
                        if (homeRoot.activeSubTab === "resourcepacks") return pillRpacks
                        if (homeRoot.activeSubTab === "shaderpacks") return pillShaders
                        if (homeRoot.activeSubTab === "datapacks") return pillDatapacks
                        if (homeRoot.activeSubTab === "screenshots") return pillShots
                        if (homeRoot.activeSubTab === "schematics") return pillSchematics
                        if (homeRoot.activeSubTab === "files") return pillFiles
                        if (homeRoot.activeSubTab === "logs") return pillLogs
                        if (homeRoot.activeSubTab === "snapshots") return pillSnapshots
                        return pillMods
                    }

                    RowLayout {
                        id: subTabPillsRow
                        anchors.fill: parent
                        spacing: 6

                        SubTabPill { id: pillMods;       tabId: "mods";          label: "Mods";           badgeCount: blaze.instanceMods.length }
                        SubTabPill { id: pillRpacks;     tabId: "resourcepacks"; label: "Resource Packs"; badgeCount: blaze.instanceResourcePacks.length }
                        SubTabPill { id: pillShaders;    tabId: "shaderpacks";   label: "Shaders";        badgeCount: blaze.instanceShaderPacks.length }
                        SubTabPill { id: pillDatapacks;  tabId: "datapacks";     label: "Data Packs";     badgeCount: homeRoot.selectedWorldDatapacks.length }
                        SubTabPill { id: pillShots;      tabId: "screenshots";   label: "Screenshots";    badgeCount: blaze.instanceScreenshots.length }
                        SubTabPill { id: pillSchematics; tabId: "schematics";    label: "Schematics";     badgeCount: blaze.instanceSchematics.length }
                        SubTabPill { id: pillFiles;      tabId: "files";         label: "Files";          badgeCount: -1 }
                        SubTabPill { id: pillLogs;       tabId: "logs";          label: "Logs";           badgeCount: -1 }
                        SubTabPill { id: pillSnapshots;  tabId: "snapshots";     label: "Snapshots";      badgeCount: blaze.instanceSnapshotsCount > 0 ? blaze.instanceSnapshotsCount : -1 }
                    }

                    // Single gliding molten underline indicator (Volcanic & Classic only; Modern uses pill highlight)
                    Rectangle {
                        visible: !blaze.isModernTheme
                        z: 5
                        x: subTabStripWrap.activePillItem ? (subTabStripWrap.activePillItem.x + 3) : 3
                        y: parent.height - 5
                        width: subTabStripWrap.activePillItem ? Math.max(0, subTabStripWrap.activePillItem.width - 6) : 0
                        height: 2
                        color: blaze.accentBright
                        Behavior on x { NumberAnimation { duration: 155; easing.type: Easing.OutQuart } }
                        Behavior on width { NumberAnimation { duration: 155; easing.type: Easing.OutQuart } }
                    }
                }

                Item { Layout.fillWidth: true }

                // Rotating Blaze Rods Sync Indicator (shown while checking updates & authors)
                Rectangle {
                    id: blazeSyncPill
                    objectName: "blazeSyncPill"
                    property bool previewSyncing: false
                    readonly property bool showSync: blaze.contentSyncing || previewSyncing
                    visible: opacity > 0.01
                    opacity: showSync ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    implicitWidth: syncRow.implicitWidth + 22
                    implicitHeight: 36
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: blaze.accentTint
                        border.color: blaze.accentBorderMuted
                        border.width: 1
                    }

                    RowLayout {
                        id: syncRow
                        anchors.centerIn: parent
                        spacing: 8

                        BlazeSpinner {
                            size: 24
                            running: blazeSyncPill.showSync
                        }

                        Text {
                            text: "Checking updates..."
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }
                }
            }

            // =================================================================
            // GPU-ANIMATED INSTANCE SUB-TAB STAGE (Mods, RPs, Shaders, Data Packs, Screenshots, Files, Logs)
            // =================================================================
            Item {
                id: subTabStage
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                transform: Translate { id: subTabSlide; x: 0 }

                ParallelAnimation {
                    id: subTabAnim
                    NumberAnimation {
                        target: subTabStage
                        property: "opacity"
                        from: 0.74
                        to: 1.0
                        duration: 110
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        id: subTabSlideX
                        target: subTabSlide
                        property: "x"
                        from: 16
                        to: 0
                        duration: 145
                        easing.type: Easing.OutQuart
                    }
                }

                // SUB-TABS 1/2/3: MODS, RESOURCE PACKS, SHADERS (Virtualized ListView!)
                InlinePackManager {
                    visible: homeRoot.activeSubTab === "mods"
                    anchors.fill: parent
                    category: "mods"
                    hubType: "mod"
                    emptyHint: "No mods installed in '" + blaze.selectedName + "' yet."
                    itemsList: blaze.instanceMods
                }

                InlinePackManager {
                    visible: homeRoot.activeSubTab === "resourcepacks"
                    anchors.fill: parent
                    category: "resourcepacks"
                    hubType: "resourcepack"
                    emptyHint: "No resource packs installed in '" + blaze.selectedName + "' yet."
                    itemsList: blaze.instanceResourcePacks
                }

                InlinePackManager {
                    visible: homeRoot.activeSubTab === "shaderpacks"
                    anchors.fill: parent
                    category: "shaderpacks"
                    hubType: "shader"
                    emptyHint: "No shader packs installed in '" + blaze.selectedName + "' yet."
                    itemsList: blaze.instanceShaderPacks
                }

                // SUB-TAB: PER-WORLD DATA PACKS MANAGER
                ColumnLayout {
                    visible: homeRoot.activeSubTab === "datapacks"
                    anchors.fill: parent
                    spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    OreComboBox {
                        visible: homeRoot.selectedInstanceWorlds.length > 0
                        Layout.preferredWidth: 280
                        implicitHeight: 40
                        label: "WORLD"
                        model: homeRoot.selectedInstanceWorlds
                        textRole: "displayName"
                        displayValue: {
                            for (var i = 0; i < homeRoot.selectedInstanceWorlds.length; ++i) {
                                if (homeRoot.selectedInstanceWorlds[i].folderName === homeRoot.selectedDpWorldFolder) {
                                    return homeRoot.selectedInstanceWorlds[i].displayName || homeRoot.selectedInstanceWorlds[i].folderName
                                }
                            }
                            return homeRoot.selectedDpWorldFolder
                        }
                        currentIndex: {
                            for (var i = 0; i < homeRoot.selectedInstanceWorlds.length; ++i) {
                                if (homeRoot.selectedInstanceWorlds[i].folderName === homeRoot.selectedDpWorldFolder) return i
                            }
                            return 0
                        }
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < homeRoot.selectedInstanceWorlds.length) {
                                homeRoot.selectedDpWorldFolder = homeRoot.selectedInstanceWorlds[idx].folderName || ""
                                homeRoot.selectedWorldDatapacks = blaze.listWorldDatapacks(blaze.selectedId, homeRoot.selectedDpWorldFolder)
                            }
                        }
                    }

                    Text {
                        visible: homeRoot.selectedInstanceWorlds.length === 0
                        text: "No saved worlds in '" + blaze.selectedName + "' yet."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 13
                    }

                    Item { Layout.fillWidth: true }

                    TactileButton {
                        text: "Browse Data Packs"
                        iconKind: "plus"
                        variant: "primary"
                        fontSize: 11
                        enabledButton: homeRoot.selectedDpWorldFolder.length > 0
                        implicitHeight: 38
                        onClicked: homeRoot.requestBrowseHub("datapack", homeRoot.selectedDpWorldFolder)
                    }

                    TactileButton {
                        text: "Add .zip..."
                        variant: "ghost"
                        fontSize: 11
                        enabledButton: homeRoot.selectedDpWorldFolder.length > 0
                        implicitHeight: 38
                        onClicked: instDpImportDlg.open()
                    }

                    TactileButton {
                        text: "Folder"
                        variant: "ghost"
                        fontSize: 11
                        enabledButton: homeRoot.selectedDpWorldFolder.length > 0
                        implicitHeight: 38
                        onClicked: blaze.openWorldDatapacksFolder(blaze.selectedId, homeRoot.selectedDpWorldFolder)
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: dpDropArea.containsDrag ? blaze.accentTint : blaze.themeBgCard
                        border.width: 1
                        border.color: dpDropArea.containsDrag ? blaze.accentBright : blaze.themeBorder
                    }

                    DropArea {
                        id: dpDropArea
                        anchors.fill: parent
                        enabled: homeRoot.selectedDpWorldFolder.length > 0
                        onDropped: function(drop) {
                            if (drop.hasUrls && homeRoot.selectedDpWorldFolder.length > 0) {
                                for (var i = 0; i < drop.urls.length; ++i) {
                                    blaze.importWorldDatapack(blaze.selectedId, homeRoot.selectedDpWorldFolder, drop.urls[i].toString())
                                }
                            }
                        }
                    }

                    ListView {
                        id: instDpList
                        visible: homeRoot.selectedWorldDatapacks.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        clip: true
                        model: homeRoot.selectedWorldDatapacks
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            width: instDpList.width - (instDpList.ScrollBar.vertical.visible ? 10 : 0)
                            height: 58
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt
                                border.color: modelData.enabled ? "#2F3649" : "#222634"
                                border.width: 1
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    opacity: modelData.enabled ? 1.0 : 0.55
                                    Text {
                                        text: modelData.displayName || modelData.fileName
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: (modelData.sizeLabel || "") + (modelData.enabled ? "" : "  |  DISABLED")
                                        color: "#8E97AD"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 46
                                    Layout.preferredHeight: 26
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: modelData.enabled ? "#1FA347" : blaze.themeBorderSubtle
                                        border.color: modelData.enabled ? "#5CE083" : "#3A4259"
                                        border.width: 1
                                    }
                                    Rectangle {
                                        y: 4
                                        width: 18
                                        height: 18
                                        x: modelData.enabled ? (parent.width - width - 4) : 4
                                        color: "#FFFFFF"
                                        border.color: blaze.themeBgFrame
                                        border.width: 1
                                        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.toggleWorldDatapack(blaze.selectedId, homeRoot.selectedDpWorldFolder, modelData.fileName)
                                    }
                                }

                                TactileButton {
                                    text: "Remove"
                                    variant: "danger"
                                    fontSize: 11
                                    implicitHeight: 32
                                    onClicked: blaze.deleteWorldDatapack(blaze.selectedId, homeRoot.selectedDpWorldFolder, modelData.fileName)
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: homeRoot.selectedWorldDatapacks.length === 0
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: homeRoot.selectedInstanceWorlds.length === 0
                                  ? "Create a singleplayer world in Minecraft first."
                                  : "No data packs installed in this world yet."
                            color: blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: homeRoot.selectedInstanceWorlds.length === 0
                                  ? "Data packs are stored per-world inside saves/<world>/datapacks/."
                                  : "Drag and drop .zip data packs here, or browse Modrinth & CurseForge."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }
                        TactileButton {
                            visible: homeRoot.selectedDpWorldFolder.length > 0
                            Layout.alignment: Qt.AlignHCenter
                            text: "Browse Data Packs"
                            iconKind: "plus"
                            variant: "primary"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: homeRoot.requestBrowseHub("datapack", homeRoot.selectedDpWorldFolder)
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB: BUILT-IN SCREENSHOTS GALLERY
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "screenshots"
                anchors.fill: parent
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    TextField {
                        id: shotSearchField
                        Layout.fillWidth: true
                        implicitHeight: 38
                        placeholderText: "Search screenshots by filename or date..."
                        placeholderTextColor: blaze.themeTextDim
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 14
                        onTextChanged: homeRoot.screenshotSearchQuery = text
                        background: OreFieldBg { focused: shotSearchField.activeFocus }
                    }

                    TactileButton {
                        text: "Refresh"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: blaze.refreshInstanceScreenshots()
                    }

                    TactileButton {
                        text: "Open Folder"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: blaze.revealScreenshot("")
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard
                        border.color: blaze.themeBorder
                        border.width: 1
                    }

                    GridView {
                        id: shotGrid
                        visible: homeRoot.filteredScreenshots.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        property int cols: Math.max(2, Math.floor((width - 10) / 245))
                        cellWidth: Math.floor((width - 10) / cols)
                        cellHeight: Math.round(cellWidth * 0.62) + 42
                        model: homeRoot.filteredScreenshots
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Item {
                            width: shotGrid.cellWidth
                            height: shotGrid.cellHeight

                            Rectangle {
                                id: shotCard
                                anchors.fill: parent
                                anchors.margins: 5
                                color: blaze.themeBgFrame

                                HoverHandler { id: shotHover }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: shotHover.hovered ? "#1F2534" : blaze.themeButtonGhostBg
                                    border.width: 1
                                    border.color: shotHover.hovered ? blaze.accentBright : blaze.themeBorder
                                    Behavior on border.color { ColorAnimation { duration: 100 } }
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    spacing: 4

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: modelData.fileUrl || ""
                                            sourceSize.width: 420
                                            asynchronous: true
                                            cache: false
                                            smooth: true
                                            fillMode: Image.PreserveAspectCrop
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: function(mouse) {
                                                if (mouse.button === Qt.RightButton) {
                                                    screenshotActionMenu.openFor(shotDotsBtn, modelData.fileName || "")
                                                } else {
                                                    homeRoot.openScreenshotLightbox(index)
                                                }
                                            }
                                        }

                                        // Clean Three-Dot Actions Button (replaces cluttered hover strip)
                                        TactileButton {
                                            id: shotDotsBtn
                                            visible: shotHover.hovered || (screenshotActionMenu.opened && screenshotActionMenu.targetFileName === (modelData.fileName || ""))
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 6
                                            text: ""
                                            iconKind: "dots"
                                            variant: "ghost"
                                            implicitWidth: 28
                                            implicitHeight: 28
                                            onClicked: screenshotActionMenu.openFor(shotDotsBtn, modelData.fileName || "")
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        Layout.rightMargin: 4
                                        Layout.bottomMargin: 2
                                        spacing: 6

                                        Text {
                                            text: modelData.fileName || ""
                                            color: "#E8ECF6"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: (modelData.resolutionLabel || modelData.sizeLabel || "")
                                            color: "#7E879D"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: homeRoot.filteredScreenshots.length === 0
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: blaze.instanceScreenshots.length === 0
                                  ? "No screenshots in '" + blaze.selectedName + "' yet."
                                  : "No screenshots match your filter."
                            color: blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: blaze.instanceScreenshots.length === 0
                                  ? "Press F2 in Minecraft to capture screenshots â€” they will appear here automatically."
                                  : "Try clearing the search box."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 3C: BUILT-IN 3D SCHEMATICS BROWSER (.litematic/.schem/.nbt)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "schematics"
                anchors.fill: parent
                spacing: 10

                Loader {
                    id: importSchematicFileDlg
                    active: false
                    function open() { active = true; if (item) item.dlg.open() }
                    sourceComponent: Component {
                        Item {
                            property alias dlg: sfd
                            FileDialog {
                                id: sfd
                                title: "Import Schematic"
                                nameFilters: ["Minecraft Schematics (*.litematic *.schem *.nbt *.schematic)", "All Files (*)"]
                                onAccepted: {
                                    blaze.importSchematicFile(selectedFile.toString())
                                    importSchematicFileDlg.active = false
                                }
                                onRejected: importSchematicFileDlg.active = false
                            }
                            Component.onCompleted: sfd.open()
                        }
                    }
                }

                // -------------------------------------------------------------
                // MODE A: SCHEMATICS FILE LIST
                // -------------------------------------------------------------
                ColumnLayout {
                    visible: homeRoot.activeSchematicPath.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: schematicSearchInput
                            Layout.fillWidth: true
                            implicitHeight: 38
                            text: homeRoot.schematicSearchQuery
                            onTextChanged: homeRoot.schematicSearchQuery = text
                            placeholderText: "Search schematics by name or format (.litematic, .schem, .nbt)..."
                            placeholderTextColor: blaze.themeTextDim
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            leftPadding: 12
                            background: OreFieldBg { focused: schematicSearchInput.activeFocus }
                        }

                        TactileButton {
                            text: "Import"
                            iconKind: "plus"
                            variant: "primary"
                            fontSize: 10
                            implicitHeight: 38
                            onClicked: importSchematicFileDlg.open()
                        }

                        TactileButton {
                            text: "Refresh"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 38
                            onClicked: blaze.refreshInstanceSchematics()
                        }

                        TactileButton {
                            text: "Open Folder"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 38
                            onClicked: blaze.revealSchematicFile("")
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 240
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: schemDropArea.containsDrag ? blaze.accentTint : blaze.themeBgCard
                            border.color: schemDropArea.containsDrag ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }
                        }

                        DropArea {
                            id: schemDropArea
                            anchors.fill: parent
                            onDropped: function(drop) {
                                if (drop.hasUrls) {
                                    for (var i = 0; i < drop.urls.length; ++i) {
                                        blaze.importSchematicFile(drop.urls[i].toString())
                                    }
                                }
                            }
                        }

                        ListView {
                            id: schematicsListView
                            visible: homeRoot.filteredSchematics.length > 0
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 6
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: homeRoot.filteredSchematics
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            delegate: Rectangle {
                                id: sRow
                                width: schematicsListView.width - (schematicsListView.ScrollBar.vertical.visible ? 10 : 0)
                                height: 58
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                HoverHandler { id: sRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: sRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                    border.color: sRowHover.hovered ? blaze.accentBright : blaze.themeBorderSubtle
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 90 } }
                                    Behavior on border.color { ColorAnimation { duration: 90 } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.rightMargin: 48
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        homeRoot.activeSchematicTitle = modelData.displayName || modelData.fileName || "Schematic"
                                        homeRoot.showSchematicMaterials = false
                                        homeRoot.activeSchematicPath = modelData.fullPath || ""
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 10
                                    spacing: 12

                                    // Crisp 3D Cube Badge
                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 36
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: blaze.themeRadiusControl
                                        color: blaze.accentTint
                                        border.color: blaze.accentBorderMuted
                                        border.width: 1

                                        Canvas {
                                            anchors.centerIn: parent
                                            width: 18
                                            height: 18
                                            property color fg: blaze.accentSoft
                                            onFgChanged: requestPaint()
                                            onPaint: {
                                                var ctx = getContext("2d")
                                                ctx.clearRect(0, 0, width, height)
                                                ctx.strokeStyle = fg
                                                ctx.lineWidth = 1.5
                                                ctx.lineJoin = "round"
                                                ctx.beginPath()
                                                ctx.moveTo(9, 2); ctx.lineTo(15.5, 5.5); ctx.lineTo(9, 9); ctx.lineTo(2.5, 5.5); ctx.closePath()
                                                ctx.moveTo(2.5, 5.5); ctx.lineTo(2.5, 12.5); ctx.lineTo(9, 16); ctx.lineTo(15.5, 12.5); ctx.lineTo(15.5, 5.5)
                                                ctx.moveTo(9, 9); ctx.lineTo(9, 16)
                                                ctx.stroke()
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                text: modelData.displayName || modelData.fileName || ""
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: sRow.width * 0.55
                                            }
                                            Rectangle {
                                                implicitWidth: fmtTxt.implicitWidth + 10
                                                implicitHeight: 18
                                                radius: blaze.themeRadiusSmall
                                                color: blaze.themeBgInput
                                                border.color: blaze.themeBorderStrong
                                                border.width: 1
                                                Text {
                                                    id: fmtTxt
                                                    anchors.centerIn: parent
                                                    text: modelData.format || "SCHEM"
                                                    color: blaze.accentSoft
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                        }

                                        Text {
                                            text: (modelData.sourceLabel || "schematics") + "/" + (modelData.relPath || "") +
                                                  "   |   " + (modelData.sizeLabel || "") +
                                                  (modelData.dateLabel ? ("   |   " + modelData.dateLabel) : "")
                                            color: blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        id: sMoreBtn
                                        text: ""
                                        iconKind: "dots"
                                        variant: "ghost"
                                        implicitWidth: 32
                                        implicitHeight: 32
                                        onClicked: {
                                            homeRoot.schemMenuTargetPath = modelData.fullPath || ""
                                            homeRoot.schemMenuTargetName = modelData.fileName || ""
                                            var pt = sMoreBtn.mapToItem(homeRoot, sMoreBtn.width - schematicRowMenu.width, sMoreBtn.height + 4)
                                            schematicRowMenu.x = Math.max(8, Math.min(homeRoot.width - schematicRowMenu.width - 8, pt.x))
                                            schematicRowMenu.y = Math.max(8, Math.min(homeRoot.height - schematicRowMenu.implicitHeight - 8, pt.y))
                                            schematicRowMenu.open()
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: homeRoot.filteredSchematics.length === 0
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: blaze.instanceSchematics.length === 0
                                      ? "No schematics found in '" + blaze.selectedName + "'."
                                      : "No schematics match your filter."
                                color: blaze.themeTextSecondary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 12
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: blaze.instanceSchematics.length === 0
                                      ? "Drop .litematic, .schem, .nbt, or .schematic files here or click Import."
                                      : "Try clearing the search box."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                            }
                        }
                    }
                }

                // Schematic Row Three-Dot Menu
                Popup {
                    id: schematicRowMenu
                    parent: homeRoot
                    width: 176
                    padding: 6
                    modal: false
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusCard
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgPopup
                            border.color: blaze.themeBorderStrong
                            border.width: 1
                        }
                    }

                    contentItem: ColumnLayout {
                        spacing: 2
                        MenuRowItem {
                            label: "Reveal in Folder"
                            onTriggered: {
                                schematicRowMenu.close()
                                blaze.revealSchematicFile(homeRoot.schemMenuTargetPath)
                            }
                        }
                        MenuRowItem {
                            label: "Delete"
                            dangerItem: true
                            onTriggered: {
                                schematicRowMenu.close()
                                blaze.deleteSchematicFile(homeRoot.schemMenuTargetPath)
                            }
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 4: MODRINTH-STYLE INSTANCE FILE MANAGER (.minecraft)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "files"
                anchors.fill: parent
                spacing: 10

                // Row 1 (Browsing): [ Up Arrow ]  [ Search directory... ]  [ ... ]
                // Row 1 (Editing):  [ Back Arrow ] [ File path ] [ Save File ]
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length === 0
                        text: ""
                        iconKind: "arrow_up"
                        variant: "ghost"
                        enabledButton: blaze.currentFilesSubpath.length > 0
                        implicitWidth: 38
                        implicitHeight: 38
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "Up one folder"
                        onClicked: {
                            filesSearchInput.text = ""
                            blaze.navigateFilesUp()
                        }
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length > 0
                        text: ""
                        iconKind: "arrow_left"
                        variant: "ghost"
                        implicitWidth: 38
                        implicitHeight: 38
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "Back to files"
                        onClicked: homeRoot.editingFileRelPath = ""
                    }

                    // Search Bar for files & folders in current directory
                    TextField {
                        id: filesSearchInput
                        visible: homeRoot.editingFileRelPath.length === 0
                        Layout.fillWidth: true
                        implicitHeight: 38
                        placeholderText: "Search files and folders in this directory..."
                        placeholderTextColor: blaze.themeTextDim
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 14
                        rightPadding: 12
                        onTextChanged: homeRoot.filesSearchQuery = text
                        background: OreFieldBg { focused: filesSearchInput.activeFocus }
                    }

                    // Editing File Header Path Box
                    Rectangle {
                        visible: homeRoot.editingFileRelPath.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 38
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            text: ".minecraft / " + homeRoot.editingFileRelPath
                            color: blaze.themeTextSecondary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            elide: Text.ElideMiddle
                        }
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length > 0
                        text: "Save File"
                        variant: "primary"
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: blaze.saveInstanceTextFile(homeRoot.editingFileRelPath, inlineFileEditor.text)
                    }

                    // Collapsed Toolbar Three-Dot Button (New Folder / Import File / Open in Explorer / Refresh)
                    Item {
                        visible: homeRoot.editingFileRelPath.length === 0
                        implicitWidth: 38
                        implicitHeight: 38

                        TactileButton {
                            id: filesToolbarDotsBtn
                            anchors.fill: parent
                            text: ""
                            iconKind: "dots"
                            variant: "ghost"
                            implicitHeight: 38
                            ToolTip.visible: isHovered
                            ToolTip.delay: 250
                            ToolTip.text: "Folder actions"
                            onClicked: filesToolbarMenu.open()
                        }

                        Popup {
                            id: filesToolbarMenu
                            x: filesToolbarDotsBtn.width - width
                            y: filesToolbarDotsBtn.height + 4
                            width: 226
                            padding: 6
                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                            background: Rectangle {
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgPopup
                                    border.color: blaze.themeBorderStrong
                                    border.width: 1
                                }
                            }

                            contentItem: ColumnLayout {
                                spacing: 2

                                MenuRowItem {
                                    label: "+ New Folder"
                                    onTriggered: {
                                        filesToolbarMenu.close()
                                        newFolderNameEdit.text = ""
                                        homeRoot.creatingFolderInline = true
                                        newFolderNameEdit.forceActiveFocus()
                                    }
                                }
                                MenuRowItem {
                                    label: "Import File..."
                                    onTriggered: {
                                        filesToolbarMenu.close()
                                        fileManagerImportDlg.open()
                                    }
                                }
                                MenuRowItem {
                                    label: "Open in File Explorer"
                                    onTriggered: {
                                        filesToolbarMenu.close()
                                        blaze.revealInstancePath("")
                                    }
                                }
                                MenuRowItem {
                                    label: "Refresh Directory"
                                    onTriggered: {
                                        filesToolbarMenu.close()
                                        blaze.refreshInstanceFiles()
                                    }
                                }
                                Rectangle {
                                    visible: homeRoot.fileClipMode.length > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: blaze.themeBorder
                                    Layout.topMargin: 2
                                    Layout.bottomMargin: 2
                                }
                                MenuRowItem {
                                    visible: homeRoot.fileClipMode.length > 0
                                    label: (homeRoot.fileClipMode === "move" ? "Move Here: " : "Paste Here: ") + homeRoot.fileClipName
                                    onTriggered: {
                                        filesToolbarMenu.close()
                                        var ok = (homeRoot.fileClipMode === "move")
                                            ? blaze.moveInstancePath(homeRoot.fileClipRelPath, blaze.currentFilesSubpath)
                                            : blaze.copyInstancePath(homeRoot.fileClipRelPath, blaze.currentFilesSubpath)
                                        if (ok) {
                                            homeRoot.fileClipMode = ""
                                            homeRoot.fileClipRelPath = ""
                                            homeRoot.fileClipName = ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Row 2: Clickable Breadcrumb Path Bar BELOW Search Bar + Active Move/Copy Paste Controls
                Rectangle {
                    visible: homeRoot.editingFileRelPath.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 36
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgCardAlt
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 6

                        // Clickable ".minecraft" Root Segment
                        Text {
                            text: ".minecraft"
                            color: blaze.currentFilesSubpath.length === 0 ? "#F0F2F7" : (rootSegHover.containsMouse ? blaze.accentSoft : blaze.themeTextMuted)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            font.weight: blaze.currentFilesSubpath.length === 0 ? Font.Bold : Font.Medium
                            MouseArea {
                                id: rootSegHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: blaze.currentFilesSubpath.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (blaze.currentFilesSubpath.length > 0) {
                                        filesSearchInput.text = ""
                                        blaze.navigateFiles("")
                                    }
                                }
                            }
                        }

                        // Clickable Subpath Segments
                        Repeater {
                            model: blaze.currentFilesSubpath.length > 0 ? blaze.currentFilesSubpath.split("/") : []
                            delegate: RowLayout {
                                spacing: 6
                                readonly property int segIdx: index
                                readonly property var segParts: blaze.currentFilesSubpath.split("/")
                                readonly property bool isLastSeg: segIdx === (segParts.length - 1)

                                Text {
                                    text: "/"
                                    color: "#525A70"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    text: modelData
                                    color: isLastSeg ? blaze.accentSoft : (segHover.containsMouse ? blaze.accentSoft : blaze.themeTextMuted)
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: isLastSeg ? Font.Bold : Font.Medium
                                    MouseArea {
                                        id: segHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: !isLastSeg ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: {
                                            if (!isLastSeg) {
                                                filesSearchInput.text = ""
                                                blaze.navigateFiles(segParts.slice(0, segIdx + 1).join("/"))
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Active Move / Copy Action Bar
                        RowLayout {
                            visible: homeRoot.fileClipMode.length > 0
                            spacing: 6

                            Text {
                                text: (homeRoot.fileClipMode === "move" ? "Moving: " : "Copying: ") + homeRoot.fileClipName
                                color: blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                                Layout.maximumWidth: 220
                            }

                            TactileButton {
                                text: homeRoot.fileClipMode === "move" ? "Move Here" : "Paste Here"
                                variant: "primary"
                                fontSize: 10
                                implicitHeight: 26
                                onClicked: {
                                    var ok = (homeRoot.fileClipMode === "move")
                                        ? blaze.moveInstancePath(homeRoot.fileClipRelPath, blaze.currentFilesSubpath)
                                        : blaze.copyInstancePath(homeRoot.fileClipRelPath, blaze.currentFilesSubpath)
                                    if (ok) {
                                        homeRoot.fileClipMode = ""
                                        homeRoot.fileClipRelPath = ""
                                        homeRoot.fileClipName = ""
                                    }
                                }
                            }

                            TactileButton {
                                text: ""
                                iconKind: "close"
                                variant: "ghost"
                                implicitWidth: 26
                                implicitHeight: 26
                                ToolTip.visible: isHovered
                                ToolTip.delay: 250
                                ToolTip.text: "Cancel"
                                onClicked: {
                                    homeRoot.fileClipMode = ""
                                    homeRoot.fileClipRelPath = ""
                                    homeRoot.fileClipName = ""
                                }
                            }
                        }

                        // Subtle item count when idle
                        Text {
                            visible: homeRoot.fileClipMode.length === 0
                            text: blaze.instanceFiles.length + (blaze.instanceFiles.length === 1 ? " item" : " items")
                            color: "#6B7388"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            rightPadding: 4
                        }
                    }
                }

                // Optional Inline New Folder Input Bar
                RowLayout {
                    visible: homeRoot.creatingFolderInline && homeRoot.editingFileRelPath.length === 0
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: newFolderNameEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        placeholderText: "Enter new folder name..."
                        placeholderTextColor: blaze.themeTextDim
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        onAccepted: {
                            if (text.trim().length > 0) {
                                blaze.createInstanceFolder(text)
                                homeRoot.creatingFolderInline = false
                            }
                        }
                        background: OreFieldBg { focused: newFolderNameEdit.activeFocus }
                    }

                    TactileButton {
                        text: "Create"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: {
                            if (newFolderNameEdit.text.trim().length > 0) {
                                blaze.createInstanceFolder(newFolderNameEdit.text)
                                homeRoot.creatingFolderInline = false
                            }
                        }
                    }

                    TactileButton {
                        text: ""
                        iconKind: "close"
                        variant: "ghost"
                        implicitWidth: 36
                        implicitHeight: 36
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "Cancel"
                        onClicked: homeRoot.creatingFolderInline = false
                    }
                }

                // Inline Text/Config File Editor View
                Rectangle {
                    visible: homeRoot.editingFileRelPath.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#090B0F"
                        border.color: blaze.themeBorder
                        border.width: 1
                    }

                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true

                        TextArea {
                            id: inlineFileEditor
                            color: "#E4E8F2"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            selectByMouse: true
                            wrapMode: TextEdit.NoWrap
                            background: null
                        }
                    }
                }

                // Directory & File Listing Table (Virtualized ListView, Modrinth-Style Icons & Action Menu)
                Rectangle {
                    id: filesListCard
                    visible: homeRoot.editingFileRelPath.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    color: blaze.themeBgFrame

                    readonly property var filteredFiles: {
                        var q = homeRoot.filesSearchQuery.trim().toLowerCase()
                        var list = blaze.instanceFiles || []
                        if (q.length === 0) return list
                        var out = []
                        for (var i = 0; i < list.length; ++i) {
                            if ((list[i].name || "").toLowerCase().indexOf(q) >= 0) out.push(list[i])
                        }
                        return out
                    }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard
                        border.color: blaze.themeBorder
                        border.width: 1
                    }

                    ListView {
                        id: filesListView
                        visible: filesListCard.filteredFiles.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 6
                        clip: true
                        cacheBuffer: 240
                        boundsBehavior: Flickable.StopAtBounds
                        model: filesListCard.filteredFiles

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            id: fRow
                            width: filesListView.width - (filesListView.ScrollBar.vertical.visible ? 10 : 0)
                            height: 54
                            color: blaze.themeBgFrame

                            HoverHandler { id: fRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: fRowHover.hovered ? blaze.themeBgCardHover : "#181C26"
                                    border.color: fRowHover.hovered ? "#3C455E" : blaze.themeBorderSubtle
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 80 } }
                                }

                                // Row click opens folders or inline-edits text files
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.rightMargin: 52
                                    cursorShape: (modelData.isDir || modelData.isEditable) ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: {
                                        if (modelData.isDir) {
                                            filesSearchInput.text = ""
                                            blaze.navigateFiles(modelData.relPath)
                                        } else if (modelData.isEditable) {
                                            var r = blaze.readInstanceTextFile(modelData.relPath)
                                            if (r.ok) {
                                                inlineFileEditor.text = r.content
                                                homeRoot.editingFileRelPath = modelData.relPath
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 14

                                    // Modrinth-Style Crisp Vector/Pixel File & Folder Icon
                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        Layout.alignment: Qt.AlignVCenter
                                        color: modelData.fileKind === "dir"
                                               ? "#261A10"
                                               : (modelData.fileKind === "archive"
                                                  ? "#1E192E"
                                                  : (modelData.fileKind === "image" ? "#11261C" : "#121620"))
                                        border.color: modelData.fileKind === "dir"
                                                      ? "#66FF9838"
                                                      : (modelData.fileKind === "archive"
                                                         ? "#558C75FF"
                                                         : (modelData.fileKind === "image" ? "#5532D67A" : blaze.themeBorder))
                                        border.width: 1

                                        Canvas {
                                            anchors.centerIn: parent
                                            width: 20
                                            height: 20
                                            property string kind: modelData.fileKind || (modelData.isDir ? "dir" : "file")
                                            onKindChanged: requestPaint()
                                            onPaint: {
                                                var ctx = getContext("2d")
                                                ctx.clearRect(0, 0, width, height)
                                                if (kind === "dir") {
                                                    // Modrinth-style warm folder silhouette
                                                    ctx.fillStyle = "#E07D20"
                                                    ctx.fillRect(2, 3, 7, 3)
                                                    ctx.fillStyle = "#FFAC4B"
                                                    ctx.fillRect(2, 6, 16, 11)
                                                    ctx.fillStyle = "#FFD08A"
                                                    ctx.fillRect(2, 6, 16, 2)
                                                } else if (kind === "archive") {
                                                    // Mod / Archive box icon (.jar / .zip)
                                                    ctx.fillStyle = "#9D88FF"
                                                    ctx.fillRect(3, 3, 14, 14)
                                                    ctx.fillStyle = "#1E192E"
                                                    ctx.fillRect(5, 5, 10, 10)
                                                    ctx.fillStyle = "#C4B5FF"
                                                    ctx.fillRect(9, 5, 2, 2)
                                                    ctx.fillRect(9, 8, 2, 2)
                                                    ctx.fillRect(8, 11, 4, 3)
                                                } else if (kind === "image") {
                                                    // Image frame with hills & sun
                                                    ctx.strokeStyle = "#4EE88E"
                                                    ctx.lineWidth = 1.6
                                                    ctx.strokeRect(2.5, 3.5, 15, 13)
                                                    ctx.fillStyle = "#4EE88E"
                                                    ctx.fillRect(5, 6, 2.5, 2.5)
                                                    ctx.beginPath()
                                                    ctx.moveTo(4, 15)
                                                    ctx.lineTo(8.5, 10)
                                                    ctx.lineTo(11.5, 13)
                                                    ctx.lineTo(14, 10.5)
                                                    ctx.lineTo(16.5, 15)
                                                    ctx.closePath()
                                                    ctx.fill()
                                                } else if (kind === "text") {
                                                    // Editable text / config document with lines
                                                    ctx.strokeStyle = "#90B4F8"
                                                    ctx.lineWidth = 1.5
                                                    ctx.beginPath()
                                                    ctx.moveTo(4, 2.5); ctx.lineTo(12, 2.5); ctx.lineTo(16, 6.5)
                                                    ctx.lineTo(16, 17.5); ctx.lineTo(4, 17.5); ctx.closePath()
                                                    ctx.stroke()
                                                    ctx.fillStyle = "#90B4F8"
                                                    ctx.fillRect(6.5, 9, 7, 1.5)
                                                    ctx.fillRect(6.5, 12, 7, 1.5)
                                                    ctx.fillRect(6.5, 14.5, 4.5, 1.5)
                                                } else {
                                                    // Generic binary/file document
                                                    ctx.strokeStyle = "#9AA2B5"
                                                    ctx.lineWidth = 1.5
                                                    ctx.beginPath()
                                                    ctx.moveTo(4, 2.5); ctx.lineTo(12, 2.5); ctx.lineTo(16, 6.5)
                                                    ctx.lineTo(16, 17.5); ctx.lineTo(4, 17.5); ctx.closePath()
                                                    ctx.stroke()
                                                    ctx.fillStyle = "#9AA2B5"
                                                    ctx.fillRect(11.5, 3, 1.5, 4)
                                                    ctx.fillRect(11.5, 5.5, 4, 1.5)
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        text: modelData.name
                                        color: Boolean(modelData.snapshotIgnored)
                                               ? blaze.themeTextMuted
                                               : (modelData.isDir ? "#FFD4A3" : blaze.themeTextPrimary)
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 13
                                        font.weight: modelData.isDir ? Font.Bold : Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Rectangle {
                                        visible: Boolean(modelData.snapshotIgnored)
                                        radius: blaze.themeRadiusSmall
                                        color: "#232836"
                                        border.color: "#434C63"
                                        border.width: 1
                                        implicitWidth: ignBadgeLbl.implicitWidth + 10
                                        implicitHeight: 18
                                        Text {
                                            id: ignBadgeLbl
                                            anchors.centerIn: parent
                                            text: "IGNORED"
                                            color: "#99A4BD"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        visible: (modelData.modifiedLabel || "").length > 0
                                        text: modelData.modifiedLabel || ""
                                        color: "#727A8E"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                    }

                                    Text {
                                        text: modelData.isDir ? "Folder" : modelData.sizeLabel
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        Layout.preferredWidth: 74
                                        horizontalAlignment: Text.AlignRight
                                    }

                                    // Collapsed Row Three-Dot Action Menu (Rename, Open in Explorer, Move, Copy, Delete)
                                    TactileButton {
                                        id: rowDotsBtn
                                        text: ""
                                        iconKind: "dots"
                                        variant: "ghost"
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        ToolTip.visible: isHovered
                                        ToolTip.delay: 250
                                        ToolTip.text: "File actions"
                                        onClicked: homeRoot.openFileItemMenu(rowDotsBtn, modelData)
                                    }
                                }
                            }
                    }

                    Text {
                        visible: filesListCard.filteredFiles.length === 0
                        anchors.centerIn: parent
                        text: homeRoot.filesSearchQuery.trim().length > 0
                              ? ("No files or folders match '" + homeRoot.filesSearchQuery.trim() + "'.")
                              : "This folder is currently empty."
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            // =================================================================
            // SUB-TAB 5: PER-INSTANCE LOGS VIEWER (Pulls logs/ & crash-reports/ of this instance!)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "logs"
                anchors.fill: parent
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    OreComboBox {
                        id: instLogCombo
                        visible: blaze.instanceLogFiles.length > 0
                        Layout.preferredWidth: 260
                        implicitHeight: 42
                        label: ""
                        displayValue: blaze.selectedInstanceLogFile
                        model: blaze.instanceLogFiles
                        currentIndex: Math.max(0, blaze.instanceLogFiles.indexOf(blaze.selectedInstanceLogFile))
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < blaze.instanceLogFiles.length)
                                blaze.selectInstanceLogFile(blaze.instanceLogFiles[idx])
                        }
                    }

                    TextField {
                        id: instLogSearch
                        visible: blaze.instanceLogLines.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 42
                        placeholderText: "Search lines in " + blaze.selectedInstanceLogFile + "..."
                        placeholderTextColor: blaze.themeTextDim
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        onTextChanged: homeRoot.logSearchQuery = text
                        background: OreFieldBg { focused: instLogSearch.activeFocus }
                    }

                    Item {
                        visible: blaze.instanceLogLines.length === 0
                        Layout.fillWidth: true
                    }

                    TactileButton {
                        visible: blaze.instanceLogLines.length > 0 || blaze.instanceLogFiles.length > 0
                        text: blaze.crashAnalysisBusy ? "Analyzing..." : "Analyze Crash"
                        variant: "primary"
                        fontSize: 11
                        enabledButton: !blaze.crashAnalysisBusy
                        implicitHeight: 42
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "Analyze this log and open the Crash Diagnosis popup with reasons and one-click fixes"
                        onClicked: {
                            blaze.analyzeSelectedInstanceLog()
                            homeRoot.requestOpenCrashDiagnosis()
                        }
                    }

                    TactileButton {
                        text: "Refresh"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.refreshInstanceLogs()
                    }

                    TactileButton {
                        visible: blaze.instanceLogLines.length > 0
                        text: "Copy"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.copyToClipboard(blaze.instanceLogLines.join("\n"))
                    }

                    TactileButton {
                        text: "logs Folder"
                        iconKind: "folder"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.openInstanceSubfolder("logs")
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 220
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#090B0F"
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                    }

                    ListView {
                        id: instLogListView
                        visible: blaze.instanceLogLines.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        spacing: 2
                        model: {
                            if (homeRoot.activeSubTab !== "logs") return []
                            var q = homeRoot.logSearchQuery.trim().toLowerCase()
                            if (q.length === 0) return blaze.instanceLogLines
                            var out = []
                            for (var i = 0; i < blaze.instanceLogLines.length; ++i) {
                                if (blaze.instanceLogLines[i].toLowerCase().indexOf(q) >= 0)
                                    out.push(blaze.instanceLogLines[i])
                            }
                            return out
                        }
                        onCountChanged: if (count > 0) positionViewAtEnd()

                        delegate: Text {
                            width: instLogListView.width
                            text: modelData
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
                            color: {
                                if (modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0 || modelData.indexOf("FATAL") >= 0)
                                    return "#FF6E7A"
                                if (modelData.indexOf("WARN") >= 0)
                                    return "#FFCA63"
                                return "#C8CEDE"
                            }
                        }

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    }

                    ColumnLayout {
                        visible: blaze.instanceLogLines.length === 0
                        anchors.centerIn: parent
                        spacing: 8

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "No logs recorded for '" + blaze.selectedName + "' yet."
                            color: blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Launch this instance once to generate logs/latest.log."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }
                    }
                }
            }

            // SUB-TAB: GIT-STYLE INSTANCE SNAPSHOTS & CONFIG DIFFING
            InstanceSnapshotsTab {
                visible: homeRoot.activeSubTab === "snapshots"
                serverMode: false
                anchors.fill: parent
                onRequestOpenSnapshotSettings: homeRoot.requestInstanceSettings("snapshots")
            }
            } // end subTabStage
    }

    // =========================================================================
    // FULL-HOMEVIEW 3D SCHEMATIC STUDIO (NOT A POPUP — FILLS ENTIRE HOMEVIEW)
    // =========================================================================
    ColumnLayout {
        id: schematicStudioView
        visible: homeRoot.activeSchematicPath.length > 0
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 16
        anchors.bottomMargin: 16
        spacing: 10

        // Minimal Top Studio Toolbar: [ <- ]  Title  [W x H x L]  [Blocks]   ...   [ Reset Icon ]
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TactileButton {
                text: ""
                iconKind: "arrow_left"
                variant: "ghost"
                implicitWidth: 36
                implicitHeight: 36
                ToolTip.visible: isHovered
                ToolTip.delay: 250
                ToolTip.text: "Back to Schematics"
                onClicked: {
                    homeRoot.activeSchematicPath = ""
                    homeRoot.showSchematicMaterials = false
                    homeRoot.schematicMaterialsSearch = ""
                    padExport.visible = false
                    exportMessage.text = ""
                }
            }

            Text {
                text: (schematicViewer3d.schematicMeta && schematicViewer3d.schematicMeta.name)
                      ? schematicViewer3d.schematicMeta.name
                      : homeRoot.activeSchematicTitle
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 14
                elide: Text.ElideRight
                Layout.maximumWidth: 380
                Layout.minimumWidth: 0
                Layout.fillWidth: true
            }

            Rectangle {
                visible: Boolean(schematicViewer3d.schematicMeta && schematicViewer3d.schematicMeta.width > 0)
                implicitWidth: dimBadgeTxt.implicitWidth + 14
                implicitHeight: 22
                radius: blaze.themeRadiusSmall
                color: blaze.accentTint
                border.color: blaze.accentBorderMuted
                border.width: 1
                Text {
                    id: dimBadgeTxt
                    anchors.centerIn: parent
                    text: schematicViewer3d.schematicMeta
                          ? (schematicViewer3d.schematicMeta.width + " x " +
                             schematicViewer3d.schematicMeta.height + " x " +
                             schematicViewer3d.schematicMeta.length)
                          : ""
                    color: blaze.accentSoft
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }
            }

            Rectangle {
                visible: Boolean(schematicViewer3d.schematicMeta && schematicViewer3d.schematicMeta.totalBlocks > 0)
                implicitWidth: blkBadgeTxt.implicitWidth + 14
                implicitHeight: 22
                radius: blaze.themeRadiusSmall
                color: blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
                Text {
                    id: blkBadgeTxt
                    anchors.centerIn: parent
                    text: schematicViewer3d.schematicMeta
                          ? (schematicViewer3d.schematicMeta.totalBlocks + " blocks")
                          : ""
                    color: blaze.themeTextSecondary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                }
            }

            Item { Layout.fillWidth: true }

            TactileButton {
                text: schematicViewer3d.packMode === "vanilla" ? "Packs: Vanilla" :
                      (schematicViewer3d.packMode === "custom" ? "Custom" : "Packs") + " (" + schematicViewer3d.selectedPacks.length + ")"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 36
                enabledButton: !schematicViewer3d.loading
                objectName: "showPacks"
                onClicked: packPicker.open()
            }
            SchematicPacks { id: packPicker; objectName: "packPicker"; viewer: schematicViewer3d }

            // Icon-Only Reset View Button
            TactileButton {
                text: ""
                iconKind: "reset"
                variant: "ghost"
                implicitWidth: 36
                implicitHeight: 36
                ToolTip.visible: isHovered
                ToolTip.delay: 250
                ToolTip.text: "Reset View"
                onClicked: schematicViewer3d.resetCamera()
            }
        }

        // Full-Height 3D Viewport + Floating Vertical Y-Slider + Collapsible Right Materials Sidebar
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                id: viewportInnerFrame
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: "#0A0E16"
                border.color: blaze.themeBorderStrong
                border.width: 1
                clip: true

                SchematicViewport {
                    id: schematicViewer3d
                    anchors.fill: parent
                    schematicPath: homeRoot.activeSchematicPath
                    instanceGameDir: blaze.selectedGameDir
                    mcVersion: blaze.selectedVersion
                }

                // Interactive Mouse Controls: Left-Drag Orbit, Right-Drag Move/Pan, Scroll Zoom
                MouseArea {
                    id: schemMouse
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    property real lastX: 0
                    property real lastY: 0
                    property int dragBtn: Qt.NoButton

                    cursorShape: dragBtn === Qt.LeftButton
                                 ? Qt.ClosedHandCursor
                                 : (dragBtn === Qt.RightButton ? Qt.SizeAllCursor : Qt.OpenHandCursor)

                    onPressed: function(mouse) {
                        lastX = mouse.x
                        lastY = mouse.y
                        dragBtn = mouse.button
                    }
                    onPositionChanged: function(mouse) {
                        if (dragBtn === Qt.NoButton) return
                        var dx = mouse.x - lastX
                        var dy = mouse.y - lastY
                        lastX = mouse.x
                        lastY = mouse.y
                        if (dragBtn === Qt.LeftButton) {
                            schematicViewer3d.orbitBy(dx, dy)
                        } else if (dragBtn === Qt.RightButton) {
                            schematicViewer3d.panBy(dx, dy)
                        }
                    }
                    onReleased: dragBtn = Qt.NoButton
                    onCanceled: dragBtn = Qt.NoButton
                    onWheel: function(wheel) {
                        schematicViewer3d.zoomBy(wheel.angleDelta.y / 120.0)
                        wheel.accepted = true
                    }
                }

                // Bottom-left Mouse Control Legend
                Rectangle {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: 12
                    implicitWidth: ctrlHintTxt.implicitWidth + 20
                    implicitHeight: 26
                    radius: blaze.themeRadiusControl
                    color: "#CC0B0F18"
                    border.color: blaze.themeBorder
                    border.width: 1
                    Text {
                        id: ctrlHintTxt
                        anchors.centerIn: parent
                        text: "Left Drag: Orbit   |   Right Drag: Move   |   Scroll: Zoom"
                        color: blaze.themeTextSecondary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                    }
                }

                // Floating Vertical Y-Layer Slider (sits cleanly to the left of the collapsible Materials sidebar)
                Rectangle {
                    id: verticalLayerControl
                    visible: !schematicViewer3d.loading && Boolean(schematicViewer3d.schematicMeta && schematicViewer3d.schematicMeta.height > 1)
                    anchors.right: materialsDrawerWrap.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    height: Math.min(310, Math.max(170, parent.height - 90))
                    radius: blaze.themeRadiusCard
                    color: "#D90D121C"
                    border.color: blaze.themeBorderStrong
                    border.width: 1

                    MouseArea { anchors.fill: parent } // prevent drag through slider container

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Y"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: String(schematicViewer3d.maxSliceY > 0 ? schematicViewer3d.maxSliceY : (schematicViewer3d.schematicMeta ? schematicViewer3d.schematicMeta.height : 1))
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }

                        Slider {
                            id: schemLayerSlider
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillHeight: true
                            orientation: Qt.Vertical
                            from: 1
                            to: Math.max(1, (schematicViewer3d.schematicMeta && schematicViewer3d.schematicMeta.height) ? schematicViewer3d.schematicMeta.height : 1)
                            stepSize: 1
                            value: schematicViewer3d.maxSliceY > 0 ? schematicViewer3d.maxSliceY : to
                            onMoved: schematicViewer3d.maxSliceY = Math.round(value)

                            background: Rectangle {
                                x: schemLayerSlider.leftPadding + schemLayerSlider.availableWidth / 2 - 3
                                y: schemLayerSlider.topPadding
                                width: 6
                                height: schemLayerSlider.availableHeight
                                radius: 3
                                color: blaze.themeBgInput
                                border.color: blaze.themeBorder
                                border.width: 1
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: (1.0 - schemLayerSlider.visualPosition) * parent.height
                                    radius: 3
                                    color: blaze.accentColor
                                }
                            }
                            handle: Rectangle {
                                x: schemLayerSlider.leftPadding + schemLayerSlider.availableWidth / 2 - width / 2
                                y: schemLayerSlider.topPadding + schemLayerSlider.visualPosition * (schemLayerSlider.availableHeight - height)
                                implicitWidth: 18
                                implicitHeight: 14
                                radius: blaze.themeRadiusSmall
                                color: blaze.themeTextPrimary
                                border.color: blaze.accentColor
                                border.width: 1
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "/" + (schematicViewer3d.schematicMeta ? schematicViewer3d.schematicMeta.height : 1)
                            color: blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                        }
                    }
                }

                // Collapsible Right-Side Vertical Materials Sidebar + Search
                Item {
                    id: materialsDrawerWrap
                    visible: !schematicViewer3d.loading && schematicViewer3d.materialList.length > 0
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 32 + materialsBody.width

                    // Single Collapse / Expand Edge Handle Tab
                    Rectangle {
                        id: matCollapseTab
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 32
                        height: 118
                        color: matTabHover.hovered ? blaze.themeBgCardHover : Qt.alpha(blaze.themeBgCard, .96)
                        border.color: homeRoot.showSchematicMaterials ? blaze.accentBright : blaze.themeBorderStrong
                        border.width: 1
                        radius: blaze.themeRadiusControl

                        HoverHandler { id: matTabHover }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: homeRoot.showSchematicMaterials ? ">" : "<"
                                color: blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }

                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 68
                                Text {
                                    anchors.centerIn: parent
                                    rotation: -90
                                    text: "MATERIALS"
                                    color: matTabHover.hovered ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 9
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: homeRoot.showSchematicMaterials = !homeRoot.showSchematicMaterials
                        }
                    }

                    // Smoothly Collapsible Materials Panel Body
                    Rectangle {
                        id: materialsBody
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: homeRoot.showSchematicMaterials ? Math.min(348, Math.max(290, schematicViewer3d.width * 0.64), schematicViewer3d.width - 32) : 0
                        clip: true
                        color: Qt.alpha(blaze.themeBgWindow, .98)
                        border.color: blaze.themeBorderStrong
                        border.width: width > 0 ? 1 : 0

                        Behavior on width { NumberAnimation { duration: 185; easing.type: Easing.OutCubic } }

                        MouseArea { anchors.fill: parent; enabled: materialsBody.width > 0 }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            clip: true
                            spacing: 8
                            opacity: materialsBody.width > 80 ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 120 } }

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "MATERIALS (" + homeRoot.filteredSchematicMaterials.length + ")"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                TactileButton {
                                    objectName: "exportToggle"
                                    text: padExport.visible ? "Cancel" : "To Scratchpad"
                                    variant: "ghost"
                                    pixelFont: true
                                    fontSize: 10
                                    implicitHeight: 28
                                    onClicked: {
                                        exportMessage.text = ""
                                        sortChoices.visible = false
                                        if (!padExport.visible) padExport.targets = blaze.scratchpadTargets(false)
                                        padExport.visible = !padExport.visible
                                    }
                                }
                            }
                            ColumnLayout {
                                id: padExport
                                property var targets: []
                                visible: false
                                spacing: 6
                                Layout.fillWidth: true
                                Text {
                                    text: "Save all " + homeRoot.orderedMaterials.length + " items to"
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                    color: blaze.themeTextMuted
                                }
                                ListView {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.min(144, materialsBody.height * .3, contentHeight)
                                    clip: true
                                    spacing: 3
                                    model: padExport.targets
                                    ScrollBar.vertical: ScrollBar {}
                                    delegate: Button {
                                        id: exportButton
                                        required property var modelData
                                        width: ListView.view.width - 8
                                        height: 32
                                        text: modelData.label
                                        background: Rectangle {
                                            color: exportButton.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                        }
                                        contentItem: Text {
                                            text: exportButton.text
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            verticalAlignment: Text.AlignVCenter
                                            elide: Text.ElideRight
                                        }
                                        ToolTip.visible: hovered && contentItem.truncated
                                        ToolTip.text: text
                                        onClicked: {
                                            var title = homeRoot.activeSchematicTitle || schematicViewer3d.schematicMeta.name
                                            var ok = scratchpad.storeList(modelData.key, homeRoot.activeSchematicPath, title,
                                                    homeRoot.materialUnit, homeRoot.materialOrder,
                                                    Materials.exportRows(homeRoot.orderedMaterials, homeRoot.materialUnit))
                                            exportMessage.text = ok ? "Saved to " + modelData.label : "Could not save checklist. Try again."
                                            if (ok) padExport.visible = false
                                            exportTimeout.restart()
                                        }
                                    }
                                }
                            }
                            Text {
                                id: exportMessage
                                visible: text.length > 0
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                color: blaze.accentSoft
                                Timer { id: exportTimeout; interval: 4500; onTriggered: exportMessage.text = "" }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Repeater {
                                    model: Materials.units
                                    delegate: TactileButton {
                                        id: unitButton
                                        text: ""
                                        variant: "ghost"
                                        required property string modelData
                                        required property int index
                                        Layout.preferredHeight: 38
                                        Layout.preferredWidth: 40
                                        objectName: "unit" + modelData
                                        Accessible.name: modelData
                                        Accessible.checkable: true
                                        Accessible.checked: homeRoot.materialUnit === modelData
                                        ToolTip {
                                            id: unitTip
                                            visible: unitButton.isHovered
                                            delay: 450
                                            text: unitButton.modelData + "  -  " + Materials.unitHints[unitButton.index]
                                            background: Rectangle {
                                                color: blaze.themeBgPopup
                                                border.color: blaze.themeBorderStrong
                                                radius: blaze.themeRadiusSmall
                                            }
                                            contentItem: Text {
                                                text: unitTip.text
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 12
                                                color: blaze.themeTextPrimary
                                            }
                                        }
                                        onClicked: homeRoot.materialUnit = modelData
                                        Rectangle {
                                            anchors.fill: parent
                                            visible: homeRoot.materialUnit === unitButton.modelData
                                            color: blaze.accentTint
                                            border.color: blaze.accentBright
                                            radius: blaze.themeRadiusControl
                                        }
                                        MaterialIcon {
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: unitButton.activePressOffset
                                            kind: unitButton.modelData
                                            width: unitButton.modelData === "Exact" ? 20 : 27
                                            height: width
                                        }
                                    }
                                }
                                TactileButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    variant: "ghost"
                                    pixelFont: true
                                    fontSize: 10
                                    text: homeRoot.materialOrder
                                    onClicked: {
                                        padExport.visible = false
                                        sortChoices.visible = !sortChoices.visible
                                    }
                                }
                            }
                            GridLayout {
                                id: sortChoices
                                Layout.fillWidth: true
                                columns: 2
                                visible: false
                                Repeater {
                                    model: Materials.orders
                                    delegate: TactileButton {
                                        required property string modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        implicitHeight: 28
                                        variant: modelData === homeRoot.materialOrder ? "primary" : "ghost"
                                        pixelFont: true
                                        fontSize: 10
                                        text: modelData
                                        ToolTip.visible: isHovered
                                        ToolTip.text: Materials.orderHints[index]
                                        onClicked: {
                                            homeRoot.materialOrder = modelData
                                            sortChoices.visible = false
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: storageEstimate.text.length > 0
                                spacing: 6
                                MaterialIcon {
                                    kind: homeRoot.materialUnit
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                }
                                Text {
                                    id: storageEstimate
                                    Layout.fillWidth: true
                                    text: Materials.storage(homeRoot.filteredSchematicMaterials, homeRoot.materialUnit)
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    color: blaze.themeTextMuted
                                    wrapMode: Text.WordWrap
                                }
                            }
                            TextField {
                                id: schemMatSearchField
                                Layout.fillWidth: true
                                implicitHeight: 32
                                text: homeRoot.schematicMaterialsSearch
                                onTextChanged: homeRoot.schematicMaterialsSearch = text
                                placeholderText: "Search blocks..."
                                placeholderTextColor: blaze.themeTextDim
                                color: blaze.themeTextPrimary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                leftPadding: 10
                                background: OreFieldBg { focused: schemMatSearchField.activeFocus }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 4
                                model: homeRoot.filteredSchematicMaterials
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                delegate: Rectangle {
                                    width: ListView.view ? ListView.view.width - 8 : 244
                                    HoverHandler { id: materialHover }
                                    ToolTip.visible: materialHover.hovered
                                    ToolTip.delay: 350
                                    ToolTip.text: modelData.displayName + " × " + modelData.count + "  •  " + Materials.stackSize(modelData.blockId) + " per stack"
                                    height: 39
                                    clip: true
                                    radius: blaze.themeRadiusSmall
                                    color: materialHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                    border.color: blaze.themeBorderSubtle
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 6
                                        Image {
                                            Layout.preferredWidth: 23
                                            Layout.preferredHeight: 23
                                            source: modelData.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                            fillMode: Image.PreserveAspectFit
                                            smooth: false
                                        }
                                        Text {
                                            text: modelData.displayName || ""
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            Layout.preferredWidth: 1
                                            Layout.fillWidth: true
                                        }
                                        MaterialAmount {
                                            Layout.minimumWidth: implicitWidth
                                            entry: modelData
                                            unit: homeRoot.materialUnit
                                        }
                                        MaterialPin {
                                            entry: modelData
                                            origin: "schematic/" + homeRoot.activeSchematicPath
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Loading Spinner Overlay
                Rectangle {
                    visible: schematicViewer3d.loading
                    anchors.fill: parent
                    color: "#B8090D14"
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 10
                        BlazeSpinner { Layout.alignment: Qt.AlignHCenter; running: schematicViewer3d.loading }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Parsing schematic & building 3D mesh..."
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 11
                        }
                    }
                }

                // Parse Error Overlay
                Rectangle {
                    visible: !schematicViewer3d.loading && schematicViewer3d.errorText.length > 0
                    anchors.fill: parent
                    color: "#D90A0D14"
                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 48, 420)
                        spacing: 8
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Could Not Open Schematic"
                            color: blaze.themeDangerFg
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                        }
                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: schematicViewer3d.errorText
                            color: blaze.themeTextSecondary
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    // Shared Content Item Action Popup (Switch Version, Pin/Unpin, Move/Copy to Instance)
    Popup {
        id: contentItemMenu
        parent: Overlay.overlay
        width: 218
        padding: 6
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 105; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 80; easing.type: Easing.InQuad }
        }

        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgPopup
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 2

            MenuRowItem {
                visible: !homeRoot.cmLocked && homeRoot.cmProjectId.length > 0
                label: "Switch Version"
                onTriggered: {
                    contentItemMenu.close()
                    homeRoot.openVersionSwitcher(homeRoot.cmCategory, homeRoot.cmHubType, {
                        platform: homeRoot.cmPlatform,
                        projectId: homeRoot.cmProjectId,
                        projectTitle: homeRoot.cmTitle,
                        slug: homeRoot.cmSlug,
                        displayName: homeRoot.cmDisplayName,
                        fileName: homeRoot.cmFileName,
                        iconUrl: homeRoot.cmIconUrl,
                        versionId: homeRoot.cmVersionId,
                        installedVersion: homeRoot.cmInstalledVersion
                    })
                }
            }
            MenuRowItem {
                visible: !homeRoot.cmLocked
                label: homeRoot.cmPinned ? "Unpin from Top" : "Pin to Top"
                onTriggered: {
                    contentItemMenu.close()
                    blaze.togglePinContentItem(homeRoot.cmCategory, homeRoot.cmDisplayName)
                }
            }
            MenuRowItem {
                visible: homeRoot.cmCategory === "mods"
                label: "Move / Copy to Instance..."
                onTriggered: {
                    contentItemMenu.close()
                    var label = homeRoot.cmTitle.length > 0 ? homeRoot.cmTitle : homeRoot.cmDisplayName
                    if (homeRoot.cmInstalledVersion.length > 0) {
                        label += " (" + homeRoot.cmInstalledVersion + ")"
                    }
                    homeRoot.openTransferModsPopup([homeRoot.cmFileName], label, null)
                }
            }
        }
    }

    // =========================================================================
    // Transfer / Replace Mods to Another Instance (Exact Version + Configs)
    // =========================================================================
    Popup {
        id: transferModsPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(680, Math.max(520, Overlay.overlay ? Overlay.overlay.width - 64 : 680))
        height: Math.min(620, Math.max(400, Overlay.overlay ? Overlay.overlay.height - 64 : 600))
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text {
                            text: "Transfer Mods to Instance"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 15
                            font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.Bold
                        }
                        Text {
                            text: homeRoot.trTitleLabel + "  |  From: " + blaze.selectedName + " (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")"
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                    }
                    TactileButton {
                        text: ""
                        iconKind: "close"
                        variant: "ghost"
                        implicitWidth: 32
                        implicitHeight: 32
                        onClicked: transferModsPopup.close()
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                // Scrollable Body
                Flickable {
                    id: trScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: Math.max(100, width - 8)
                    contentHeight: trInner.implicitHeight + 8
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: trInner
                        width: trScroll.contentWidth
                        spacing: 12

                        // 1. Target Instance List
                        Text {
                            text: "SELECT TARGET INSTANCE"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 10
                        }

                        Rectangle {
                            visible: homeRoot.trTargetInstances.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "No other instances found. Create another instance first."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                            }
                        }

                        ColumnLayout {
                            visible: homeRoot.trTargetInstances.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: homeRoot.trTargetInstances
                                delegate: Rectangle {
                                    readonly property bool isChosen: homeRoot.trTargetId === modelData.id
                                    readonly property bool sameLoader: (modelData.loader || "").toLowerCase() === (blaze.selectedLoader || "").toLowerCase()
                                    readonly property bool sameMc: (modelData.mcVersion || "") === (blaze.selectedVersion || "")
                                    readonly property bool exactMatch: sameLoader && sameMc
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    radius: blaze.themeRadiusCard
                                    color: isChosen ? blaze.accentTint : (instRowMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                                    border.color: isChosen ? blaze.accentBright : blaze.themeBorder
                                    border.width: 1

                                    MouseArea {
                                        id: instRowMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            homeRoot.trTargetId = modelData.id
                                            homeRoot.refreshTransferPreview()
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Image {
                                            Layout.preferredWidth: 28
                                            Layout.preferredHeight: 28
                                            source: modelData.iconUrl || ""
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: false
                                            mipmap: true
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                text: modelData.name || ""
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: (modelData.loader || "vanilla").toUpperCase() + "  " + (modelData.mcVersion || "")
                                                color: blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                            }
                                        }

                                        Rectangle {
                                            radius: blaze.themeRadiusSmall
                                            color: exactMatch ? blaze.themeSuccessBg : "#2E2514"
                                            border.color: exactMatch ? blaze.themeSuccessBorder : "#9E6D24"
                                            border.width: 1
                                            implicitWidth: matchBadgeLbl.implicitWidth + 12
                                            implicitHeight: 20
                                            Text {
                                                id: matchBadgeLbl
                                                anchors.centerIn: parent
                                                text: exactMatch ? "MATCH" : (!sameLoader ? "DIFF LOADER" : "DIFF MC")
                                                color: exactMatch ? blaze.themeSuccessFg : "#FFD080"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 2. Transfer Mode & Options
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: trOptsCol.implicitHeight + 20
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorder
                            border.width: 1

                            ColumnLayout {
                                id: trOptsCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "ACTION"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }
                                    Item { Layout.fillWidth: true }
                                    TactileButton {
                                        text: "Move"
                                        variant: homeRoot.trMoveMode ? "primary" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 30
                                        implicitWidth: 82
                                        onClicked: homeRoot.trMoveMode = true
                                    }
                                    TactileButton {
                                        text: "Copy"
                                        variant: !homeRoot.trMoveMode ? "primary" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 30
                                        implicitWidth: 82
                                        onClicked: homeRoot.trMoveMode = false
                                    }
                                }

                                Text {
                                    text: homeRoot.trMoveMode
                                          ? "Moves exact JAR version(s) to target instance and removes them from " + blaze.selectedName + "."
                                          : "Copies exact JAR version(s) to target instance while keeping them in " + blaze.selectedName + "."
                                    color: blaze.themeTextDim
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    PackCheckBox {
                                        checked: homeRoot.trReplaceExisting
                                        onToggled: homeRoot.trReplaceExisting = !homeRoot.trReplaceExisting
                                    }
                                    Text {
                                        text: "Replace existing version of the same mod in target" +
                                              ((homeRoot.trPreview.replaceCount || 0) > 0
                                               ? (" (" + homeRoot.trPreview.replaceCount + " will be replaced)")
                                               : "")
                                        color: blaze.themeTextSecondary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: homeRoot.trReplaceExisting = !homeRoot.trReplaceExisting
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    PackCheckBox {
                                        checked: homeRoot.trIncludeConfigs
                                        onToggled: homeRoot.trIncludeConfigs = !homeRoot.trIncludeConfigs
                                    }
                                    Text {
                                        text: "Copy mod config files intact" +
                                              ((homeRoot.trPreview.configCount || 0) > 0
                                               ? (" (" + homeRoot.trPreview.configCount + " config item" + (homeRoot.trPreview.configCount === 1 ? "" : "s") + " matched)")
                                               : " (no matching config files found)")
                                        color: blaze.themeTextSecondary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: homeRoot.trIncludeConfigs = !homeRoot.trIncludeConfigs
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Compatibility Notice (when loader/MC version differs)
                        Rectangle {
                            visible: Boolean(homeRoot.trPreview.loaderMismatch || homeRoot.trPreview.mcMismatch)
                            Layout.fillWidth: true
                            implicitHeight: trWarnTxt.implicitHeight + 16
                            radius: blaze.themeRadiusControl
                            color: "#2E2514"
                            border.color: "#9E6D24"
                            border.width: 1
                            Text {
                                id: trWarnTxt
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: 8
                                text: "Target instance runs " + (homeRoot.trPreview.targetLoader || "") + " " +
                                      (homeRoot.trPreview.targetMcVersion || "") + " (current is " +
                                      blaze.selectedLoader + " " + blaze.selectedVersion + "). Transferring exact JARs anyway may require a version switch in the target."
                                color: "#FFD080"
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }

                        // 4. Live Impact Preview
                        ColumnLayout {
                            visible: Boolean(homeRoot.trPreview.valid) && (homeRoot.trPreview.items || []).length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "PREVIEW (" + (homeRoot.trPreview.totalMods || 0) + " MOD" + ((homeRoot.trPreview.totalMods || 0) === 1 ? "" : "S") + ")"
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }

                            Repeater {
                                model: homeRoot.trPreview.items || []
                                delegate: Rectangle {
                                    readonly property bool isReplace: modelData.action === "replace"
                                    readonly property bool willSkip: isReplace && !homeRoot.trReplaceExisting
                                    readonly property var cfgs: modelData.configFiles || []
                                    Layout.fillWidth: true
                                    implicitHeight: prevRowCol.implicitHeight + 16
                                    radius: blaze.themeRadiusControl
                                    color: blaze.themeBgCardAlt
                                    border.color: isReplace ? "#9E6D24" : blaze.themeBorderSubtle
                                    border.width: 1

                                    ColumnLayout {
                                        id: prevRowCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 8
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Rectangle {
                                                radius: blaze.themeRadiusSmall
                                                color: willSkip ? "#222634" : (isReplace ? "#2E2514" : blaze.themeSuccessBg)
                                                border.color: willSkip ? blaze.themeBorderStrong : (isReplace ? "#9E6D24" : blaze.themeSuccessBorder)
                                                border.width: 1
                                                implicitWidth: actTagLbl.implicitWidth + 10
                                                implicitHeight: 18
                                                Text {
                                                    id: actTagLbl
                                                    anchors.centerIn: parent
                                                    text: willSkip ? "SKIP" : (isReplace ? "REPLACE" : "ADD")
                                                    color: willSkip ? "#98A0B5" : (isReplace ? "#FFD080" : blaze.themeSuccessFg)
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            Text {
                                                text: modelData.displayName || modelData.fileName || ""
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                text: isReplace
                                                      ? ((modelData.existingVersion || modelData.existingFileName || "existing") + " -> " + (modelData.sourceVersion || modelData.fileName))
                                                      : (modelData.sourceVersion || modelData.fileName || "")
                                                color: isReplace ? "#FFD080" : blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideMiddle
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            visible: homeRoot.trIncludeConfigs && cfgs.length > 0
                                            text: "Configs: " + cfgs.join(", ")
                                            color: blaze.themeTextDim
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                // Footer
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 36
                        implicitWidth: 96
                        onClicked: transferModsPopup.close()
                    }
                    TactileButton {
                        readonly property int repCnt: homeRoot.trReplaceExisting ? (homeRoot.trPreview.replaceCount || 0) : 0
                        readonly property int totCnt: homeRoot.trFiles ? homeRoot.trFiles.length : 0
                        text: {
                            var verb = homeRoot.trMoveMode ? "Move" : "Copy"
                            if (repCnt > 0) verb += " & Replace"
                            return verb + " (" + totCnt + ")"
                        }
                        variant: "emerald"
                        fontSize: 11
                        enabledButton: homeRoot.trTargetId.length > 0 && totCnt > 0
                        implicitHeight: 36
                        onClicked: {
                            var ok = blaze.transferModsToInstance(
                                homeRoot.trTargetId,
                                homeRoot.trFiles,
                                homeRoot.trMoveMode,
                                homeRoot.trIncludeConfigs,
                                homeRoot.trReplaceExisting
                            )
                            transferModsPopup.close()
                            if (ok && homeRoot.trOnDone) {
                                homeRoot.trOnDone()
                            }
                        }
                    }
                }
            }
        }
    }

    // Shared File/Folder Row Action Popup (1. Rename, 2. Open in File Explorer, 3. Move, 4. Copy, 5. Snapshot Ignore, 6. Delete)
    Popup {
        id: fileItemMenu
        parent: Overlay.overlay
        width: 248
        padding: 6
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 125; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgPopup
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 2

            MenuRowItem {
                label: "Rename"
                onTriggered: {
                    fileItemMenu.close()
                    homeRoot.openRenamePopup(homeRoot.menuTargetName)
                }
            }
            MenuRowItem {
                label: "Open in File Explorer"
                onTriggered: {
                    fileItemMenu.close()
                    blaze.revealInstancePath(homeRoot.menuTargetName)
                }
            }
            MenuRowItem {
                label: "Move"
                onTriggered: {
                    fileItemMenu.close()
                    homeRoot.fileClipMode = "move"
                    homeRoot.fileClipRelPath = homeRoot.menuTargetRelPath
                    homeRoot.fileClipName = homeRoot.menuTargetName
                }
            }
            MenuRowItem {
                label: "Copy"
                onTriggered: {
                    fileItemMenu.close()
                    homeRoot.fileClipMode = "copy"
                    homeRoot.fileClipRelPath = homeRoot.menuTargetRelPath
                    homeRoot.fileClipName = homeRoot.menuTargetName
                }
            }
            MenuRowItem {
                label: homeRoot.menuTargetSnapshotIgnored ? "Remove from Snapshot Ignore" : "Add to Snapshot Ignore"
                onTriggered: {
                    fileItemMenu.close()
                    blaze.toggleSnapshotIgnorePath(homeRoot.menuTargetRelPath, homeRoot.menuTargetIsDir)
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: blaze.themeBorder
                Layout.topMargin: 2
                Layout.bottomMargin: 2
            }
            MenuRowItem {
                visible: !homeRoot.menuConfirmingDelete
                label: "Delete"
                dangerItem: true
                onTriggered: homeRoot.menuConfirmingDelete = true
            }
            MenuRowItem {
                visible: homeRoot.menuConfirmingDelete
                label: "Confirm Delete?"
                dangerItem: true
                onTriggered: {
                    homeRoot.menuConfirmingDelete = false
                    fileItemMenu.close()
                    blaze.deleteInstancePath(homeRoot.menuTargetName)
                }
            }
        }
    }

    // Rename File / Folder Popup Modal
    Popup {
        id: renameFilePopup
        anchors.centerIn: Overlay.overlay
        width: 440
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 135; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 90; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Rename Item"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    ToolTip.visible: isHovered
                    ToolTip.delay: 250
                    ToolTip.text: "Close"
                    onClicked: renameFilePopup.close()
                }
            }

            Text {
                text: "NEW NAME"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            TextField {
                id: renameInputField
                Layout.fillWidth: true
                implicitHeight: 40
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 12
                onAccepted: {
                    if (text.trim().length > 0 && text.trim() !== homeRoot.renamingOldName) {
                        if (homeRoot.renamingScreenshotMode) blaze.renameScreenshot(homeRoot.renamingOldName, text.trim())
                        else blaze.renameInstancePath(homeRoot.renamingOldName, text.trim())
                        renameFilePopup.close()
                    }
                }
                background: OreFieldBg { focused: renameInputField.activeFocus }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: renameFilePopup.close()
                }
                TactileButton {
                    text: "Rename"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 124
                    implicitHeight: 38
                    enabledButton: renameInputField.text.trim().length > 0 && renameInputField.text.trim() !== homeRoot.renamingOldName
                    onClicked: {
                        if (homeRoot.renamingScreenshotMode) blaze.renameScreenshot(homeRoot.renamingOldName, renameInputField.text.trim())
                        else blaze.renameInstancePath(homeRoot.renamingOldName, renameInputField.text.trim())
                        renameFilePopup.close()
                    }
                }
            }
        }
    }

    // =========================================================================
    // INLINE VERSION SWITCHER / MOD ROLLBACK POPUP
    // =========================================================================
    Popup {
        id: versionSwitcherPopup
        anchors.centerIn: Overlay.overlay
        width: 660
        height: 540
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: "#CC050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Switch Version â€” " + homeRoot.swTitle
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: "Installed: " + (homeRoot.swCurrentVersion.length > 0 ? homeRoot.swCurrentVersion : homeRoot.swOldFileName) +
                              "  |  Target: " + blaze.selectedLoader + " " + blaze.selectedVersion
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: versionSwitcherPopup.close()
                }
            }

            Rectangle {
                visible: homeRoot.swSolutionHint.length > 0
                Layout.fillWidth: true
                implicitHeight: swHintTxt.implicitHeight + 14
                radius: blaze.themeRadiusControl
                color: blaze.themeSuccessBg
                border.color: blaze.themeSuccessBorder
                border.width: 1
                Text {
                    id: swHintTxt
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 10
                    text: "Crash Fix: " + homeRoot.swSolutionHint
                    color: blaze.themeSuccessFg
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                TextField {
                    id: swFilterField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "Filter versions..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    text: homeRoot.swSearchQuery
                    onTextChanged: homeRoot.swSearchQuery = text
                    background: OreFieldBg { focused: swFilterField.activeFocus }
                }

                PackCheckBox {
                    checked: homeRoot.swCompatibleOnly
                    onToggled: homeRoot.swCompatibleOnly = !homeRoot.swCompatibleOnly
                }
                Text {
                    text: "Compatible only"
                    color: "#C8D0E2"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: homeRoot.swCompatibleOnly = !homeRoot.swCompatibleOnly
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgInput
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ListView {
                    id: swVerList
                    visible: !blaze.itemVersionsBusy && homeRoot.filteredSwitchVersions.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    clip: true
                    model: homeRoot.filteredSwitchVersions
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        width: swVerList.width - (swVerList.ScrollBar.vertical.visible ? 10 : 0)
                        height: 58
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: Boolean(modelData.isCurrent) ? "#13261B" : blaze.themeBgCard
                            border.color: Boolean(modelData.isCurrent) ? "#2CA358" : blaze.themeBorder
                            border.width: 1
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    spacing: 6
                                    Text {
                                        text: modelData.versionNumber || modelData.name || ""
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: 260
                                    }
                                    Rectangle {
                                        color: modelData.versionType === "alpha" ? "#2E161A" : (modelData.versionType === "beta" ? "#2C2111" : "#14271C")
                                        border.color: modelData.versionType === "alpha" ? "#B83B48" : (modelData.versionType === "beta" ? "#C28627" : "#2B8A4E")
                                        border.width: 1
                                        implicitWidth: vtLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: vtLbl
                                            anchors.centerIn: parent
                                            text: (modelData.versionType || "release").toUpperCase()
                                            color: modelData.versionType === "alpha" ? "#FF949E" : (modelData.versionType === "beta" ? "#FFD27D" : "#7AF0A4")
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }
                                    Rectangle {
                                        visible: Boolean(modelData.isCurrent)
                                        color: "#1B4229"
                                        border.color: "#3FE078"
                                        border.width: 1
                                        implicitWidth: curTagLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: curTagLbl
                                            anchors.centerIn: parent
                                            text: "CURRENT"
                                            color: "#8FF7B4"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }
                                }
                                Text {
                                    text: (modelData.gameVersionsLabel || "") +
                                          ((modelData.loadersLabel || "").length > 0 ? ("  |  " + modelData.loadersLabel) : "") +
                                          ((modelData.datePublished || "").length > 0 ? ("  |  " + modelData.datePublished) : "") +
                                          ((modelData.fileSizeLabel || "").length > 0 ? ("  |  " + modelData.fileSizeLabel) : "")
                                    color: "#8891A6"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            TactileButton {
                                text: Boolean(modelData.isCurrent) ? "Installed" : "Use Version"
                                variant: Boolean(modelData.isCurrent) ? "installed" : "primary"
                                fontSize: 10
                                enabledButton: !blaze.modsBusy && !Boolean(modelData.isCurrent)
                                implicitWidth: 112
                                implicitHeight: 32
                                onClicked: {
                                    blaze.switchContentItemVersion(
                                        homeRoot.swCategory,
                                        homeRoot.swPlatform,
                                        homeRoot.swProjectId,
                                        modelData.versionId,
                                        homeRoot.swTitle,
                                        homeRoot.swSlug,
                                        homeRoot.swOldFileName,
                                        homeRoot.swIconUrl,
                                        homeRoot.swPinAfter
                                    )
                                    versionSwitcherPopup.close()
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: blaze.itemVersionsBusy || homeRoot.filteredSwitchVersions.length === 0
                    anchors.centerIn: parent
                    spacing: 8
                    BlazeSpinner {
                        visible: blaze.itemVersionsBusy
                        Layout.alignment: Qt.AlignHCenter
                        size: 38
                        running: blaze.itemVersionsBusy
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: blaze.itemVersionsBusy
                              ? "Loading versions..."
                              : (blaze.itemVersionsError.length > 0 ? blaze.itemVersionsError : "No matching versions found. Try unchecking 'Compatible only'.")
                        color: "#B4BCD0"
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                PackCheckBox {
                    checked: homeRoot.swPinAfter
                    onToggled: homeRoot.swPinAfter = !homeRoot.swPinAfter
                }
                Text {
                    text: "Pin selected version after switching (skip during Update All)"
                    color: blaze.themeBadgeFg
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    Layout.fillWidth: true
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: homeRoot.swPinAfter = !homeRoot.swPinAfter
                    }
                }
            }
        }
    }

    // =========================================================================
    // FULL-RESOLUTION SCREENSHOTS LIGHTBOX POPUP
    // =========================================================================
    Popup {
        id: screenshotLightboxPopup
        anchors.centerIn: Overlay.overlay
        width: Math.min(1120, homeRoot.width - 48)
        height: Math.min(720, homeRoot.height - 48)
        padding: 16
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        readonly property var curShot: {
            var list = homeRoot.filteredScreenshots || []
            if (list.length === 0) return null
            var i = Math.max(0, Math.min(list.length - 1, homeRoot.lightboxIdx))
            return list[i]
        }

        Overlay.modal: Rectangle { color: "#E0040508" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCardAlt
                border.color: "#363F56"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12
            focus: true
            Keys.onLeftPressed: {
                if (homeRoot.lightboxIdx > 0) {
                    homeRoot.lightboxIdx -= 1
                    homeRoot.confirmingLightboxDelete = false
                }
            }
            Keys.onRightPressed: {
                if (homeRoot.lightboxIdx + 1 < homeRoot.filteredScreenshots.length) {
                    homeRoot.lightboxIdx += 1
                    homeRoot.confirmingLightboxDelete = false
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: screenshotLightboxPopup.curShot ? (screenshotLightboxPopup.curShot.fileName || "") : ""
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 13
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: screenshotLightboxPopup.curShot
                              ? ((homeRoot.lightboxIdx + 1) + " / " + homeRoot.filteredScreenshots.length +
                                 (screenshotLightboxPopup.curShot.resolutionLabel ? ("  |  " + screenshotLightboxPopup.curShot.resolutionLabel) : "") +
                                 "  |  " + (screenshotLightboxPopup.curShot.sizeLabel || "") +
                                 (screenshotLightboxPopup.curShot.dateLabel ? ("  |  " + screenshotLightboxPopup.curShot.dateLabel) : ""))
                              : ""
                        color: "#8F97AC"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }
                TactileButton {
                    text: "Copy Image"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 34
                    enabledButton: screenshotLightboxPopup.curShot !== null
                    onClicked: if (screenshotLightboxPopup.curShot) blaze.copyScreenshotToClipboard(screenshotLightboxPopup.curShot.fileName)
                }
                TactileButton {
                    text: "Rename"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    enabledButton: screenshotLightboxPopup.curShot !== null
                    onClicked: {
                        if (screenshotLightboxPopup.curShot) {
                            screenshotLightboxPopup.close()
                            homeRoot.openRenamePopup(screenshotLightboxPopup.curShot.fileName, true)
                        }
                    }
                }
                TactileButton {
                    text: "Reveal"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    enabledButton: screenshotLightboxPopup.curShot !== null
                    onClicked: if (screenshotLightboxPopup.curShot) blaze.revealScreenshot(screenshotLightboxPopup.curShot.fileName)
                }
                TactileButton {
                    visible: !homeRoot.confirmingLightboxDelete
                    text: "Delete"
                    variant: "danger"
                    fontSize: 10
                    implicitHeight: 34
                    enabledButton: screenshotLightboxPopup.curShot !== null
                    onClicked: homeRoot.confirmingLightboxDelete = true
                }
                TactileButton {
                    visible: homeRoot.confirmingLightboxDelete
                    text: "Confirm?"
                    variant: "danger"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        if (screenshotLightboxPopup.curShot) {
                            var fn = screenshotLightboxPopup.curShot.fileName
                            homeRoot.confirmingLightboxDelete = false
                            blaze.deleteScreenshot(fn)
                            if (homeRoot.filteredScreenshots.length <= 1) screenshotLightboxPopup.close()
                            else if (homeRoot.lightboxIdx >= homeRoot.filteredScreenshots.length - 1) homeRoot.lightboxIdx = Math.max(0, homeRoot.filteredScreenshots.length - 2)
                        }
                    }
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    onClicked: screenshotLightboxPopup.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "#080A0E"
                border.color: blaze.themeBorderSubtle
                border.width: 1
                clip: true

                Image {
                    anchors.fill: parent
                    anchors.margins: 8
                    source: screenshotLightboxPopup.curShot ? (screenshotLightboxPopup.curShot.fileUrl || "") : ""
                    sourceSize.width: 1920
                    cache: false
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                }

                TactileButton {
                    visible: homeRoot.lightboxIdx > 0
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    iconKind: "arrow_left"
                    variant: "ghost"
                    implicitWidth: 40
                    implicitHeight: 40
                    onClicked: {
                        homeRoot.lightboxIdx -= 1
                        homeRoot.confirmingLightboxDelete = false
                    }
                }

                TactileButton {
                    visible: homeRoot.lightboxIdx + 1 < homeRoot.filteredScreenshots.length
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: ">"
                    variant: "ghost"
                    fontSize: 14
                    implicitWidth: 40
                    implicitHeight: 40
                    onClicked: {
                        homeRoot.lightboxIdx += 1
                        homeRoot.confirmingLightboxDelete = false
                    }
                }
            }
        }
    }

    // Shared Screenshot Three-Dot Context Menu (Copy, Rename, Delete)
    Popup {
        id: screenshotActionMenu
        parent: Overlay.overlay
        width: 176
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string targetFileName: ""

        function openFor(anchorItem, fileName) {
            if (!anchorItem || !fileName) return
            targetFileName = fileName
            var pt = anchorItem.mapToItem(Overlay.overlay, anchorItem.width - width, anchorItem.height + 4)
            var maxX = Overlay.overlay ? Math.max(8, Overlay.overlay.width - width - 8) : pt.x
            var maxY = Overlay.overlay ? Math.max(8, Overlay.overlay.height - implicitHeight - 8) : pt.y
            x = Math.max(8, Math.min(pt.x, maxX))
            y = Math.max(8, Math.min(pt.y, maxY))
            open()
        }

        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgPopup
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 2

            MenuRowItem {
                label: "Copy Image"
                onTriggered: {
                    var fn = screenshotActionMenu.targetFileName
                    screenshotActionMenu.close()
                    if (fn.length > 0) blaze.copyScreenshotToClipboard(fn)
                }
            }
            MenuRowItem {
                label: "Rename"
                onTriggered: {
                    var fn = screenshotActionMenu.targetFileName
                    screenshotActionMenu.close()
                    if (fn.length > 0) homeRoot.openRenamePopup(fn, true)
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: blaze.themeDivider }
            MenuRowItem {
                label: "Delete"
                dangerItem: true
                onTriggered: {
                    var fn = screenshotActionMenu.targetFileName
                    screenshotActionMenu.close()
                    if (fn.length > 0) blaze.deleteScreenshot(fn)
                }
            }
        }
    }
}
