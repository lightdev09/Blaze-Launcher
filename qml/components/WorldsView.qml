import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: rootWrap
    color: blaze.themeBgPage

    signal requestBrowseDatapacks(string instanceId, string worldFolder)

    property string searchQuery: ""
    property var collapsedInstances: ({})
    property string dpInstanceId: ""
    property string dpInstanceName: ""
    property string dpWorldFolder: ""
    property string dpWorldDisplayName: ""
    property var dpItems: []

    property string bkInstanceId: ""
    property string bkInstanceName: ""
    property string bkWorldFolder: ""
    property string bkWorldDisplayName: ""
    property bool bkInstanceRunning: false
    property string bkConfirmRestoreName: ""
    property var bkItems: []
    property string importTargetInstanceId: ""

    // Active World Action Menu state
    property string actInstanceId: ""
    property string actInstanceName: ""
    property string actWorldFolder: ""
    property string actWorldDisplay: ""
    property bool actInstanceRunning: false
    property bool actConfirmDelete: false

    function isInstanceCollapsed(instId) {
        return Boolean(collapsedInstances[instId])
    }

    function toggleInstanceCollapsed(instId) {
        var next = Object.assign({}, collapsedInstances)
        next[instId] = !Boolean(next[instId])
        collapsedInstances = next
    }

    function openWorldActionMenu(anchorItem, grp, w) {
        actInstanceId = w.instanceId || grp.instanceId || ""
        actInstanceName = grp.instanceName || "Instance"
        actWorldFolder = w.folderName || ""
        actWorldDisplay = w.displayName || w.folderName || "World"
        actInstanceRunning = Boolean(grp.running)
        actConfirmDelete = false

        var ov = Overlay.overlay
        if (ov && anchorItem) {
            var pt = anchorItem.mapToItem(ov, anchorItem.width + 6, 4)
            var estH = 248
            if (pt.x + worldActionMenu.width > ov.width - 10) {
                var leftPt = anchorItem.mapToItem(ov, -worldActionMenu.width - 6, 4)
                worldActionMenu.x = Math.max(8, leftPt.x)
            } else {
                worldActionMenu.x = Math.max(8, pt.x)
            }
            worldActionMenu.y = Math.max(8, Math.min(ov.height - estH - 8, pt.y))
        }
        worldActionMenu.open()
    }

    function modeShortTag(mode) {
        if (mode === "Creative") return "CRTV"
        if (mode === "Hardcore") return "HC"
        if (mode === "Adventure") return "ADV"
        if (mode === "Spectator") return "SPEC"
        return "SURV"
    }

    function openWorldDatapacks(instId, instName, worldFolder, worldDisplay) {
        dpInstanceId = instId
        dpInstanceName = instName
        dpWorldFolder = worldFolder
        dpWorldDisplayName = worldDisplay || worldFolder
        dpItems = blaze.listWorldDatapacks(instId, worldFolder)
        worldDatapacksModal.open()
    }

    function openWorldBackups(instId, instName, worldFolder, worldDisplay, isInstRunning) {
        bkInstanceId = instId
        bkInstanceName = instName
        bkWorldFolder = worldFolder
        bkWorldDisplayName = worldDisplay || worldFolder
        bkInstanceRunning = Boolean(isInstRunning)
        bkConfirmRestoreName = ""
        bkItems = blaze.listWorldBackups(instId, worldFolder)
        worldBackupsModal.open()
    }

    // Reusable Beveled Action Menu Row (root-scope component)
    component WorldMenuRow: Rectangle {
        id: wmr
        property string label: ""
        property bool dangerItem: false
        property bool accentItem: false
        property bool enabledRow: true
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 34
        opacity: enabledRow ? 1.0 : 0.45
        color: (enabledRow && wmrHover.containsMouse)
               ? (dangerItem ? "#2B1418" : (accentItem ? "#132E1C" : blaze.accentTint))
               : blaze.themeBgPopup
        border.width: (enabledRow && wmrHover.containsMouse) ? 1 : 0
        border.color: dangerItem ? "#C62D39" : (accentItem ? "#2AE86E" : blaze.accentBorderMuted)

        Rectangle {
            visible: wmr.enabledRow && wmrHover.containsMouse
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 3
            color: wmr.dangerItem ? "#FF6E7A" : (wmr.accentItem ? "#2AE86E" : blaze.accentBright)
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            text: wmr.label
            color: wmr.dangerItem
                   ? (wmrHover.containsMouse ? "#FF9AA2" : "#F26D78")
                   : (wmr.accentItem
                      ? (wmrHover.containsMouse ? "#9AF5BA" : "#5CE083")
                      : (wmrHover.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary))
            font.family: blaze.pixelFontFamily
            font.pixelSize: 10
            font.hintingPreference: Font.PreferFullHinting
        }

        MouseArea {
            id: wmrHover
            anchors.fill: parent
            hoverEnabled: true
            enabled: wmr.enabledRow
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: wmr.triggered()
        }
    }

    Connections {
        target: blaze
        function onDatapacksChanged() {
            if (worldDatapacksModal.opened && rootWrap.dpInstanceId.length > 0 && rootWrap.dpWorldFolder.length > 0) {
                rootWrap.dpItems = blaze.listWorldDatapacks(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
            }
        }
        function onWorldBackupsChanged() {
            if (worldBackupsModal.opened && rootWrap.bkInstanceId.length > 0 && rootWrap.bkWorldFolder.length > 0) {
                rootWrap.bkItems = blaze.listWorldBackups(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
            }
        }
    }

    Loader {
        id: worldDpImportDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerWorldDpDlg
                FileDialog {
                    id: innerWorldDpDlg
                    title: "Add Data Pack (.zip)"
                    nameFilters: ["Data Packs (*.zip)", "All files (*)"]
                    onAccepted: {
                        blaze.importWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, selectedFile.toString())
                        Qt.callLater(function() { worldDpImportDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { worldDpImportDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: importWorldDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerImpWorldDlg
                FileDialog {
                    id: innerImpWorldDlg
                    title: "Import Minecraft World (.zip)"
                    nameFilters: ["Minecraft World Archive (*.zip)", "All files (*)"]
                    onAccepted: {
                        if (rootWrap.importTargetInstanceId.length > 0) {
                            blaze.importWorldFromFile(rootWrap.importTargetInstanceId, selectedFile.toString())
                        }
                        Qt.callLater(function() { importWorldDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { importWorldDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: exportWorldDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerExpWorldDlg
                FileDialog {
                    id: innerExpWorldDlg
                    fileMode: FileDialog.SaveFile
                    title: "Export World Archive (.zip)"
                    nameFilters: ["World Archive (*.zip)"]
                    onAccepted: {
                        if (rootWrap.bkInstanceId.length > 0 && rootWrap.bkWorldFolder.length > 0) {
                            blaze.exportWorldToFile(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, selectedFile.toString())
                        }
                        Qt.callLater(function() { exportWorldDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { exportWorldDlg.active = false })
                }
            }
        }
    }

    function modeColor(mode) {
        if (mode === "Creative") return "#52AEFF"
        if (mode === "Hardcore") return "#F45B69"
        if (mode === "Adventure") return "#FFB24A"
        return "#2CE574"
    }

    function matchesFilter(group, world) {
        var q = rootWrap.searchQuery.trim().toLowerCase()
        if (q.length === 0) return true
        if ((group.instanceName || "").toLowerCase().indexOf(q) >= 0) return true
        if (world && (world.displayName || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    // =========================================================================
    // MAIN SCROLLABLE INSTANCE-GROUPED WORLDS GRID (Matches HomeDashboardView)
    // =========================================================================
    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            id: worldsContent
            width: Math.max(400, root.availableWidth - 52)
            x: 26
            y: 20
            spacing: 22

            // Minimal Top Filter & Refresh Row (matching HomeDashboardView's airy top bar)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: blaze.totalWorldCount + (blaze.totalWorldCount === 1 ? " world" : " worlds") +
                          " across " + blaze.worldGroups.length + (blaze.worldGroups.length === 1 ? " instance" : " instances") +
                          "  |  Click a world for actions, double-click to launch"
                    color: "#7E869B"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                TextField {
                    id: searchBox
                    Layout.preferredWidth: 236
                    implicitHeight: 34
                    placeholderText: "Filter worlds or instances..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    leftPadding: 11
                    onTextChanged: rootWrap.searchQuery = text
                    background: Rectangle {
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: searchBox.activeFocus ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                        }
                    }
                }

                TactileButton {
                    text: "Refresh"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: blaze.refreshWorlds()
                }
            }

            // Collapsible Instance Groups (each Instance is a Home-style collapsible group!)
            Repeater {
                model: blaze.worldGroups

                delegate: ColumnLayout {
                    id: instGroupBlock
                    property var grp: modelData
                    readonly property string instId: grp.instanceId || ""
                    readonly property string instName: grp.instanceName || "Instance"
                    readonly property bool isRunning: Boolean(grp.running)
                    readonly property bool isCollapsed: rootWrap.isInstanceCollapsed(instId)
                    readonly property string instIconUrl: {
                        var list = blaze.instances || []
                        for (var i = 0; i < list.length; ++i) {
                            if (list[i].id === instId && list[i].iconUrl) return list[i].iconUrl
                        }
                        return "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                    }
                    readonly property var filteredWorlds: {
                        var res = []
                        var list = grp.worlds || []
                        for (var i = 0; i < list.length; ++i) {
                            if (rootWrap.matchesFilter(grp, list[i])) res.push(list[i])
                        }
                        return res
                    }
                    readonly property bool groupVisible: {
                        var q = rootWrap.searchQuery.trim().toLowerCase()
                        if (q.length === 0) return true
                        if (instName.toLowerCase().indexOf(q) >= 0) return true
                        return filteredWorlds.length > 0
                    }

                    visible: groupVisible
                    Layout.fillWidth: true
                    spacing: 14

                    // Home-style collapsible group header: [v] [icon] Instance Name [count] (Loader MC) ------- Import | Folder | Launch
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 28

                        HoverHandler { id: grpHdrHover }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 10

                            RowLayout {
                                spacing: 9
                                Layout.alignment: Qt.AlignVCenter

                                // Crisp pixelated chevron (v when expanded, > when collapsed)
                                Canvas {
                                    width: 12
                                    height: 12
                                    Layout.alignment: Qt.AlignVCenter
                                    property bool collapsed: instGroupBlock.isCollapsed
                                    property color fg: grpHdrHover.hovered ? blaze.accentSoft : "#969EB4"
                                    onCollapsedChanged: requestPaint()
                                    onFgChanged: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = fg
                                        if (collapsed) {
                                            ctx.fillRect(3, 1, 2, 2)
                                            ctx.fillRect(5, 3, 2, 2)
                                            ctx.fillRect(7, 5, 2, 2)
                                            ctx.fillRect(5, 7, 2, 2)
                                            ctx.fillRect(3, 9, 2, 2)
                                        } else {
                                            ctx.fillRect(1, 3, 2, 2)
                                            ctx.fillRect(3, 5, 2, 2)
                                            ctx.fillRect(5, 7, 2, 2)
                                            ctx.fillRect(7, 5, 2, 2)
                                            ctx.fillRect(9, 3, 2, 2)
                                        }
                                    }
                                }

                                // Crisp compact instance icon badge
                                Rectangle {
                                    Layout.preferredWidth: 22
                                    Layout.preferredHeight: 22
                                    Layout.alignment: Qt.AlignVCenter
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        color: blaze.themeBgCard
                                        border.color: instGroupBlock.isRunning ? "#2AE86E" : "#2E3548"
                                        border.width: 1
                                        clip: true
                                        Image {
                                            anchors.fill: parent
                                            anchors.margins: 1
                                            source: instGroupBlock.instIconUrl
                                            sourceSize: Qt.size(44, 44)
                                            asynchronous: true
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                        }
                                    }
                                }

                                Text {
                                    text: instGroupBlock.instName
                                    color: grpHdrHover.hovered ? blaze.themeTextPrimary : blaze.themeTextPrimary
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                    font.hintingPreference: Font.PreferFullHinting
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    color: blaze.themeBgCard
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                    implicitWidth: Math.max(22, wCntTxt.implicitWidth + 10)
                                    implicitHeight: 18
                                    Text {
                                        id: wCntTxt
                                        anchors.centerIn: parent
                                        text: String(instGroupBlock.filteredWorlds.length)
                                        color: "#9AA3B8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                Text {
                                    text: (instGroupBlock.grp.loader || "Vanilla") + " " + (instGroupBlock.grp.mcVersion || "")
                                    color: "#6F788E"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Rectangle {
                                    visible: instGroupBlock.isRunning
                                    Layout.alignment: Qt.AlignVCenter
                                    width: 8
                                    height: 8
                                    color: "#2AE86E"
                                }
                            }

                            // Horizontal divider rule stretching cleanly across the rest of the row
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBorderSubtle
                            }

                            // Subtle Instance-Level Actions (fade up cleanly on hover like HomeDashboardView's Rename/Delete)
                            RowLayout {
                                id: grpActionsRow
                                spacing: 8
                                Layout.alignment: Qt.AlignVCenter
                                opacity: grpHdrHover.hovered ? 1.0 : 0.52
                                Behavior on opacity { NumberAnimation { duration: 110 } }

                                TactileButton {
                                    text: "Import World"
                                    variant: "link"
                                    fontSize: 10
                                    enabledButton: !blaze.worldsBusy
                                    onClicked: {
                                        rootWrap.importTargetInstanceId = instGroupBlock.instId
                                        importWorldDlg.open()
                                    }
                                }

                                TactileButton {
                                    text: "Saves"
                                    variant: "link"
                                    fontSize: 10
                                    onClicked: blaze.openWorldFolder(instGroupBlock.instId, "")
                                }

                                TactileButton {
                                    visible: !blaze.isBusy && !instGroupBlock.isRunning
                                    text: "Launch"
                                    variant: "link"
                                    fontSize: 10
                                    onClicked: blaze.playInstance(instGroupBlock.instId)
                                }
                            }
                        }

                        // Clicking header name/divider collapses or expands the instance group
                        MouseArea {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            anchors.rightMargin: grpActionsRow.implicitWidth + 14
                            cursorShape: Qt.PointingHandCursor
                            onClicked: rootWrap.toggleInstanceCollapsed(instGroupBlock.instId)
                        }
                    }

                    // Squared World Icon Grid (matching HomeDashboardView's instance tile grid!)
                    Flow {
                        visible: !instGroupBlock.isCollapsed && instGroupBlock.filteredWorlds.length > 0
                        Layout.fillWidth: true
                        spacing: 16

                        Repeater {
                            model: instGroupBlock.filteredWorlds

                            delegate: Item {
                                id: worldTile
                                property var w: modelData
                                width: 162
                                height: tileCol.implicitHeight + 20

                                readonly property bool tileHovered: tileMouse.containsMouse || quickPlayMouse.containsMouse

                                // Subtle Blaze OreUI hover / highlight plate (pixel-sharp, zero blurry scale)
                                Rectangle {
                                    anchors.fill: parent
                                    color: worldTile.tileHovered ? "#050608" : "transparent"
                                    Behavior on color { ColorAnimation { duration: 95 } }

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: worldTile.tileHovered ? "#191E2B" : "transparent"
                                        border.width: worldTile.tileHovered ? 1 : 0
                                        border.color: blaze.accentBright
                                        Behavior on color { ColorAnimation { duration: 95 } }
                                    }
                                }

                                MouseArea {
                                    id: tileMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: rootWrap.openWorldActionMenu(worldTile, instGroupBlock.grp, worldTile.w)
                                    onDoubleClicked: {
                                        if (!blaze.isBusy && !instGroupBlock.isRunning) {
                                            worldActionMenu.close()
                                            blaze.playWorld(worldTile.w.instanceId, worldTile.w.folderName)
                                        }
                                    }
                                }

                                ColumnLayout {
                                    id: tileCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 10
                                    spacing: 9

                                    // Crisp 120x120 Squared World Icon Box
                                    Rectangle {
                                        Layout.preferredWidth: 120
                                        Layout.preferredHeight: 120
                                        Layout.alignment: Qt.AlignHCenter
                                        color: blaze.themeBgFrame

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: worldTile.tileHovered ? "#212738" : "#161A25"
                                            border.width: 1
                                            border.color: worldTile.tileHovered ? blaze.accentBright : blaze.themeBorder
                                            Behavior on color { ColorAnimation { duration: 95 } }
                                            Behavior on border.color { ColorAnimation { duration: 95 } }
                                            clip: true

                                            // World icon.png
                                            Image {
                                                visible: Boolean(worldTile.w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                source: worldTile.w.hasIcon ? worldTile.w.iconUrl : ""
                                                sourceSize: Qt.size(192, 192)
                                                cache: false
                                                asynchronous: true
                                                smooth: false
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            // Fallback crisp grass-block voxel icon when no icon.png exists
                                            Column {
                                                visible: !Boolean(worldTile.w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                Rectangle { width: parent.width; height: 34; color: "#52BA47" }
                                                Rectangle { width: parent.width; height: 6; color: "#3A8F32" }
                                                Rectangle { width: parent.width; height: parent.height - 40; color: "#6E4C32" }
                                            }

                                            // Top 2px OreUI specular highlight edge
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                height: 2
                                                color: worldTile.tileHovered ? "#44FFFFFF" : "#22FFFFFF"
                                            }
                                        }

                                        // Compact Game Mode Corner Badge (matching HomeDashboardView's UPD badge)
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            width: modeTagTxt.implicitWidth + 10
                                            height: 17
                                            color: blaze.themeBgWindow
                                            border.color: rootWrap.modeColor(worldTile.w.gameMode)
                                            border.width: 1
                                            Text {
                                                id: modeTagTxt
                                                anchors.centerIn: parent
                                                text: rootWrap.modeShortTag(worldTile.w.gameMode)
                                                color: rootWrap.modeColor(worldTile.w.gameMode)
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 8
                                                font.weight: Font.Bold
                                            }
                                        }

                                        // Quick-Launch Play Corner Button on hover
                                        Rectangle {
                                            visible: worldTile.tileHovered && !blaze.isBusy && !instGroupBlock.isRunning
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            width: 26
                                            height: 26
                                            color: blaze.themeBgFrame

                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusControl
                                                color: quickPlayMouse.containsMouse ? "#28BE56" : "#1FA347"
                                                border.color: "#5CE083"
                                                border.width: 1

                                                Canvas {
                                                    anchors.centerIn: parent
                                                    width: 8
                                                    height: 10
                                                    onPaint: {
                                                        var ctx = getContext("2d")
                                                        ctx.clearRect(0, 0, width, height)
                                                        ctx.fillStyle = "#FFFFFF"
                                                        ctx.fillRect(1, 0, 2, 10)
                                                        ctx.fillRect(3, 2, 2, 6)
                                                        ctx.fillRect(5, 4, 2, 2)
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: quickPlayMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: function(mouse) {
                                                    mouse.accepted = true
                                                    blaze.playWorld(worldTile.w.instanceId, worldTile.w.folderName)
                                                }
                                            }

                                            ToolTip.visible: quickPlayMouse.containsMouse
                                            ToolTip.delay: 200
                                            ToolTip.text: "Launch directly into " + (worldTile.w.displayName || worldTile.w.folderName)
                                        }
                                    }

                                    // World Display Name (centered under squared icon, wraps cleanly up to 2 lines)
                                    Text {
                                        Layout.fillWidth: true
                                        text: worldTile.w.displayName || worldTile.w.folderName
                                        color: worldTile.tileHovered ? blaze.themeTextPrimary : blaze.themeTextPrimary
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 11
                                        font.hintingPreference: Font.PreferFullHinting
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    // Subtle MC Version + Last Played sublabel
                                    Text {
                                        Layout.fillWidth: true
                                        text: "MC " + (worldTile.w.mcVersion || instGroupBlock.grp.mcVersion) +
                                              (worldTile.w.lastPlayed ? (" | " + worldTile.w.lastPlayed) : "")
                                        color: worldTile.tileHovered ? blaze.accentSoft : "#7E869B"
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                ToolTip.visible: tileMouse.containsMouse && !quickPlayMouse.containsMouse
                                ToolTip.delay: 350
                                ToolTip.text: (worldTile.w.displayName || worldTile.w.folderName) + " (" +
                                              (worldTile.w.gameMode || "Survival") + " | MC " +
                                              (worldTile.w.mcVersion || instGroupBlock.grp.mcVersion) +
                                              " | Last played: " + (worldTile.w.lastPlayed || "Unknown") + ")"
                            }
                        }
                    }

                    // Compact Empty Instance Hint (matching HomeDashboardView's empty group box)
                    Rectangle {
                        visible: !instGroupBlock.isCollapsed && instGroupBlock.filteredWorlds.length === 0
                        Layout.fillWidth: true
                        implicitHeight: 42
                        color: blaze.themeBgInput
                        border.color: blaze.themeBgCardHover
                        border.width: 1

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            text: "No saved worlds in " + instGroupBlock.instName + " yet."
                            color: "#6B7388"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 24 }
        }
    }

    // Shared World Tile Action Popup (Play, Backups, Data Packs, Folder, Export, Delete)
    Popup {
        id: worldActionMenu
        parent: Overlay.overlay
        width: 224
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

            Text {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                text: rootWrap.actWorldDisplay
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder; Layout.bottomMargin: 2 }

            WorldMenuRow {
                label: "Play World"
                accentItem: true
                enabledRow: !blaze.isBusy && !rootWrap.actInstanceRunning
                onTriggered: {
                    worldActionMenu.close()
                    blaze.playWorld(rootWrap.actInstanceId, rootWrap.actWorldFolder)
                }
            }

            WorldMenuRow {
                label: "Backups & Restore"
                onTriggered: {
                    worldActionMenu.close()
                    rootWrap.openWorldBackups(rootWrap.actInstanceId, rootWrap.actInstanceName, rootWrap.actWorldFolder, rootWrap.actWorldDisplay, rootWrap.actInstanceRunning)
                }
            }

            WorldMenuRow {
                label: "Data Packs"
                onTriggered: {
                    worldActionMenu.close()
                    rootWrap.openWorldDatapacks(rootWrap.actInstanceId, rootWrap.actInstanceName, rootWrap.actWorldFolder, rootWrap.actWorldDisplay)
                }
            }

            WorldMenuRow {
                label: "Open World Folder"
                onTriggered: {
                    worldActionMenu.close()
                    blaze.openWorldFolder(rootWrap.actInstanceId, rootWrap.actWorldFolder)
                }
            }

            WorldMenuRow {
                label: "Export World (.zip)"
                enabledRow: !blaze.worldsBusy
                onTriggered: {
                    worldActionMenu.close()
                    rootWrap.bkInstanceId = rootWrap.actInstanceId
                    rootWrap.bkWorldFolder = rootWrap.actWorldFolder
                    exportWorldDlg.open()
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }

            WorldMenuRow {
                visible: !rootWrap.actConfirmDelete
                label: "Delete World"
                dangerItem: true
                onTriggered: rootWrap.actConfirmDelete = true
            }

            WorldMenuRow {
                visible: rootWrap.actConfirmDelete
                label: "Confirm Delete?"
                dangerItem: true
                onTriggered: {
                    rootWrap.actConfirmDelete = false
                    worldActionMenu.close()
                    blaze.deleteWorld(rootWrap.actInstanceId, rootWrap.actWorldFolder)
                }
            }
        }
    }

    // Per-World Data Packs Manager Popup
    Popup {
        id: worldDatapacksModal
        anchors.centerIn: Overlay.overlay
        width: 620
        height: 500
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
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Data Packs — " + rootWrap.dpWorldDisplayName
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: rootWrap.dpInstanceName + "  |  " + rootWrap.dpItems.length +
                              (rootWrap.dpItems.length === 1 ? " data pack" : " data packs")
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: worldDatapacksModal.close()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    text: "Browse Data Packs"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: {
                        worldDatapacksModal.close()
                        rootWrap.requestBrowseDatapacks(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
                    }
                }
                TactileButton {
                    text: "Add .zip..."
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: worldDpImportDlg.open()
                }
                TactileButton {
                    text: "Open Folder"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openWorldDatapacksFolder(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
                }
                Item { Layout.fillWidth: true }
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
                    id: worldDpList
                    visible: rootWrap.dpItems.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    clip: true
                    model: rootWrap.dpItems

                    delegate: Rectangle {
                        width: worldDpList.width
                        height: 52
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeButtonGhostBg
                            border.color: modelData.enabled ? "#2E3548" : "#222634"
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
                                opacity: modelData.enabled ? 1.0 : 0.55
                                Text {
                                    text: modelData.displayName || modelData.fileName
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.sizeLabel || "") + (modelData.enabled ? "" : "  |  DISABLED")
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            // OreUI Toggle Switch
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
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
                                    width: 16
                                    height: 16
                                    x: modelData.enabled ? (parent.width - width - 4) : 4
                                    color: "#FFFFFF"
                                    border.color: blaze.themeBgFrame
                                    border.width: 1
                                    Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.toggleWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, modelData.fileName)
                                }
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: blaze.deleteWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, modelData.fileName)
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                ColumnLayout {
                    visible: rootWrap.dpItems.length === 0
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No data packs installed in this world yet."
                        color: blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Browse Modrinth & CurseForge or add a local .zip data pack."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }
        }
    }

    // Per-World Backups, Restore & Portable Export Popup
    Popup {
        id: worldBackupsModal
        anchors.centerIn: Overlay.overlay
        width: 650
        height: 520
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
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "World Backups — " + rootWrap.bkWorldDisplayName
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: rootWrap.bkInstanceName + "  |  " + rootWrap.bkItems.length +
                              (rootWrap.bkItems.length === 1 ? " snapshot" : " snapshots") +
                              "  |  Safety backup saved automatically before restore"
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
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
                    onClicked: worldBackupsModal.close()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    text: "Create Backup"
                    iconKind: "plus"
                    variant: "emerald"
                    fontSize: 10
                    enabledButton: !blaze.worldsBusy
                    implicitHeight: 36
                    onClicked: blaze.createWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
                }
                TactileButton {
                    text: "Export World .zip..."
                    variant: "primary"
                    fontSize: 10
                    enabledButton: !blaze.worldsBusy
                    implicitHeight: 36
                    onClicked: exportWorldDlg.open()
                }
                TactileButton {
                    text: "Open Backups Folder"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openWorldBackupsFolder(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
                }
                Item { Layout.fillWidth: true }
                RowLayout {
                    visible: blaze.worldsBusy
                    spacing: 6
                    BlazeSpinner { size: 18; running: blaze.worldsBusy }
                    Text {
                        text: blaze.worldsStatus || "Working..."
                        color: blaze.accentSoft
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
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
                    id: worldBkList
                    visible: rootWrap.bkItems.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    clip: true
                    model: rootWrap.bkItems

                    delegate: Rectangle {
                        readonly property bool confirmingRestore: rootWrap.bkConfirmRestoreName === modelData.fileName
                        width: worldBkList.width
                        height: 54
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeButtonGhostBg
                            border.color: "#2E3548"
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
                                Text {
                                    text: modelData.fileName
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.createdLabel || "") + "  |  " + (modelData.sizeLabel || "")
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            TactileButton {
                                visible: !parent.parent.confirmingRestore
                                text: "Restore"
                                variant: "amber"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy && !rootWrap.bkInstanceRunning
                                implicitHeight: 30
                                onClicked: rootWrap.bkConfirmRestoreName = modelData.fileName
                            }

                            TactileButton {
                                visible: parent.parent.confirmingRestore
                                text: "Confirm Restore?"
                                variant: "primary"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy && !rootWrap.bkInstanceRunning
                                implicitHeight: 30
                                onClicked: {
                                    rootWrap.bkConfirmRestoreName = ""
                                    blaze.restoreWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, modelData.fileName)
                                }
                            }

                            TactileButton {
                                text: "Delete"
                                variant: "danger"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy
                                implicitHeight: 30
                                onClicked: blaze.deleteWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, modelData.fileName)
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                ColumnLayout {
                    visible: rootWrap.bkItems.length === 0
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No backups saved for this world yet."
                        color: blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Click 'Create Backup' to snapshot this world before updating mods or testing changes."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
}
