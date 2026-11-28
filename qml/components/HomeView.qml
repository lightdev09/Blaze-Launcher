import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: homeRoot
    color: "#111318"

    signal requestBackToHome()
    signal requestNewInstance()
    signal requestOpenTab(string tabId)
    signal requestBrowseHub(string projectType)
    signal requestInstanceSettings(string section)
    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)
    signal requestOpenVersionChangelog(string platform, string projectId, string versionId, string projectTitle, string versionNumber, string iconKey, string author, string projectType)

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
    property bool menuConfirmingDelete: false
    property string renamingOldName: ""
    property string logSearchQuery: ""
    property bool confirmingHeroDelete: false

    function openFileItemMenu(anchorBtn, itemData) {
        menuTargetName = itemData.name || ""
        menuTargetRelPath = itemData.relPath || ""
        menuTargetIsDir = Boolean(itemData.isDir)
        menuConfirmingDelete = false
        var ov = Overlay.overlay
        if (ov && anchorBtn) {
            var pt = anchorBtn.mapToItem(ov, anchorBtn.width - fileItemMenu.width, anchorBtn.height + 4)
            fileItemMenu.x = Math.max(8, Math.min(ov.width - fileItemMenu.width - 8, pt.x))
            var estH = 204
            fileItemMenu.y = (pt.y + estH > ov.height - 8)
                ? Math.max(8, pt.y - anchorBtn.height - estH - 8)
                : Math.max(8, pt.y)
        }
        fileItemMenu.open()
    }

    function openRenamePopup(oldName) {
        renamingOldName = oldName
        renameInputField.text = oldName
        renameFilePopup.open()
        renameInputField.forceActiveFocus()
        renameInputField.selectAll()
    }

    onVisibleChanged: {
        if (visible) {
            blaze.refreshInstanceContent()
            blaze.refreshInstanceFiles()
            blaze.refreshInstanceLogs()
        }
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
                if (homeRoot.activeSubTab === "files") blaze.refreshInstanceFiles()
                else if (homeRoot.activeSubTab === "logs") blaze.refreshInstanceLogs()
            }
        }
    }

    FileDialog {
        id: localDropFileDlg
        property string targetCategory: "mods"
        title: "Add File to Instance"
        nameFilters: targetCategory === "mods" ? ["Minecraft Mods (*.jar)", "All files (*)"] : ["Packs (*.zip)", "All files (*)"]
        onAccepted: blaze.importLocalContentFile(targetCategory, selectedFile.toString())
    }

    FileDialog {
        id: fileManagerImportDlg
        title: "Import File into Current Folder"
        nameFilters: ["All files (*)"]
        onAccepted: blaze.importFileToCurrentDir(selectedFile.toString())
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
        color: "#050608"

        Rectangle {
            id: pillInner
            anchors.fill: parent
            anchors.margins: 2
            color: stp.activePill ? blaze.accentTint : (stpMouse.containsMouse ? "#1D2230" : "#151822")
            border.width: 1
            border.color: stp.activePill ? blaze.accentBright : (stpMouse.containsMouse ? "#384056" : "#262B3B")
            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: stp.activePill ? 2 : 0
                opacity: stp.activePill ? 1.0 : 0.0
                color: blaze.accentBright
                Behavior on height { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 130 } }
            }

            RowLayout {
                id: stpRow
                anchors.centerIn: parent
                spacing: 8

                Text {
                    text: stp.label
                    color: stp.activePill ? "#FFB067" : (stpMouse.containsMouse ? "#FFFFFF" : "#A6AEBF")
                    Behavior on color { ColorAnimation { duration: 110 } }
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Normal
                    font.hintingPreference: Font.PreferFullHinting
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: stp.badgeCount >= 0
                    Layout.alignment: Qt.AlignVCenter
                    color: stp.activePill ? blaze.accentColor : "#232836"
                    border.width: 1
                    border.color: stp.activePill ? blaze.accentSoft : "#32384A"
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }
                    implicitWidth: Math.max(20, bTxt.implicitWidth + 10)
                    implicitHeight: 18
                    Text {
                        id: bTxt
                        anchors.centerIn: parent
                        text: String(stp.badgeCount)
                        color: "#FFFFFF"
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
                homeRoot.editingFileRelPath = ""
                if (stp.tabId === "files") blaze.refreshInstanceFiles()
                else if (stp.tabId === "logs") blaze.refreshInstanceLogs()
                else blaze.refreshInstanceContent()
                homeRoot.activeSubTab = stp.tabId
            }
        }
    }

    // Reusable Beveled Text Input Background
    component OreFieldBg: Rectangle {
        property bool focused: false
        color: "#050608"
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: "#0E1016"
            border.width: 1
            border.color: parent.focused ? blaze.accentBright : "#282E3E"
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
        color: mriHover.containsMouse ? (dangerItem ? "#2B1418" : blaze.accentTint) : "#141720"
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
                   : (mriHover.containsMouse ? "#FFFFFF" : "#DCE2F0")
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
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: sfb.active ? blaze.accentTint : (sfbMouse.containsMouse ? "#1D2230" : "#151822")
            border.width: 1
            border.color: sfb.active ? blaze.accentBright : (sfbMouse.containsMouse ? "#384056" : "#262B3B")
            Behavior on color { ColorAnimation { duration: 110 } }
            Behavior on border.color { ColorAnimation { duration: 110 } }

            Rectangle {
                visible: sfb.active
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
                color: sfb.active ? "#FFB067" : (sfbMouse.containsMouse ? "#FFFFFF" : "#A6AEBF")
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
                font.hintingPreference: Font.PreferFullHinting
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                color: sfb.active ? blaze.accentColor : "#232836"
                border.width: 1
                border.color: sfb.active ? blaze.accentSoft : "#32384A"
                implicitWidth: Math.max(18, sfbCnt.implicitWidth + 8)
                implicitHeight: 16
                Text {
                    id: sfbCnt
                    anchors.centerIn: parent
                    text: String(sfb.count)
                    color: "#FFFFFF"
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
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: (pcb.checked || pcb.partial)
                   ? blaze.accentColor
                   : (pcbMouse.containsMouse ? "#1F2536" : "#12151E")
            border.width: 1
            border.color: (pcb.checked || pcb.partial)
                          ? blaze.accentSoft
                          : (pcbMouse.containsMouse ? "#495470" : "#31384C")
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
                        if (row.hasUpdate && row.projectId.length > 0) ++updCnt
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
                if (isMp) ++mpCnt
                else ++custCnt
                if (Boolean(it.hasUpdate) && (it.projectId || "").length > 0 && !(blaze.selectedModpackLocked && isMp)) {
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
                placeholderTextColor: "#666D80"
                color: "#F4F5F8"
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
                onClicked: homeRoot.requestBrowseHub(ipm.hubType)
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
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#141720"
                            border.color: "#343B50"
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
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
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
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: dropArea.containsDrag ? blaze.accentTint : "#151821"
                border.width: 1
                border.color: dropArea.containsDrag ? blaze.accentBright : "#262B3A"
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
                    color: "#050608"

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
                            anchors.margins: 2
                            color: packRow.isRowSelected
                                   ? blaze.accentTint
                                   : (pRowHover.hovered ? "#202534" : "#1B1F2B")
                            border.width: 1
                            border.color: packRow.isRowSelected
                                          ? blaze.accentBright
                                          : (model.hasUpdate
                                             ? "#B87822"
                                             : (pRowHover.hovered ? "#3C455E" : (model.enabled ? "#2F3649" : "#222634")))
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
                                color: "#050608"
                                opacity: model.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#141822"
                                    border.color: model.enabled ? "#343C52" : "#242836"
                                    border.width: 1
                                    clip: true

                                    Image {
                                        id: rowModIcon
                                        anchors.fill: parent
                                        source: model.iconKey.length > 0 ? ("image://modicon/" + model.iconKey) : ""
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
                                    color: pRowHover.hovered ? "#FFFFFF" : "#F4F5F8"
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
                                        visible: !model.enabled
                                        color: "#222634"
                                        border.color: "#384056"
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

                            // Center-Right: Modrinth-style Clickable <Version> + Subtle Filename
                            ColumnLayout {
                                Layout.preferredWidth: 260
                                Layout.minimumWidth: 160
                                Layout.maximumWidth: 280
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                opacity: model.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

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
                                               : (model.hasUpdate ? "#FFBE5C" : "#DCE2F0")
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
                                visible: !packRow.itemManagedLocked && model.hasUpdate && model.projectId.length > 0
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

                            // Smooth, Zero-Flicker OreUI Voxel Toggle Switch beside Remove
                            Rectangle {
                                id: toggleSwitch
                                Layout.preferredWidth: 46
                                Layout.preferredHeight: 26
                                Layout.alignment: Qt.AlignVCenter
                                color: "#050608"

                                property bool animateReady: false
                                Component.onCompleted: Qt.callLater(function() { toggleSwitch.animateReady = true })

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: model.enabled
                                           ? (swMouse.containsMouse ? "#25BA52" : "#1FA347")
                                           : (swMouse.containsMouse ? "#2C3346" : "#232836")
                                    border.width: 1
                                    border.color: model.enabled ? "#5CE083" : "#3A4259"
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
                                    y: 4
                                    width: 18
                                    height: 18
                                    x: model.enabled ? (parent.width - width - 4) : 4
                                    color: "#FFFFFF"
                                    border.color: "#050608"
                                    border.width: 1

                                    // Subtle top inner specular highlight on thumb
                                    Rectangle {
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
                                ToolTip.text: "Bundled by this modpack — disable with the toggle switch, or enable 'Edit modpack as instance' in Settings -> Installation to remove."
                                onClicked: blaze.deleteContentItem(ipm.category, model.fileName)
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
                    color: "#D0D6E4"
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
                    color: "#7E869A"
                    font.family: "Segoe UI"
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
                    onClicked: homeRoot.requestBrowseHub(ipm.hubType)
                }
            }
        }
    }

    ColumnLayout {
        id: pageMainCol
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
                color: "#050608"
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#151821"
                    border.width: 1
                    border.color: "#2C3244"

                    // Optional User Custom Banner Image
                    Image {
                        visible: blaze.selectedBannerUrl.length > 0
                        anchors.fill: parent
                        anchors.margins: 1
                        source: blaze.selectedBannerUrl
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
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            var w = width
                            var h = height
                            ctx.clearRect(0, 0, w, h)

                            var grad = ctx.createRadialGradient(w * 0.78, h * 0.48, 12, w * 0.78, h * 0.48, w * 0.52)
                            grad.addColorStop(0.0, "rgba(255, 138, 36, 0.30)")
                            grad.addColorStop(0.48, "rgba(223, 98, 20, 0.13)")
                            grad.addColorStop(1.0, "rgba(21, 24, 33, 0.0)")
                            ctx.fillStyle = grad
                            ctx.fillRect(0, 0, w, h)

                            ctx.fillStyle = "rgba(255, 152, 56, 0.18)"
                            ctx.fillRect(w - 256, 36, 72, 72)
                            ctx.fillStyle = "rgba(255, 196, 102, 0.34)"
                            ctx.fillRect(w - 244, 48, 48, 48)

                            ctx.fillStyle = "rgba(255, 168, 88, 0.12)"
                            ctx.fillRect(w - 370, 44, 64, 10)
                            ctx.fillRect(w - 354, 34, 32, 10)
                            ctx.fillRect(w - 144, 58, 56, 10)

                            var px = 12
                            ctx.fillStyle = "#1D212E"
                            for (var x1 = Math.floor(w * 0.38); x1 < w; x1 += px) {
                                var i1 = Math.floor(x1 / px)
                                var bh1 = Math.floor(3 + 2.4 * Math.sin(i1 * 0.24) + 1.5 * Math.cos(i1 * 0.41))
                                ctx.fillRect(x1, h - bh1 * px, px, bh1 * px)
                            }

                            ctx.fillStyle = "#10131B"
                            for (var x2 = Math.floor(w * 0.48); x2 < w; x2 += px) {
                                var i2 = Math.floor(x2 / px)
                                var bh2 = Math.floor(1.8 + 1.5 * Math.cos(i2 * 0.33))
                                ctx.fillRect(x2, h - bh2 * px, px, bh2 * px)
                            }

                            ctx.fillStyle = "rgba(255, 174, 84, 0.55)"
                            var sparks = [[0.64, 0.30], [0.71, 0.56], [0.85, 0.24], [0.91, 0.48], [0.76, 0.18]]
                            for (var s = 0; s < sparks.length; ++s) {
                                ctx.fillRect(Math.floor(w * sparks[s][0]), Math.floor(h * sparks[s][1]), 6, 6)
                            }
                        }
                    }

                    // Top inner specular highlight edge
                    Rectangle {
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

                            // Live Running / Preparing Badge ONLY when active ("READY TO PLAY" pill removed!)
                            Rectangle {
                                visible: blaze.isRunning || blaze.isBusy
                                color: "#050608"
                                implicitWidth: runRow.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: blaze.isRunning ? "#11291A" : blaze.accentTint
                                    border.width: 1
                                    border.color: blaze.isRunning ? "#29D66B" : blaze.accentBright
                                }
                                RowLayout {
                                    id: runRow
                                    anchors.centerIn: parent
                                    spacing: 8
                                    BlazeSpinner {
                                        visible: blaze.isBusy && !blaze.isRunning
                                        size: 18
                                        running: blaze.isBusy && !blaze.isRunning
                                    }
                                    Rectangle {
                                        visible: blaze.isRunning
                                        width: 8; height: 8
                                        color: "#2AE86E"
                                    }
                                    Text {
                                        text: blaze.isRunning ? "PLAYING NOW" : "PREPARING"
                                        color: "#F0F2F7"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Rectangle {
                                color: "#050608"
                                implicitWidth: ldrLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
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
                                color: "#050608"
                                implicitWidth: ramLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#191D28"
                                    border.width: 1
                                    border.color: "#2E3547"
                                }
                                Text {
                                    id: ramLbl
                                    anchors.centerIn: parent
                                    text: (blaze.selectedRamMb / 1024).toFixed(1) + " GB RAM"
                                    color: "#C4CCDE"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }

                            // Clickable Modpack Update Notification Pill (visible when a newer modpack release exists)
                            TactileButton {
                                visible: blaze.selectedHasModpackUpdate && !blaze.isBusy && !blaze.isRunning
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
                                        color: "#050608"
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            color: "#141720"
                                            border.color: "#343B50"
                                            border.width: 1
                                        }
                                    }

                                    contentItem: ColumnLayout {
                                        spacing: 2

                                        MenuRowItem {
                                            label: "+ Add Content (Hub)"
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestBrowseHub("mod") }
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
                                            label: "Verify / Reinstall Files"
                                            onTriggered: { moreActionsPopup.close(); blaze.reinstallOrSwitchModpack("") }
                                        }
                                        Rectangle { Layout.fillWidth: true; height: 1; color: "#262B3A"; Layout.topMargin: 2; Layout.bottomMargin: 2 }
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
                                color: "#050608"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#1B1F2B"
                                    border.color: "#343C52"
                                    border.width: 1

                                    Image {
                                        anchors.centerIn: parent
                                        width: 40
                                        height: 40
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
                                    color: "#FFFFFF"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 24
                                    font.weight: Font.Normal
                                    font.hintingPreference: Font.PreferFullHinting
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: blaze.instanceMods.length + (blaze.instanceMods.length === 1 ? " mod" : " mods") +
                                          "  |  " + blaze.selectedPlayTime +
                                          "  |  Last played: " + blaze.selectedLastPlayed
                                    color: "#A6AEBF"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Sharp Voxel Progress Bar when Preparing
                        Rectangle {
                            visible: blaze.isBusy
                            Layout.fillWidth: true
                            height: 10
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                color: "#0F1219"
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
                                visible: blaze.isBusy
                                text: blaze.statusText
                                color: "#FFCA99"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Item {
                                visible: !blaze.isBusy
                                Layout.fillWidth: true
                            }

                            OreComboBox {
                                id: heroVerCombo
                                Layout.preferredWidth: 228
                                implicitHeight: 48
                                enabled: !blaze.isBusy && !blaze.isRunning && !blaze.selectedModpackLocked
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
                                text: blaze.isRunning ? "Stop" : (blaze.isBusy ? "Cancel" : "Play")
                                variant: (blaze.isRunning || blaze.isBusy) ? "danger" : "emerald"
                                fontSize: 16
                                showPlayTriangle: !blaze.isRunning && !blaze.isBusy
                                onClicked: blaze.playSelected()
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 2. MODRINTH-STYLE INSTANCE WORKSPACE TABS (Mods, Resource Packs, Shaders, Files, Logs)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SubTabPill { tabId: "mods";          label: "Mods";           badgeCount: blaze.instanceMods.length }
                SubTabPill { tabId: "resourcepacks"; label: "Resource Packs"; badgeCount: blaze.instanceResourcePacks.length }
                SubTabPill { tabId: "shaderpacks";   label: "Shaders";        badgeCount: blaze.instanceShaderPacks.length }
                SubTabPill { tabId: "files";         label: "Files";          badgeCount: -1 }
                SubTabPill { tabId: "logs";          label: "Logs";           badgeCount: -1 }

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
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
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
            // SUB-TABS 1/2/3: MODS, RESOURCE PACKS, SHADERS (Virtualized ListView!)
            // =================================================================
            InlinePackManager {
                visible: homeRoot.activeSubTab === "mods"
                Layout.fillWidth: true
                Layout.fillHeight: true
                category: "mods"
                hubType: "mod"
                emptyHint: "No mods installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceMods
            }

            InlinePackManager {
                visible: homeRoot.activeSubTab === "resourcepacks"
                Layout.fillWidth: true
                Layout.fillHeight: true
                category: "resourcepacks"
                hubType: "resourcepack"
                emptyHint: "No resource packs installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceResourcePacks
            }

            InlinePackManager {
                visible: homeRoot.activeSubTab === "shaderpacks"
                Layout.fillWidth: true
                Layout.fillHeight: true
                category: "shaderpacks"
                hubType: "shader"
                emptyHint: "No shader packs installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceShaderPacks
            }

            // =================================================================
            // SUB-TAB 4: MODRINTH-STYLE INSTANCE FILE MANAGER (.minecraft)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "files"
                Layout.fillWidth: true
                Layout.fillHeight: true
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
                        placeholderTextColor: "#666D80"
                        color: "#F4F5F8"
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
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#0E1016"
                            border.color: "#282E3E"
                            border.width: 1
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            text: ".minecraft / " + homeRoot.editingFileRelPath
                            color: "#DCE2F0"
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
                                color: "#050608"
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#141720"
                                    border.color: "#343B50"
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
                                    color: "#262B3A"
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
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#11141C"
                        border.color: "#242938"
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
                            color: blaze.currentFilesSubpath.length === 0 ? "#F0F2F7" : (rootSegHover.containsMouse ? blaze.accentSoft : "#969EB2")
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
                                    color: isLastSeg ? "#FFD0A3" : (segHover.containsMouse ? blaze.accentSoft : "#969EB2")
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
                        placeholderTextColor: "#666D80"
                        color: "#F4F5F8"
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
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#090B0F"
                        border.color: "#282E3E"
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
                    color: "#050608"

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
                        anchors.margins: 2
                        color: "#151821"
                        border.color: "#262B3A"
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
                            color: "#050608"

                            HoverHandler { id: fRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: fRowHover.hovered ? "#1F2432" : "#181C26"
                                    border.color: fRowHover.hovered ? "#3C455E" : "#252A3A"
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
                                                         : (modelData.fileKind === "image" ? "#5532D67A" : "#2B3246"))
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
                                        color: modelData.isDir ? "#FFD4A3" : "#F4F5F8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 13
                                        font.weight: modelData.isDir ? Font.Bold : Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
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
                                        color: "#9AA2B5"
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
                        color: "#8E96AA"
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
                Layout.fillWidth: true
                Layout.fillHeight: true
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
                        placeholderTextColor: "#666D80"
                        color: "#F4F5F8"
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
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#090B0F"
                        border.color: "#252A3A"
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
                            color: "#D0D6E4"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Launch this instance once to generate logs/latest.log."
                            color: "#7E869A"
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                        }
                    }
                }
            }
    }

    // Shared File/Folder Row Action Popup (1. Rename, 2. Open in File Explorer, 3. Move, 4. Copy, 5. Delete)
    Popup {
        id: fileItemMenu
        parent: Overlay.overlay
        width: 226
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
            color: "#050608"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#141720"
                border.color: "#343B50"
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
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: "#262B3A"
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

        Overlay.modal: Rectangle { color: "#C8050608" }
        background: Rectangle {
            color: "#050608"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#161922"
                border.color: "#343B50"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Rename Item"
                    color: "#F4F5F8"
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
                color: "#9AA2B5"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            TextField {
                id: renameInputField
                Layout.fillWidth: true
                implicitHeight: 40
                color: "#F4F5F8"
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 12
                onAccepted: {
                    if (text.trim().length > 0 && text.trim() !== homeRoot.renamingOldName) {
                        blaze.renameInstancePath(homeRoot.renamingOldName, text.trim())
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
                        blaze.renameInstancePath(homeRoot.renamingOldName, renameInputField.text.trim())
                        renameFilePopup.close()
                    }
                }
            }
        }
    }
}
