import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: rootWrap
    color: blaze.themeBgPage

    signal requestBrowseDatapacks(string instanceId, string worldFolder)
    signal requestHostWorldInServer(string instanceId, string worldFolder)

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

    // Active Server Action Menu state
    property string srvActInstanceId: ""
    property string srvActName: ""
    property string srvActAddress: ""
    property bool srvActInstanceRunning: false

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
            var pt = anchorItem.mapToItem(ov, anchorItem.width - worldActionMenu.width, anchorItem.height + 6)
            var estH = 228
            worldActionMenu.x = Math.max(8, Math.min(ov.width - worldActionMenu.width - 8, pt.x))
            worldActionMenu.y = Math.max(8, Math.min(ov.height - estH - 8, pt.y))
        }
        worldActionMenu.open()
    }

    function openServerActionMenu(anchorItem, grp, s) {
        srvActInstanceId = s.instanceId || grp.instanceId || ""
        srvActName = s.name || s.address || "Server"
        srvActAddress = s.address || ""
        srvActInstanceRunning = Boolean(grp.running)

        var ov = Overlay.overlay
        if (ov && anchorItem) {
            var pt = anchorItem.mapToItem(ov, anchorItem.width - serverActionMenu.width, anchorItem.height + 6)
            var estH = 132
            serverActionMenu.x = Math.max(8, Math.min(ov.width - serverActionMenu.width - 8, pt.x))
            serverActionMenu.y = Math.max(8, Math.min(ov.height - estH - 8, pt.y))
        }
        serverActionMenu.open()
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

    function matchesServerFilter(group, srv) {
        var q = rootWrap.searchQuery.trim().toLowerCase()
        if (q.length === 0) return true
        if ((group.instanceName || "").toLowerCase().indexOf(q) >= 0) return true
        if (srv && (srv.name || "").toLowerCase().indexOf(q) >= 0) return true
        if (srv && (srv.address || "").toLowerCase().indexOf(q) >= 0) return true
        if (srv && (srv.motd || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    readonly property var quickPlayTotals: {
        var groups = blaze.worldGroups || []
        var wCount = 0
        var sCount = 0
        var instCount = 0
        for (var i = 0; i < groups.length; ++i) {
            var wc = groups[i].worlds ? groups[i].worlds.length : 0
            var sc = groups[i].servers ? groups[i].servers.length : 0
            if (wc > 0 || sc > 0) {
                instCount++
                wCount += wc
                sCount += sc
            }
        }
        return { worlds: wCount, servers: sCount, instances: instCount }
    }

    // =========================================================================
    // MAIN SCROLLABLE QUICK PLAY VIEW (Instance-Grouped Worlds & Servers)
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
            spacing: 20

            // Top Summary, Filter & Refresh Row
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: rootWrap.quickPlayTotals.worlds + (rootWrap.quickPlayTotals.worlds === 1 ? " world" : " worlds") +
                          "  |  " + rootWrap.quickPlayTotals.servers + (rootWrap.quickPlayTotals.servers === 1 ? " server" : " servers") +
                          " across " + rootWrap.quickPlayTotals.instances + (rootWrap.quickPlayTotals.instances === 1 ? " instance" : " instances")
                    color: "#7E869B"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                TextField {
                    id: searchBox
                    Layout.preferredWidth: 256
                    implicitHeight: 34
                    placeholderText: "Filter worlds, servers, or instances..."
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

            // Empty state when no instance has any worlds or servers yet
            Rectangle {
                visible: rootWrap.quickPlayTotals.instances === 0
                Layout.fillWidth: true
                implicitHeight: 112
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorderSubtle
                    border.width: 1
                }
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No worlds or saved servers yet"
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 13
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Create a singleplayer world or add a multiplayer server inside any Minecraft instance to quick-launch it here."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            // Collapsible Instance Groups (hides instances with 0 worlds and 0 servers)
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
                    readonly property int rawTotalCount: (grp.worlds ? grp.worlds.length : 0) + (grp.servers ? grp.servers.length : 0)
                    readonly property var filteredWorlds: {
                        var res = []
                        var list = grp.worlds || []
                        for (var i = 0; i < list.length; ++i) {
                            if (rootWrap.matchesFilter(grp, list[i])) res.push(list[i])
                        }
                        return res
                    }
                    readonly property var filteredServers: {
                        var res = []
                        var list = grp.servers || []
                        for (var i = 0; i < list.length; ++i) {
                            if (rootWrap.matchesServerFilter(grp, list[i])) res.push(list[i])
                        }
                        return res
                    }
                    readonly property int filteredTotalCount: filteredWorlds.length + filteredServers.length
                    readonly property bool groupVisible: {
                        if (rawTotalCount === 0) return false
                        var q = rootWrap.searchQuery.trim().toLowerCase()
                        if (q.length === 0) return true
                        if (instName.toLowerCase().indexOf(q) >= 0) return true
                        return filteredTotalCount > 0
                    }

                    visible: groupVisible
                    Layout.fillWidth: true
                    spacing: 12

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
                                        text: String(instGroupBlock.filteredTotalCount)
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

                    // Horizontal Quick Play Rows: Worlds + Servers from this Instance
                    ColumnLayout {
                        visible: !instGroupBlock.isCollapsed && instGroupBlock.filteredTotalCount > 0
                        Layout.fillWidth: true
                        spacing: 8

                        // Singleplayer Worlds
                        Repeater {
                            model: instGroupBlock.filteredWorlds

                            delegate: Item {
                                id: worldRowCard
                                property var w: modelData
                                Layout.fillWidth: true
                                implicitHeight: 74

                                HoverHandler { id: worldRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    color: blaze.themeBgFrame
                                    radius: blaze.themeRadiusCard

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: worldRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCard
                                        border.width: 1
                                        border.color: worldRowHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                        Behavior on border.color { ColorAnimation { duration: 100 } }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onDoubleClicked: {
                                        if (!blaze.isBusy && !instGroupBlock.isRunning) {
                                            blaze.playWorld(worldRowCard.w.instanceId, worldRowCard.w.folderName)
                                        }
                                    }
                                    onClicked: function(mouse) {
                                        if (mouse.button === Qt.RightButton) {
                                            rootWrap.openWorldActionMenu(worldDotsBtn, instGroupBlock.grp, worldRowCard.w)
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 14

                                    // Left: Square World Icon (52x52)
                                    Rectangle {
                                        Layout.preferredWidth: 52
                                        Layout.preferredHeight: 52
                                        Layout.alignment: Qt.AlignVCenter
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusSmall
                                            color: "#161A25"
                                            border.color: blaze.themeBorder
                                            border.width: 1
                                            clip: true

                                            Image {
                                                visible: Boolean(worldRowCard.w.hasIcon)
                                                anchors.fill: parent
                                                source: worldRowCard.w.hasIcon ? worldRowCard.w.iconUrl : ""
                                                sourceSize: Qt.size(96, 96)
                                                cache: false
                                                asynchronous: true
                                                smooth: false
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            Column {
                                                visible: !Boolean(worldRowCard.w.hasIcon)
                                                anchors.fill: parent
                                                Rectangle { width: parent.width; height: 15; color: "#52BA47" }
                                                Rectangle { width: parent.width; height: 3; color: "#3A8F32" }
                                                Rectangle { width: parent.width; height: parent.height - 18; color: "#6E4C32" }
                                            }
                                        }
                                    }

                                    // Middle: World Title + Compact Game Mode tag (never overlaps right side)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 100
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 4
                                        clip: true

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Text {
                                                text: worldRowCard.w.displayName || worldRowCard.w.folderName
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 13
                                                font.hintingPreference: Font.PreferFullHinting
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: Math.max(80, parent.width - 68)
                                            }

                                            Rectangle {
                                                Layout.alignment: Qt.AlignVCenter
                                                implicitWidth: wModeTag.implicitWidth + 10
                                                implicitHeight: 17
                                                radius: blaze.themeRadiusSmall
                                                color: blaze.themeBgInput
                                                border.color: rootWrap.modeColor(worldRowCard.w.gameMode)
                                                border.width: 1
                                                Text {
                                                    id: wModeTag
                                                    anchors.centerIn: parent
                                                    text: rootWrap.modeShortTag(worldRowCard.w.gameMode)
                                                    color: rootWrap.modeColor(worldRowCard.w.gameMode)
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 8
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            Item { Layout.fillWidth: true }
                                        }
                                    }

                                    // Right-middle: <Time Played> | Last Played
                                    Text {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.maximumWidth: 220
                                        text: {
                                            var pt = worldRowCard.w.playTime || ""
                                            var lp = worldRowCard.w.lastPlayed || "Unknown"
                                            return pt.length > 0 ? (pt + "  |  " + lp) : lp
                                        }
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    // Right: [ > Play ] + [ ... ]
                                    RowLayout {
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 8

                                        TactileButton {
                                            text: "Play"
                                            showPlayTriangle: true
                                            variant: "emerald"
                                            fontSize: 10
                                            implicitWidth: 96
                                            implicitHeight: 36
                                            enabledButton: !blaze.isBusy && !instGroupBlock.isRunning
                                            onClicked: blaze.playWorld(worldRowCard.w.instanceId, worldRowCard.w.folderName)
                                        }

                                        TactileButton {
                                            id: worldDotsBtn
                                            text: ""
                                            iconKind: "dots"
                                            variant: "ghost"
                                            implicitWidth: 36
                                            implicitHeight: 36
                                            onClicked: rootWrap.openWorldActionMenu(worldDotsBtn, instGroupBlock.grp, worldRowCard.w)
                                        }
                                    }
                                }
                            }
                        }

                        // Saved Multiplayer Servers from Instance (servers.dat)
                        Repeater {
                            model: instGroupBlock.filteredServers

                            delegate: Item {
                                id: srvRowCard
                                property var s: modelData
                                Layout.fillWidth: true
                                implicitHeight: 78

                                HoverHandler { id: srvRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    color: blaze.themeBgFrame
                                    radius: blaze.themeRadiusCard

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: srvRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCard
                                        border.width: 1
                                        border.color: srvRowHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                        Behavior on border.color { ColorAnimation { duration: 100 } }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onDoubleClicked: {
                                        if (!blaze.isBusy && !instGroupBlock.isRunning) {
                                            blaze.playMultiplayerServer(srvRowCard.s.instanceId, srvRowCard.s.address, srvRowCard.s.name)
                                        }
                                    }
                                    onClicked: function(mouse) {
                                        if (mouse.button === Qt.RightButton) {
                                            rootWrap.openServerActionMenu(srvDotsBtn, instGroupBlock.grp, srvRowCard.s)
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 14

                                    // Left: Square Server Icon (52x52) with local-server-style online border & corner status badge
                                    Item {
                                        id: srvIconBox
                                        Layout.preferredWidth: 52
                                        Layout.preferredHeight: 52
                                        Layout.alignment: Qt.AlignVCenter
                                        readonly property bool isOnline: Boolean(srvRowCard.s.online)
                                        readonly property color statusBorderColor: isOnline
                                                                                   ? (blaze.isModernTheme ? "#1BD96A" : "#27B85A")
                                                                                   : blaze.themeBorder
                                        readonly property color statusHighlightColor: isOnline ? "#5CE083" : blaze.themeBorder
                                        readonly property color statusDotColor: isOnline
                                                                                ? (blaze.isModernTheme ? "#1BD96A" : "#28D46A")
                                                                                : "#090B10"

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: blaze.themeRadiusSmall
                                            color: blaze.themeBgFrame

                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusSmall
                                                color: "#141824"
                                                border.color: srvIconBox.statusBorderColor
                                                border.width: srvIconBox.isOnline ? 2 : 1
                                                clip: true
                                                Behavior on border.color { ColorAnimation { duration: 180 } }

                                                Rectangle {
                                                    visible: blaze.isVolcanicTheme && srvIconBox.isOnline
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    height: 2
                                                    color: srvIconBox.statusHighlightColor
                                                    opacity: 0.7
                                                    z: 2
                                                }

                                                Image {
                                                    visible: Boolean(srvRowCard.s.hasIcon)
                                                    anchors.fill: parent
                                                    anchors.margins: srvIconBox.isOnline ? 2 : 0
                                                    source: srvRowCard.s.hasIcon ? srvRowCard.s.iconUrl : ""
                                                    sourceSize: Qt.size(96, 96)
                                                    cache: false
                                                    asynchronous: true
                                                    smooth: false
                                                    fillMode: Image.PreserveAspectCrop
                                                }

                                                // Fallback crisp server rack icon when server has no icon
                                                Canvas {
                                                    visible: !Boolean(srvRowCard.s.hasIcon)
                                                    anchors.centerIn: parent
                                                    width: 26
                                                    height: 26
                                                    onPaint: {
                                                        var ctx = getContext("2d")
                                                        ctx.clearRect(0, 0, width, height)
                                                        ctx.strokeStyle = "#8C95AD"
                                                        ctx.fillStyle = "#8C95AD"
                                                        ctx.lineWidth = 1.6
                                                        ctx.strokeRect(3, 3, 20, 7)
                                                        ctx.strokeRect(3, 14, 20, 7)
                                                        ctx.fillRect(6, 5.5, 3, 2)
                                                        ctx.fillRect(6, 16.5, 3, 2)
                                                        ctx.fillRect(14, 5.5, 6, 2)
                                                        ctx.fillRect(14, 16.5, 6, 2)
                                                    }
                                                }
                                            }
                                        }

                                        // Top-right theme-matched status badge dot (matches ServersView local servers)
                                        Rectangle {
                                            z: 6
                                            width: blaze.isModernTheme ? 14 : 13
                                            height: blaze.isModernTheme ? 14 : 13
                                            radius: blaze.isModernTheme ? 7 : (blaze.isClassicTheme ? 3 : 0)
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.topMargin: -3
                                            anchors.rightMargin: -3
                                            color: blaze.themeBgCard

                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                radius: blaze.isModernTheme ? 5 : (blaze.isClassicTheme ? 2 : 0)
                                                color: srvIconBox.statusDotColor
                                                border.width: 1
                                                border.color: srvIconBox.isOnline
                                                              ? (blaze.isVolcanicTheme ? srvIconBox.statusBorderColor : "transparent")
                                                              : blaze.themeBorderStrong
                                                Behavior on color { ColorAnimation { duration: 180 } }

                                                Rectangle {
                                                    visible: blaze.isVolcanicTheme && srvIconBox.isOnline
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 1
                                                    height: 2
                                                    color: srvIconBox.statusHighlightColor
                                                }
                                            }
                                        }
                                    }

                                    // Middle: Server Name + Rich MOTD (no overlapping inline badge)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 120
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 2
                                        clip: true

                                        Text {
                                            Layout.fillWidth: true
                                            text: srvRowCard.s.name || srvRowCard.s.address
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 13
                                            font.hintingPreference: Font.PreferFullHinting
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            readonly property bool hasRichMotd: Boolean(srvRowCard.s.motdHtml && srvRowCard.s.motdHtml.length > 0)
                                            textFormat: hasRichMotd ? Text.RichText : Text.PlainText
                                            text: hasRichMotd
                                                  ? srvRowCard.s.motdHtml
                                                  : ((srvRowCard.s.motd && srvRowCard.s.motd.length > 0)
                                                     ? srvRowCard.s.motd
                                                     : (blaze.privacyMode ? "[Hidden Server]" : (srvRowCard.s.address || "")))
                                            color: blaze.themeTextMuted
                                            font.family: hasRichMotd ? blaze.monoFontFamily : blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            lineHeight: 1.2
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Right-middle: Live Player Count + Ping (top) & Play Time / Address (bottom)
                                    ColumnLayout {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.maximumWidth: 230
                                        spacing: 4

                                        RowLayout {
                                            visible: Boolean(srvRowCard.s.online) && (Number(srvRowCard.s.playersOnline) >= 0 || Number(srvRowCard.s.pingMs) >= 0)
                                            Layout.alignment: Qt.AlignRight
                                            spacing: 6

                                            Rectangle {
                                                visible: Number(srvRowCard.s.playersOnline) >= 0
                                                implicitWidth: srvPlayersTxt.implicitWidth + 12
                                                implicitHeight: 20
                                                radius: blaze.themeRadiusSmall
                                                color: blaze.themeBgInput
                                                border.color: blaze.themeBorder
                                                border.width: 1
                                                Text {
                                                    id: srvPlayersTxt
                                                    anchors.centerIn: parent
                                                    text: {
                                                        var on = Number(srvRowCard.s.playersOnline)
                                                        var mx = Number(srvRowCard.s.playersMax)
                                                        return mx > 0 ? (on + " / " + mx) : (on + " online")
                                                    }
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            Rectangle {
                                                id: srvPingPill
                                                visible: Number(srvRowCard.s.pingMs) >= 0
                                                implicitWidth: srvPingTxt.implicitWidth + 12
                                                implicitHeight: 20
                                                radius: blaze.themeRadiusSmall
                                                readonly property int pms: Number(srvRowCard.s.pingMs)
                                                color: pms < 100 ? "#10281B" : (pms < 220 ? "#291E10" : "#2B1317")
                                                border.color: pms < 100 ? "#2D8A56" : (pms < 220 ? "#B87A2A" : "#8A333D")
                                                border.width: 1
                                                Text {
                                                    id: srvPingTxt
                                                    anchors.centerIn: parent
                                                    text: srvPingPill.pms + " ms"
                                                    color: srvPingPill.pms < 100 ? "#6CF5A8" : (srvPingPill.pms < 220 ? "#FFCA63" : "#FF8A94")
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.alignment: Qt.AlignRight
                                            Layout.maximumWidth: 230
                                            horizontalAlignment: Text.AlignRight
                                            text: {
                                                var pt = srvRowCard.s.playTime || ""
                                                var lp = srvRowCard.s.lastPlayed || ""
                                                if (pt.length > 0 && lp.length > 0) return pt + "  |  " + lp
                                                if (lp.length > 0) return lp
                                                if (srvRowCard.s.motd && srvRowCard.s.motd.length > 0) return blaze.privacyMode ? "[Hidden Server]" : (srvRowCard.s.address || "")
                                                return "Not played yet"
                                            }
                                            color: blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Right: [ > Play ] + [ ... ]
                                    RowLayout {
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 8

                                        TactileButton {
                                            text: "Play"
                                            showPlayTriangle: true
                                            variant: "emerald"
                                            fontSize: 10
                                            implicitWidth: 96
                                            implicitHeight: 36
                                            enabledButton: !blaze.isBusy && !instGroupBlock.isRunning
                                            onClicked: blaze.playMultiplayerServer(srvRowCard.s.instanceId, srvRowCard.s.address, srvRowCard.s.name)
                                        }

                                        TactileButton {
                                            id: srvDotsBtn
                                            text: ""
                                            iconKind: "dots"
                                            variant: "ghost"
                                            implicitWidth: 36
                                            implicitHeight: 36
                                            onClicked: rootWrap.openServerActionMenu(srvDotsBtn, instGroupBlock.grp, srvRowCard.s)
                                        }
                                    }
                                }
                            }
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
                label: "Host in a Server"
                accentItem: true
                onTriggered: {
                    worldActionMenu.close()
                    rootWrap.requestHostWorldInServer(rootWrap.actInstanceId, rootWrap.actWorldFolder)
                }
            }

            WorldMenuRow {
                label: "Backup and Restore"
                onTriggered: {
                    worldActionMenu.close()
                    rootWrap.openWorldBackups(rootWrap.actInstanceId, rootWrap.actInstanceName, rootWrap.actWorldFolder, rootWrap.actWorldDisplay, rootWrap.actInstanceRunning)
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
                label: "Export World"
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

    // Server Row Action Popup (Copy Address, Open Instance Folder)
    Popup {
        id: serverActionMenu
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
                text: rootWrap.srvActName
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder; Layout.bottomMargin: 2 }

            WorldMenuRow {
                label: "Copy Server Address"
                onTriggered: {
                    serverActionMenu.close()
                    blaze.copyToClipboard(rootWrap.srvActAddress)
                }
            }

            WorldMenuRow {
                label: "Open Instance Folder"
                onTriggered: {
                    serverActionMenu.close()
                    blaze.openInstanceFolder(rootWrap.srvActInstanceId)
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
