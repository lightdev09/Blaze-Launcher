import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)

    // Two-level navigation inheriting HomeDashboardView -> HomeView -> InstanceContentBrowserView
    property bool viewingServerDetail: false
    property bool browsingServerHub: false
    property string activePane: "console" // "console", "content", "files", "logs", "snapshots"
    property bool confirmingHeroDelete: false
    property string contentSearch: ""
    property var pendingPortForwardAction: null

    // Bulk selection state for Plugins / Mods tab (matching HomeView.qml)
    property bool contentSelectionMode: false
    property var contentSelectedMap: ({})
    property int contentSelectedCount: 0
    property int contentSelectedUpdatableCount: 0
    property bool confirmingBulkRemove: false

    // In-App Modrinth Server Hub Browser state
    property string hubQuery: ""
    property string hubSort: "downloads"
    property int hubPage: 1
    property bool hubFilterVersion: true

    // Server Files tab state (matching HomeView.qml Files tab)
    property string filesCurrentDir: ""
    property string filesSearchQuery: ""
    property var serverFilesList: []
    property string editingFileRelPath: ""
    property bool creatingFolderInline: false

    // Server Logs tab state (matching HomeView.qml Logs tab)
    property var serverLogFilesList: []
    property var serverLogFileNames: []
    property string selectedLogFile: ""
    property var selectedLogLines: []
    property string logSearchText: ""

    function openCreateFromInstance(instanceId, worldFolder) {
        createSrvModal.openFromInstance(instanceId || "", worldFolder || "")
    }

    function openServerDetail(serverId) {
        confirmingHeroDelete = false
        browsingServerHub = false
        exitContentSelectionMode()
        blaze.selectServer(serverId)
        viewingServerDetail = true
        activePane = "console"
        editingFileRelPath = ""
        filesCurrentDir = ""
        filesSearchQuery = ""
        refreshFilesTab()
        refreshLogsTab()
        blaze.refreshServerSnapshots()
    }

    function openServerHubBrowser() {
        hubQuery = ""
        hubSort = "downloads"
        hubPage = 1
        hubFilterVersion = true
        hubSearchInput.text = ""
        hubSortCombo.currentIndex = 0
        browsingServerHub = true
        blaze.searchServerHub("", hubSort, 1, hubFilterVersion)
    }

    function refreshFilesTab() {
        if (!blaze.selectedServerConfig || !blaze.selectedServerConfig.id) {
            serverFilesList = []
            return
        }
        serverFilesList = blaze.listServerFiles(filesCurrentDir)
    }

    function filteredFilesList() {
        var list = serverFilesList || []
        var q = filesSearchQuery.trim().toLowerCase()
        if (!q.length) return list
        var out = []
        for (var i = 0; i < list.length; ++i) {
            if (String(list[i].name || "").toLowerCase().indexOf(q) >= 0) out.push(list[i])
        }
        return out
    }

    function navigateFilesUp() {
        if (!filesCurrentDir.length) return
        var idx = filesCurrentDir.lastIndexOf("/")
        filesCurrentDir = idx >= 0 ? filesCurrentDir.slice(0, idx) : ""
        editingFileRelPath = ""
        filesSearchQuery = ""
        refreshFilesTab()
    }

    function openServerFile(item) {
        if (item.isDir) {
            filesCurrentDir = item.relPath
            editingFileRelPath = ""
            filesSearchQuery = ""
            refreshFilesTab()
        } else if (item.isText) {
            editingFileRelPath = item.relPath
            fileEditorArea.text = blaze.readServerTextFile(item.relPath)
        } else {
            blaze.openServerPathInOs(item.relPath)
        }
    }

    function selectLogFileByName(fname) {
        selectedLogFile = fname || ""
        if (!selectedLogFile.length) {
            selectedLogLines = []
            return
        }
        var raw = blaze.readServerLogFile(selectedLogFile) || ""
        selectedLogLines = raw.length > 0 ? raw.split(/\r?\n/) : []
    }

    function refreshLogsTab() {
        if (!blaze.selectedServerConfig || !blaze.selectedServerConfig.id) {
            serverLogFilesList = []
            serverLogFileNames = []
            selectedLogFile = ""
            selectedLogLines = []
            return
        }
        var list = blaze.listServerLogFiles()
        serverLogFilesList = list
        var names = []
        for (var i = 0; i < list.length; ++i) names.push(list[i].name)
        serverLogFileNames = names
        if (names.length > 0) {
            if (names.indexOf(selectedLogFile) < 0) selectedLogFile = names[0]
            selectLogFileByName(selectedLogFile)
        } else {
            selectedLogFile = ""
            selectedLogLines = []
        }
    }

    function filteredLogLinesList() {
        var arr = selectedLogLines || []
        var q = logSearchText.trim().toLowerCase()
        if (!q.length) return arr
        var out = []
        for (var i = 0; i < arr.length; ++i) {
            if (arr[i].toLowerCase().indexOf(q) >= 0) out.push(arr[i])
        }
        return out
    }

    function formatDownloads(n) {
        var v = Number(n || 0)
        if (v >= 1000000) return (v / 1000000).toFixed(1) + "M"
        if (v >= 1000) return (v / 1000).toFixed(1) + "K"
        return String(v)
    }

    function platformAccent(plat) {
        var p = String(plat || "").toLowerCase()
        if (p === "fabric" || p === "quilt") return "#8BE9FD"
        if (p === "neoforge" || p === "forge") return "#FFB86C"
        if (p === "paper" || p === "purpur") return "#5AF094"
        return "#C8CEDE"
    }

    function filteredServerContent() {
        var list = blaze.serverContentItems || []
        var q = root.contentSearch.trim().toLowerCase()
        if (!q.length) return list
        var out = []
        for (var i = 0; i < list.length; ++i) {
            var it = list[i]
            if (String(it.projectTitle || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.author || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.displayName || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.fileName || "").toLowerCase().indexOf(q) >= 0) {
                out.push(it)
            }
        }
        return out
    }

    function serverContentHubType() {
        if (blaze.selectedServerConfig && blaze.selectedServerConfig.isPlugin) return "plugin"
        if (blaze.selectedServerConfig && blaze.selectedServerConfig.isModded) return "mod"
        return "datapack"
    }

    function serverUpdatableCount() {
        var list = blaze.serverContentItems || []
        var cnt = 0
        for (var i = 0; i < list.length; ++i) {
            var it = list[i]
            if (Boolean(it.hasUpdate) && !Boolean(it.pinned) && (it.projectId || "").length > 0) {
                ++cnt
            }
        }
        return cnt
    }

    function recomputeContentSelectionCounts() {
        var list = blaze.serverContentItems || []
        var validKeys = {}
        for (var i = 0; i < list.length; ++i) {
            validKeys[String(list[i].fileName || "")] = list[i]
        }
        var cleaned = {}
        var cnt = 0
        var updCnt = 0
        var keys = Object.keys(contentSelectedMap || {})
        for (var k = 0; k < keys.length; ++k) {
            var fn = keys[k]
            if (contentSelectedMap[fn] && validKeys[fn]) {
                cleaned[fn] = true
                ++cnt
                var row = validKeys[fn]
                if (Boolean(row.hasUpdate) && !Boolean(row.pinned) && (row.projectId || "").length > 0) {
                    ++updCnt
                }
            }
        }
        contentSelectedMap = cleaned
        contentSelectedCount = cnt
        contentSelectedUpdatableCount = updCnt
        if (cnt === 0) confirmingBulkRemove = false
    }

    function toggleContentSelected(fileName) {
        if (!fileName || !fileName.length) return
        var m = Object.assign({}, contentSelectedMap || {})
        if (m[fileName]) delete m[fileName]
        else m[fileName] = true
        contentSelectedMap = m
        confirmingBulkRemove = false
        recomputeContentSelectionCounts()
    }

    function clearContentSelection() {
        contentSelectedMap = ({})
        contentSelectedCount = 0
        contentSelectedUpdatableCount = 0
        confirmingBulkRemove = false
    }

    function exitContentSelectionMode() {
        clearContentSelection()
        contentSelectionMode = false
    }

    function toggleSelectAllContent() {
        var vis = filteredServerContent()
        if (vis.length === 0) return
        var allVisSelected = true
        for (var i = 0; i < vis.length; ++i) {
            if (!contentSelectedMap[vis[i].fileName]) {
                allVisSelected = false
                break
            }
        }
        var m = Object.assign({}, contentSelectedMap || {})
        if (allVisSelected) {
            for (var j = 0; j < vis.length; ++j) delete m[vis[j].fileName]
        } else {
            for (var j2 = 0; j2 < vis.length; ++j2) m[vis[j2].fileName] = true
        }
        contentSelectedMap = m
        confirmingBulkRemove = false
        recomputeContentSelectionCounts()
    }

    function allVisibleContentSelected() {
        var vis = filteredServerContent()
        if (vis.length === 0) return false
        for (var i = 0; i < vis.length; ++i) {
            if (!contentSelectedMap[vis[i].fileName]) return false
        }
        return true
    }

    function selectedContentFilesList() {
        var out = []
        var keys = Object.keys(contentSelectedMap || {})
        for (var i = 0; i < keys.length; ++i) {
            if (contentSelectedMap[keys[i]]) out.push(keys[i])
        }
        return out
    }

    function formatFileSize(bytes) {
        var b = Number(bytes || 0)
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB"
        if (b >= 1024) return Math.round(b / 1024) + " KB"
        return b + " B"
    }

    Connections {
        target: blaze
        function onServersChanged() {
            if (!blaze.selectedServerConfig || !blaze.selectedServerConfig.id) {
                root.viewingServerDetail = false
                root.browsingServerHub = false
                root.exitContentSelectionMode()
            }
        }
        function onServerContentChanged() {
            if (root.contentSelectionMode) {
                root.recomputeContentSelectionCounts()
            }
        }
    }

    FileDialog {
        id: serverJarPicker
        title: "Select Mod or Plugin JAR"
        nameFilters: ["JAR Files (*.jar)", "All Files (*)"]
        onAccepted: blaze.importServerContentFile(selectedFile)
    }

    FileDialog {
        id: quickServerIconPicker
        title: "Choose Server Icon (Auto-scaled to 64x64 PNG)"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp)", "All Files (*)"]
        onAccepted: blaze.setSelectedServerIcon(selectedFile)
    }

    component OreFieldBg: Rectangle {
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

    component OreCheck: CheckBox {
        id: chk
        indicator: Rectangle {
            implicitWidth: 20; implicitHeight: 20
            y: parent.height / 2 - height / 2
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: chk.checked ? blaze.accentColor : blaze.themeBgPopup
                border.color: chk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                border.width: 1
                Canvas {
                    visible: chk.checked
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
            text: chk.text
            color: blaze.themeTextSecondary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            leftPadding: chk.indicator.width + 8
            verticalAlignment: Text.AlignVCenter
        }
    }

    component SrvPackCheckBox: Rectangle {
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

    component OreSlider: Slider {
        id: osl
        background: Rectangle {
            x: osl.leftPadding
            y: osl.topPadding + osl.availableHeight / 2 - 5
            width: osl.availableWidth; height: 10; color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                radius: blaze.themeRadiusCard
                Rectangle { width: osl.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
            }
        }
        handle: Rectangle {
            x: osl.leftPadding + osl.visualPosition * (osl.availableWidth - width)
            y: osl.topPadding + osl.availableHeight / 2 - height / 2
            implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1
                radius: blaze.themeRadiusControl
            }
        }
    }

    // Exact SubTabPill inherited from HomeView.qml (Instance design pattern)
    component SubTabPill: Rectangle {
        id: stp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool activePill: root.activePane === tabId

        implicitWidth: stpRow.implicitWidth + 28
        implicitHeight: 38
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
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
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: stp.badgeCount >= 0
                    Layout.alignment: Qt.AlignVCenter
                    radius: blaze.isModernTheme ? 9 : blaze.themeRadiusSmall
                    color: stp.activePill ? blaze.accentColor : blaze.themeBadgeBg
                    border.width: blaze.isModernTheme ? 0 : 1
                    border.color: stp.activePill ? blaze.accentSoft : blaze.themeBorder
                    implicitWidth: Math.max(20, stpBadgeTxt.implicitWidth + 10)
                    implicitHeight: 18
                    Text {
                        id: stpBadgeTxt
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
                if (root.activePane === stp.tabId) return
                root.editingFileRelPath = ""
                if (root.activePane === "content") root.exitContentSelectionMode()
                if (stp.tabId === "content") {
                    blaze.refreshSelectedServerContent()
                    blaze.syncSelectedServerContent()
                }
                else if (stp.tabId === "files") root.refreshFilesTab()
                else if (stp.tabId === "logs") root.refreshLogsTab()
                else if (stp.tabId === "snapshots") blaze.setSnapshotTargetMode(true)
                root.activePane = stp.tabId
            }
        }
    }

    component MenuRowItem: Rectangle {
        id: mri
        property string label: ""
        property bool danger: false
        signal triggered()
        Layout.fillWidth: true
        implicitHeight: 34
        radius: blaze.themeRadiusControl
        color: mriMouse.containsMouse ? (mri.danger ? "#35171D" : blaze.themeBgCardHover) : "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            text: mri.label
            color: mri.danger ? "#FF7C88" : blaze.themeTextPrimary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
        }
        MouseArea {
            id: mriMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mri.triggered()
        }
    }

    // =========================================================================
    // VIEW 1: SERVER HOME VIEW (Inherits HomeDashboardView + Minecraft Server List Mockup)
    // =========================================================================
    Item {
        visible: !root.viewingServerDetail
        anchors.fill: parent

        // Empty State (0 servers)
        ColumnLayout {
            visible: (blaze.servers || []).length === 0
            anchors.centerIn: parent
            spacing: 14

            Text {
                text: "No Local Servers Yet"
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 20
                Layout.alignment: Qt.AlignHCenter
            }
            Text {
                text: "Spin up a Vanilla, Paper, Purpur, Fabric, Quilt, Forge, or NeoForge server\nin one click — or convert an existing client instance with automatic client-mod stripping."
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 13
                horizontalAlignment: Text.AlignHCenter
                Layout.alignment: Qt.AlignHCenter
            }
            TactileButton {
                Layout.alignment: Qt.AlignHCenter
                text: "+ Create Server"
                variant: "primary"
                fontSize: 11
                implicitHeight: 40
                implicitWidth: 184
                onClicked: createSrvModal.openBlank()
            }
        }

        // Server Home List (1+ servers)
        ScrollView {
            id: homeSrvScroll
            visible: (blaze.servers || []).length > 0
            anchors.fill: parent
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            ColumnLayout {
                width: Math.max(460, homeSrvScroll.availableWidth - 52)
                x: 26
                y: 20
                spacing: 18

                // Minimal top right "+ New Server" row matching HomeDashboardView.qml
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        text: "LOCAL SERVERS"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                    }
                    Rectangle {
                        implicitWidth: srvCntTxt.implicitWidth + 14; implicitHeight: 22; radius: 4
                        color: blaze.themeBadgeBg; border.color: blaze.themeBorder; border.width: 1
                        Text {
                            id: srvCntTxt; anchors.centerIn: parent
                            text: String((blaze.servers || []).length)
                            color: blaze.themeBadgeFg; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "New Server"
                        iconKind: "plus"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: createSrvModal.openBlank()
                    }
                }

                // Centered Minecraft-Server-List-Style Cards (Mockup #3)
                ColumnLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(820, parent.width)
                    spacing: 12

                    Repeater {
                        model: blaze.servers
                        delegate: Rectangle {
                            id: homeSrvCard
                            Layout.fillWidth: true
                            implicitHeight: 92
                            color: blaze.themeBgFrame
                            readonly property bool isRun: Boolean(modelData.running)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: cardMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                                border.color: cardMa.containsMouse ? blaze.accentColor : (homeSrvCard.isRun ? "#2B7A4B" : blaze.themeBorder)
                                border.width: 1
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 16

                                // 64x64 Server Icon (Minecraft Server List look)
                                Rectangle {
                                    width: 64; height: 64
                                    color: "#090B10"
                                    border.color: blaze.themeBorderStrong
                                    border.width: 1
                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        source: modelData.iconUrl || ""
                                        smooth: false
                                        fillMode: Image.PreserveAspectCrop
                                    }
                                }

                                // Name + Platform/Status + In-Game MOTD Preview
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 5

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: modelData.name || "Local Server"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 14
                                            elide: Text.ElideRight
                                        }
                                        Rectangle {
                                            implicitWidth: cardPlatTxt.implicitWidth + 12
                                            implicitHeight: 19
                                            radius: 3
                                            color: "#141824"
                                            border.color: root.platformAccent(modelData.platform)
                                            border.width: 1
                                            Text {
                                                id: cardPlatTxt
                                                anchors.centerIn: parent
                                                text: (modelData.platform || "Vanilla") + " " + (modelData.mcVersion || "")
                                                color: root.platformAccent(modelData.platform)
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                        Rectangle {
                                            visible: homeSrvCard.isRun
                                            implicitWidth: onlLbl.implicitWidth + 12; implicitHeight: 19; radius: 3
                                            color: "#11291A"; border.color: "#29D66B"; border.width: 1
                                            Text {
                                                id: onlLbl; anchors.centerIn: parent
                                                text: "ONLINE"
                                                color: "#5AF094"; font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: ":" + (modelData.port || 25565)
                                            color: blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    // In-game look 2-line formatted MOTD
                                    Text {
                                        Layout.fillWidth: true
                                        textFormat: Text.RichText
                                        text: serverSettingsModal.mcMotdToHtml(modelData.motd)
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }

                                // Right Arrow (->) matching Mockup #3
                                Rectangle {
                                    width: 36; height: 36; radius: blaze.themeRadiusControl
                                    color: cardMa.containsMouse ? blaze.accentTint : "transparent"
                                    border.color: cardMa.containsMouse ? blaze.accentColor : "transparent"
                                    border.width: 1
                                    Canvas {
                                        anchors.centerIn: parent
                                        width: 16; height: 14
                                        property color fg: cardMa.containsMouse ? blaze.accentBright : blaze.themeTextMuted
                                        onFgChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 2
                                            ctx.lineCap = "square"
                                            ctx.beginPath()
                                            ctx.moveTo(2, 7); ctx.lineTo(13, 7)
                                            ctx.moveTo(9, 3); ctx.lineTo(13, 7); ctx.lineTo(9, 11)
                                            ctx.stroke()
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: cardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openServerDetail(modelData.id)
                            }
                        }
                    }
                }

                Item { implicitHeight: 24 }
            }
        }
    }

    // =========================================================================
    // VIEW 2: SERVER DETAIL VIEW (Inherits HomeView.qml + Mockup #2)
    // =========================================================================
    ColumnLayout {
        visible: root.viewingServerDetail && !root.browsingServerHub && Boolean(blaze.selectedServerConfig.id)
        anchors.fill: parent
        anchors.margins: 20
        spacing: 14

        // Hero Header Card (Mockup #2 + HomeView.qml OreUI style)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 28
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorder
                border.width: 1
            }

            ColumnLayout {
                id: heroCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    // Back Button (<-)
                    TactileButton {
                        Layout.alignment: Qt.AlignTop
                        text: ""
                        iconKind: "arrow_left"
                        variant: "ghost"
                        implicitWidth: 38
                        implicitHeight: 38
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "Back to Local Servers"
                        onClicked: root.viewingServerDetail = false
                    }

                    // 64x64 Server Icon with Theme-Adaptive Status Frame & Top-Right Status Indicator
                    // (Black=Offline, Yellow=Starting, Green=Running — voxel-beveled in Volcanic, flat in Classic, rounded in Modern)
                    Item {
                        id: heroIconBox
                        Layout.alignment: Qt.AlignVCenter
                        width: 72; height: 72

                        readonly property bool isOnline: blaze.serverRunning && Boolean(blaze.serverTelemetry.ready)
                        readonly property bool isStarting: blaze.serverBusy || (blaze.serverRunning && !Boolean(blaze.serverTelemetry.ready))
                        readonly property color statusBorderColor: isOnline
                                                                   ? (blaze.isModernTheme ? "#1BD96A" : "#27B85A")
                                                                   : (isStarting
                                                                      ? (blaze.isModernTheme ? "#F5B73B" : "#C8942A")
                                                                      : (icoMa.containsMouse ? blaze.accentSoft : blaze.themeBorderStrong))
                        readonly property color statusHighlightColor: isOnline
                                                                      ? "#5CE083"
                                                                      : (isStarting ? "#FFCA63" : blaze.themeBorder)
                        readonly property color statusDotColor: isOnline
                                                                ? (blaze.isModernTheme ? "#1BD96A" : "#28D46A")
                                                                : (isStarting ? "#F2B840" : "#090B10")
                        readonly property string statusTip: isOnline ? "Status: Running" : (isStarting ? "Status: Starting..." : "Status: Offline")

                        // Outer OreUI / theme frame
                        Rectangle {
                            anchors.fill: parent
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgFrame

                            // Status-tinted bevel shell
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgPopup
                                border.color: heroIconBox.statusBorderColor
                                border.width: (heroIconBox.isOnline || heroIconBox.isStarting) ? 2 : 1
                                clip: true
                                Behavior on border.color { ColorAnimation { duration: 180 } }

                                // Volcanic OreUI top-edge specular bevel strip when active
                                Rectangle {
                                    visible: blaze.isVolcanicTheme && (heroIconBox.isOnline || heroIconBox.isStarting)
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    height: 2
                                    color: heroIconBox.statusHighlightColor
                                    opacity: 0.7
                                    z: 2
                                }

                                // Inner crisp dark gutter + 64x64 server icon
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    radius: blaze.isModernTheme ? Math.max(2, blaze.themeRadiusCard - 3) : 0
                                    color: blaze.themeBgInput
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: blaze.selectedServerConfig.iconUrl || ""
                                        smooth: false
                                        fillMode: Image.PreserveAspectCrop
                                    }
                                }
                            }
                        }

                        // Top-right theme-matched status indicator (voxel square in Volcanic, crisp square in Classic, circle in Modern)
                        Rectangle {
                            id: statusDotFrame
                            z: 6
                            width: blaze.isModernTheme ? 16 : 15
                            height: blaze.isModernTheme ? 16 : 15
                            radius: blaze.isModernTheme ? 8 : (blaze.isClassicTheme ? 3 : 0)
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: -4
                            anchors.rightMargin: -4
                            color: blaze.themeBgCard

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                radius: blaze.isModernTheme ? 6 : (blaze.isClassicTheme ? 2 : 0)
                                color: heroIconBox.statusDotColor
                                border.width: 1
                                border.color: (heroIconBox.isOnline || heroIconBox.isStarting)
                                              ? (blaze.isVolcanicTheme ? heroIconBox.statusBorderColor : "transparent")
                                              : blaze.themeBorderStrong
                                Behavior on color { ColorAnimation { duration: 180 } }

                                // Subtle Volcanic top highlight pixel on active indicator
                                Rectangle {
                                    visible: blaze.isVolcanicTheme && (heroIconBox.isOnline || heroIconBox.isStarting)
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 1
                                    height: 2
                                    color: heroIconBox.statusHighlightColor
                                }
                            }
                        }

                        MouseArea {
                            id: icoMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: quickServerIconPicker.open()
                        }
                        ToolTip.visible: icoMa.containsMouse
                        ToolTip.delay: 250
                        ToolTip.text: heroIconBox.statusTip + "  |  Click to change server-icon.png (64x64)"
                    }

                    // Server Name + In-Game MOTD + Address [copy icon]
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: blaze.selectedServerConfig.name || "Local Server"
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 18
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                implicitWidth: detPlatTxt.implicitWidth + 12; implicitHeight: 20; radius: 4
                                color: "#141824"; border.color: root.platformAccent(blaze.selectedServerConfig.platform); border.width: 1
                                Text {
                                    id: detPlatTxt; anchors.centerIn: parent
                                    text: (blaze.selectedServerConfig.platform || "") + " " + (blaze.selectedServerConfig.mcVersion || "")
                                    color: root.platformAccent(blaze.selectedServerConfig.platform)
                                    font.family: blaze.monoFontFamily; font.pixelSize: 10; font.weight: Font.Bold
                                }
                            }
                            Rectangle {
                                visible: Boolean(blaze.selectedServerConfig.sourceInstanceName)
                                implicitWidth: lnkTxt.implicitWidth + 12; implicitHeight: 20; radius: 4
                                color: "#15251C"; border.color: "#2E8B57"; border.width: 1
                                Text {
                                    id: lnkTxt; anchors.centerIn: parent
                                    text: "Linked: " + (blaze.selectedServerConfig.sourceInstanceName || "")
                                    color: "#6CF5A8"; font.family: blaze.uiFontFamily; font.pixelSize: 10
                                }
                            }
                        }

                        // In-Game Look MOTD directly under Server Name (Mockup #2)
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.RichText
                            text: serverSettingsModal.mcMotdToHtml(blaze.selectedServerConfig.motd)
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        // Address + Copy Icon Button + Playit.gg / Port Forwarding / LAN / Tailscale Share Controls
                        RowLayout {
                            id: addrRow
                            spacing: 8
                            readonly property string netMode: blaze.selectedServerConfig.networkMode || "localhost"
                            readonly property bool isPlayitServer: netMode === "playit"
                            readonly property bool isPortForwardServer: netMode === "port_forward"
                            readonly property bool isLocalhostServer: !isPlayitServer && !isPortForwardServer
                            readonly property int srvPort: Number(blaze.selectedServerConfig.port || 25565)
                            readonly property var netInfo: blaze.serverNetworkInfo || ({})
                            readonly property string lanIpStr: String(netInfo.lanIp || "")
                            readonly property string tailscaleIpStr: String(netInfo.tailscaleIp || "")
                            readonly property string publicIpStr: String(netInfo.publicIp || "")
                            readonly property bool pfForThisServer: String(netInfo.portForwardServerId || "") === (blaze.selectedServerConfig.id || "")
                            readonly property bool pfMappingHere: isPortForwardServer && pfForThisServer && (netInfo.portForwardState === "mapping")
                            readonly property bool pfMappedHere: isPortForwardServer && pfForThisServer && (netInfo.portForwardState === "mapped") && publicIpStr.length > 0
                            readonly property bool pfCgnatHere: isPortForwardServer && pfForThisServer && (netInfo.portForwardState === "cgnat")
                            readonly property bool tunnelForThisServer: blaze.serverTunnelServerId === (blaze.selectedServerConfig.id || "")
                            readonly property bool tunnelOnlineHere: tunnelForThisServer && blaze.serverTunnelState === "online" && blaze.serverTunnelAddress.length > 0
                            readonly property bool tunnelBusyHere: tunnelForThisServer && (blaze.serverTunnelState === "downloading" || blaze.serverTunnelState === "configuring" || blaze.serverTunnelState === "connecting")
                            readonly property bool tunnelClaimingHere: tunnelForThisServer && blaze.serverTunnelState === "claiming"
                            readonly property bool tunnelLimitHere: tunnelForThisServer && blaze.serverTunnelState === "limit_reached"
                            readonly property string playitDisplayAddress: blaze.privacyMode
                                                                           ? "[Hidden Tunnel]"
                                                                           : ((tunnelForThisServer && blaze.serverTunnelAddress.length > 0)
                                                                              ? blaze.serverTunnelAddress
                                                                              : (blaze.selectedServerConfig.playitPublicAddress || ""))

                            // Localhost Mode: localhost:<port> + LAN + optional Tailscale + [i]
                            RowLayout {
                                visible: addrRow.isLocalhostServer && !addrRow.tunnelOnlineHere
                                spacing: 6

                                Text {
                                    text: "localhost:" + addrRow.srvPort
                                    color: blaze.serverRunning ? "#5AF094" : blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: copyAddrMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                    border.color: copyAddrMa.containsMouse ? blaze.accentSoft : blaze.themeBorder
                                    border.width: 1
                                    Canvas {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        property color fg: copyAddrMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted
                                        onFgChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 1.3
                                            ctx.strokeRect(4, 1.5, 6.5, 7)
                                            ctx.strokeRect(1.5, 4, 6.5, 7)
                                        }
                                    }
                                    MouseArea {
                                        id: copyAddrMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.copyToClipboard("localhost:" + addrRow.srvPort)
                                    }
                                    ToolTip.visible: copyAddrMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "Copy local address"
                                }

                                Rectangle {
                                    visible: addrRow.lanIpStr.length > 0
                                    width: 1; height: 14; color: blaze.themeBorder
                                }
                                Rectangle {
                                    visible: addrRow.lanIpStr.length > 0
                                    implicitWidth: lanBadgeTxt.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: blaze.themeRadiusSmall
                                    color: blaze.themeBgPopup
                                    border.color: blaze.themeBorderStrong
                                    border.width: 1
                                    Text {
                                        id: lanBadgeTxt
                                        anchors.centerIn: parent
                                        text: "LAN"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }
                                Text {
                                    visible: addrRow.lanIpStr.length > 0
                                    text: addrRow.lanIpStr + ":" + addrRow.srvPort
                                    color: blaze.themeTextSecondary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    visible: addrRow.lanIpStr.length > 0
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: copyLanMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                    border.color: copyLanMa.containsMouse ? blaze.accentSoft : blaze.themeBorder
                                    border.width: 1
                                    Canvas {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        property color fg: copyLanMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted
                                        onFgChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 1.3
                                            ctx.strokeRect(4, 1.5, 6.5, 7)
                                            ctx.strokeRect(1.5, 4, 6.5, 7)
                                        }
                                    }
                                    MouseArea {
                                        id: copyLanMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.copyToClipboard(addrRow.lanIpStr + ":" + addrRow.srvPort)
                                    }
                                    ToolTip.visible: copyLanMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "Copy LAN IPv4 address for same Wi-Fi friends"
                                }

                                Rectangle {
                                    visible: addrRow.tailscaleIpStr.length > 0
                                    width: 1; height: 14; color: blaze.themeBorder
                                }
                                Rectangle {
                                    visible: addrRow.tailscaleIpStr.length > 0
                                    implicitWidth: tsBadgeTxt.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: blaze.themeRadiusSmall
                                    color: "#142230"
                                    border.color: "#3B82C4"
                                    border.width: 1
                                    Text {
                                        id: tsBadgeTxt
                                        anchors.centerIn: parent
                                        text: "TAILSCALE"
                                        color: "#7AC2FF"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }
                                Text {
                                    visible: addrRow.tailscaleIpStr.length > 0
                                    text: addrRow.tailscaleIpStr + ":" + addrRow.srvPort
                                    color: "#7AC2FF"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    visible: addrRow.tailscaleIpStr.length > 0
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: copyTsMa.containsMouse ? "#1D3347" : "#142230"
                                    border.color: copyTsMa.containsMouse ? "#7AC2FF" : "#3B82C4"
                                    border.width: 1
                                    Canvas {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        property color fg: copyTsMa.containsMouse ? "#FFFFFF" : "#7AC2FF"
                                        onFgChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 1.3
                                            ctx.strokeRect(4, 1.5, 6.5, 7)
                                            ctx.strokeRect(1.5, 4, 6.5, 7)
                                        }
                                    }
                                    MouseArea {
                                        id: copyTsMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.copyToClipboard(addrRow.tailscaleIpStr + ":" + addrRow.srvPort)
                                    }
                                    ToolTip.visible: copyTsMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "Copy Tailscale mesh IPv4 address"
                                }

                                Rectangle {
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: locInfoMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                    border.color: locInfoMa.containsMouse ? blaze.accentSoft : blaze.themeBorderStrong
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent; text: "i"
                                        color: locInfoMa.containsMouse ? blaze.themeTextPrimary : blaze.accentSoft
                                        font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        id: locInfoMa
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: serverNetworkGuideModal.openForMode("localhost", false, addrRow.srvPort, "")
                                    }
                                    ToolTip.visible: locInfoMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "How Localhost & LAN mode works"
                                }
                            }

                            // Port Forwarding Mode: UPnP / NAT-PMP mapping status, Direct Public IP + Voice UDP badge + [i]
                            RowLayout {
                                visible: addrRow.isPortForwardServer && !addrRow.tunnelOnlineHere
                                spacing: 6

                                RowLayout {
                                    visible: addrRow.pfMappingHere
                                    spacing: 6
                                    BlazeSpinner { size: 14 }
                                    Text {
                                        text: addrRow.netInfo.portForwardStatus || "Mapping port via UPnP / NAT-PMP..."
                                        color: "#FFCA63"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                    }
                                }

                                RowLayout {
                                    visible: !addrRow.pfMappingHere
                                    spacing: 6

                                    Rectangle {
                                        implicitWidth: pfBadgeTxt.implicitWidth + 10
                                        implicitHeight: 20
                                        radius: blaze.themeRadiusSmall
                                        color: addrRow.pfMappedHere ? "#12291B" : (addrRow.pfCgnatHere ? "#2B2112" : blaze.themeBgPopup)
                                        border.color: addrRow.pfMappedHere ? "#27B85A" : (addrRow.pfCgnatHere ? "#C8942A" : blaze.themeBorderStrong)
                                        border.width: 1
                                        Text {
                                            id: pfBadgeTxt
                                            anchors.centerIn: parent
                                            text: addrRow.pfCgnatHere
                                                  ? "CGNAT DETECTED"
                                                  : (addrRow.pfMappedHere
                                                     ? ("DIRECT " + (addrRow.netInfo.portForwardMethod === "natpmp" ? "NAT-PMP" : "UPnP"))
                                                     : "PORT FORWARD")
                                            color: addrRow.pfMappedHere ? "#5CE083" : (addrRow.pfCgnatHere ? "#FFCA63" : blaze.themeTextMuted)
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 8
                                        }
                                    }

                                    // Never display raw IP in Port Forwarding mode — copy button only
                                    Rectangle {
                                        implicitWidth: copyPfRow.implicitWidth + 14
                                        height: 22
                                        radius: blaze.themeRadiusSmall
                                        color: addrRow.pfMappedHere
                                               ? (copyPfMa.containsMouse ? "#1B3A26" : "#12291B")
                                               : (copyPfMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput)
                                        border.color: addrRow.pfMappedHere
                                                      ? (copyPfMa.containsMouse ? "#5CE083" : "#27B85A")
                                                      : (copyPfMa.containsMouse ? blaze.accentSoft : blaze.themeBorder)
                                        border.width: 1
                                        RowLayout {
                                            id: copyPfRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Canvas {
                                                width: 12; height: 12
                                                property color fg: addrRow.pfMappedHere
                                                                   ? (copyPfMa.containsMouse ? "#FFFFFF" : "#5CE083")
                                                                   : (copyPfMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                                                onFgChanged: requestPaint()
                                                onPaint: {
                                                    var ctx = getContext("2d")
                                                    ctx.clearRect(0, 0, width, height)
                                                    ctx.strokeStyle = fg
                                                    ctx.lineWidth = 1.3
                                                    ctx.strokeRect(4, 1.5, 6.5, 7)
                                                    ctx.strokeRect(1.5, 4, 6.5, 7)
                                                }
                                            }
                                            Text {
                                                text: "Copy Address"
                                                color: addrRow.pfMappedHere
                                                       ? (copyPfMa.containsMouse ? "#FFFFFF" : "#5CE083")
                                                       : (copyPfMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                                font.weight: addrRow.pfMappedHere ? Font.Bold : Font.Normal
                                            }
                                        }
                                        MouseArea {
                                            id: copyPfMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                var copyVal = (addrRow.pfMappedHere && addrRow.publicIpStr.length > 0)
                                                              ? (addrRow.publicIpStr + ":" + addrRow.srvPort)
                                                              : (addrRow.lanIpStr.length > 0
                                                                 ? (addrRow.lanIpStr + ":" + addrRow.srvPort)
                                                                 : ("localhost:" + addrRow.srvPort))
                                                blaze.copyToClipboard(copyVal)
                                            }
                                        }
                                        ToolTip.visible: copyPfMa.containsMouse
                                        ToolTip.delay: 250
                                        ToolTip.text: addrRow.pfMappedHere ? "Copy hidden public IP address to clipboard" : "Copy hidden IP address to clipboard"
                                    }

                                    Rectangle {
                                        visible: addrRow.pfMappedHere && Boolean(addrRow.netInfo.voiceUdpMapped)
                                        implicitWidth: vcUdpTxt.implicitWidth + 10
                                        implicitHeight: 20
                                        radius: blaze.themeRadiusSmall
                                        color: "#12291B"
                                        border.color: "#27B85A"
                                        border.width: 1
                                        Text {
                                            id: vcUdpTxt
                                            anchors.centerIn: parent
                                            text: "+ VOICE UDP " + (addrRow.netInfo.voiceUdpPort || 24454)
                                            color: "#5CE083"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 8
                                        }
                                    }

                                    Rectangle {
                                        width: 24; height: 22; radius: blaze.themeRadiusSmall
                                        color: pfInfoMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                        border.color: pfInfoMa.containsMouse ? blaze.accentSoft : blaze.themeBorderStrong
                                        border.width: 1
                                        Text {
                                            anchors.centerIn: parent; text: "i"
                                            color: pfInfoMa.containsMouse ? blaze.themeTextPrimary : blaze.accentSoft
                                            font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                        }
                                        MouseArea {
                                            id: pfInfoMa
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: serverNetworkGuideModal.openForMode("port_forward", false, addrRow.srvPort, "")
                                        }
                                        ToolTip.visible: pfInfoMa.containsMouse
                                        ToolTip.delay: 250
                                        ToolTip.text: "How Direct Port Forwarding works"
                                    }
                                }
                            }

                            // Downloading / Configuring / Connecting
                            RowLayout {
                                visible: addrRow.tunnelBusyHere
                                spacing: 6
                                BlazeSpinner { size: 14 }
                                Text {
                                    text: blaze.serverTunnelStatus || "Connecting playit.gg..."
                                    color: "#FFCA63"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                                TactileButton {
                                    text: "Cancel"
                                    variant: "ghost"
                                    fontSize: 9
                                    implicitHeight: 24
                                    onClicked: blaze.stopPlayitTunnel()
                                }
                            }

                            // Claiming badge (full guided prompt appears directly below)
                            Rectangle {
                                visible: addrRow.tunnelClaimingHere
                                implicitWidth: claimPillTxt.implicitWidth + 12
                                implicitHeight: 22
                                radius: blaze.themeRadiusSmall
                                color: "#2B2112"
                                border.color: "#C8942A"
                                border.width: 1
                                Text {
                                    id: claimPillTxt
                                    anchors.centerIn: parent
                                    text: "PLAYIT.GG CLAIM REQUIRED"
                                    color: "#FFCA63"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                            }

                            // Tunnel Limit Reached badge (guided picker appears directly below)
                            Rectangle {
                                visible: addrRow.tunnelLimitHere
                                implicitWidth: limitPillTxt.implicitWidth + 12
                                implicitHeight: 22
                                radius: blaze.themeRadiusSmall
                                color: "#2B2112"
                                border.color: "#C8942A"
                                border.width: 1
                                Text {
                                    id: limitPillTxt
                                    anchors.centerIn: parent
                                    text: "PLAYIT.GG TUNNEL LIMIT REACHED"
                                    color: "#FFCA63"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                            }

                            // Playit.gg public shareable address (always shown for playit servers, online or offline) + Copy + [i]
                            RowLayout {
                                visible: (addrRow.isPlayitServer && !addrRow.tunnelBusyHere && !addrRow.tunnelClaimingHere && !addrRow.tunnelLimitHere) || addrRow.tunnelOnlineHere
                                spacing: 6

                                Rectangle {
                                    implicitWidth: pubBadgeTxt.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: blaze.themeRadiusSmall
                                    color: addrRow.tunnelOnlineHere ? "#12291B" : blaze.themeBgPopup
                                    border.color: addrRow.tunnelOnlineHere ? "#27B85A" : blaze.themeBorderStrong
                                    border.width: 1
                                    Text {
                                        id: pubBadgeTxt
                                        anchors.centerIn: parent
                                        text: addrRow.playitDisplayAddress.length > 0 ? "PUBLIC" : "PLAYIT.GG"
                                        color: addrRow.tunnelOnlineHere ? "#5CE083" : blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }

                                Text {
                                    text: addrRow.playitDisplayAddress.length > 0
                                          ? addrRow.playitDisplayAddress
                                          : "Start server to assign playit.gg address"
                                    color: addrRow.tunnelOnlineHere
                                           ? "#5CE083"
                                           : (addrRow.playitDisplayAddress.length > 0 ? blaze.themeTextSecondary : blaze.themeTextMuted)
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    font.weight: addrRow.playitDisplayAddress.length > 0 ? Font.Bold : Font.Normal
                                }

                                Rectangle {
                                    visible: addrRow.playitDisplayAddress.length > 0
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: addrRow.tunnelOnlineHere
                                           ? (copyPubMa.containsMouse ? "#1B3A26" : "#12291B")
                                           : (copyPubMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput)
                                    border.color: addrRow.tunnelOnlineHere
                                                  ? (copyPubMa.containsMouse ? "#5CE083" : "#27B85A")
                                                  : (copyPubMa.containsMouse ? blaze.accentSoft : blaze.themeBorder)
                                    border.width: 1
                                    Canvas {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        property color fg: addrRow.tunnelOnlineHere
                                                           ? (copyPubMa.containsMouse ? "#FFFFFF" : "#5CE083")
                                                           : (copyPubMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                                        onFgChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 1.3
                                            ctx.strokeRect(4, 1.5, 6.5, 7)
                                            ctx.strokeRect(1.5, 4, 6.5, 7)
                                        }
                                    }
                                    MouseArea {
                                        id: copyPubMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.copyToClipboard(addrRow.playitDisplayAddress)
                                    }
                                    ToolTip.visible: copyPubMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "Copy public address to share with friends"
                                }

                                // [i] Info button to reopen the full playit.gg explanation modal
                                Rectangle {
                                    width: 24; height: 22; radius: blaze.themeRadiusSmall
                                    color: pubInfoMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                    border.color: pubInfoMa.containsMouse ? blaze.accentSoft : blaze.themeBorderStrong
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: "i"
                                        color: pubInfoMa.containsMouse ? blaze.themeTextPrimary : blaze.accentSoft
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        id: pubInfoMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: serverNetworkGuideModal.openForMode("playit", false, blaze.selectedServerConfig.port || 25565, addrRow.playitDisplayAddress)
                                    }
                                    ToolTip.visible: pubInfoMa.containsMouse
                                    ToolTip.delay: 250
                                    ToolTip.text: "How playit.gg tunnel works, limits & troubleshooting"
                                }
                            }
                        }
                    }

                    // Right: Single-line [ Play/Stop ] [ Settings ] [ ... ]
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        TactileButton {
                            visible: !blaze.serverRunning && !blaze.serverBusy
                            text: "Start Server"
                            showPlayTriangle: true
                            variant: "emerald"
                            fontSize: 11
                            implicitHeight: 38
                            implicitWidth: 146
                            onClicked: blaze.startSelectedServer()
                        }

                        TactileButton {
                            visible: blaze.serverRunning
                            text: "Stop & Save"
                            variant: "danger"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: blaze.stopServerGracefully()
                        }

                        TactileButton {
                            visible: blaze.serverRunning || blaze.serverBusy
                            text: blaze.serverBusy ? "Cancel" : "Kill"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: blaze.killServer()
                        }

                        TactileButton {
                            text: "Settings"
                            iconKind: "gear"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: serverSettingsModal.openSection("general")
                        }

                        Item {
                            implicitWidth: 38; implicitHeight: 38
                            TactileButton {
                                id: srvDotsBtn
                                anchors.fill: parent
                                text: ""
                                iconKind: "dots"
                                variant: "ghost"
                                implicitHeight: 38
                                onClicked: {
                                    root.confirmingHeroDelete = false
                                    srvMorePopup.open()
                                }
                            }
                            Popup {
                                id: srvMorePopup
                                x: srvDotsBtn.width - width
                                y: srvDotsBtn.height + 4
                                width: 244
                                padding: 6
                                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                background: Rectangle {
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: blaze.themeBgPopup
                                        border.color: blaze.themeBorderStrong; border.width: 1
                                    }
                                }
                                contentItem: Item {
                                    implicitWidth: 232
                                    implicitHeight: moreMenuCol.implicitHeight
                                    ColumnLayout {
                                        id: moreMenuCol
                                        anchors.fill: parent
                                        spacing: 2

                                        MenuRowItem {
                                            label: "Players..."
                                            onTriggered: { srvMorePopup.close(); serverSettingsModal.openSection("players") }
                                        }
                                        MenuRowItem {
                                            label: "Whitelists..."
                                            onTriggered: { srvMorePopup.close(); serverSettingsModal.openSection("whitelists") }
                                        }
                                        MenuRowItem {
                                            label: "Open Server Folder"
                                            onTriggered: { srvMorePopup.close(); blaze.openServerSubfolder("") }
                                        }
                                        MenuRowItem {
                                            visible: Boolean(blaze.selectedServerConfig.sourceInstanceId)
                                            label: "Sync from Linked Instance..."
                                            onTriggered: {
                                                srvMorePopup.close()
                                                if (!blaze.serverRunning && !blaze.serverBusy) createSrvModal.openForSync()
                                            }
                                        }
                                        MenuRowItem {
                                            label: "Change Server Icon..."
                                            onTriggered: { srvMorePopup.close(); quickServerIconPicker.open() }
                                        }
                                        MenuRowItem {
                                            readonly property bool playitRunningHere: blaze.serverTunnelServerId === (blaze.selectedServerConfig.id || "") &&
                                                                                      blaze.serverTunnelState !== "offline" &&
                                                                                      blaze.serverTunnelState !== "error" &&
                                                                                      blaze.serverTunnelState !== "limit_reached"
                                            visible: (blaze.selectedServerConfig.networkMode || "localhost") === "playit"
                                            label: playitRunningHere ? "Stop playit.gg Agent" : "Start playit.gg Agent"
                                            onTriggered: {
                                                var runningNow = playitRunningHere
                                                srvMorePopup.close()
                                                if (runningNow) blaze.stopPlayitTunnel()
                                                else blaze.startPlayitTunnel()
                                            }
                                        }
                                        Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }
                                        MenuRowItem {
                                            visible: !root.confirmingHeroDelete
                                            label: "Delete Server"
                                            danger: true
                                            onTriggered: {
                                                if (!blaze.serverRunning && !blaze.serverBusy) root.confirmingHeroDelete = true
                                            }
                                        }
                                        RowLayout {
                                            visible: root.confirmingHeroDelete
                                            Layout.fillWidth: true; spacing: 6
                                            TactileButton {
                                                Layout.fillWidth: true; text: "Confirm Delete"; variant: "danger"; fontSize: 10; implicitHeight: 30
                                                onClicked: {
                                                    root.confirmingHeroDelete = false
                                                    srvMorePopup.close()
                                                    blaze.deleteSelectedServer()
                                                    root.viewingServerDetail = false
                                                }
                                            }
                                            TactileButton {
                                                text: "Cancel"; variant: "ghost"; fontSize: 10; implicitHeight: 30
                                                onClicked: root.confirmingHeroDelete = false
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Guided One-Time playit.gg Claim Banner
                Rectangle {
                    visible: blaze.serverTunnelState === "claiming" && blaze.serverTunnelServerId === (blaze.selectedServerConfig.id || "")
                    Layout.fillWidth: true
                    implicitHeight: playitClaimRow.implicitHeight + 20
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.accentTint
                        border.color: blaze.accentBright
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
                        id: playitClaimRow
                        anchors.fill: parent
                        anchors.leftMargin: 16; anchors.rightMargin: 12
                        anchors.topMargin: 10; anchors.bottomMargin: 10
                        spacing: 12

                        BlazeSpinner { size: 18 }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "One-Time playit.gg Agent Setup"
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Click Open Claim Link in your browser and press Claim. Blaze Launcher will automatically create your Minecraft Java tunnel and save your link."
                                color: blaze.themeTextSecondary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                text: blaze.serverTunnelClaimUrl
                                color: blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        TactileButton {
                            text: "Open Claim Link"
                            variant: "primary"
                            fontSize: 10
                            implicitHeight: 34
                            onClicked: blaze.openPlayitClaimUrl()
                        }
                        TactileButton {
                            text: "Copy Link"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 34
                            onClicked: blaze.copyToClipboard(blaze.serverTunnelClaimUrl)
                        }
                        TactileButton {
                            text: "Cancel"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 34
                            onClicked: blaze.stopPlayitTunnel()
                        }
                    }
                }

                // playit.gg Tunnel Limit Reached — Reuse Existing Tunnel Picker Banner
                Rectangle {
                    visible: blaze.serverTunnelState === "limit_reached" && blaze.serverTunnelServerId === (blaze.selectedServerConfig.id || "")
                    Layout.fillWidth: true
                    implicitHeight: playitLimitCol.implicitHeight + 24
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#221A10"
                        border.color: "#C8942A"
                        border.width: 1

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 3
                            color: "#FFCA63"
                        }
                    }

                    ColumnLayout {
                        id: playitLimitCol
                        anchors.fill: parent
                        anchors.leftMargin: 16; anchors.rightMargin: 12
                        anchors.topMargin: 12; anchors.bottomMargin: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: "playit.gg Free Tunnel Limit Reached"
                                    color: "#FFCA63"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 11
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "This server could not create a new dedicated tunnel because your playit.gg account has reached its tunnel limit. Select an existing tunnel below to reuse for this server, or delete an unused tunnel on playit.gg."
                                    color: blaze.themeTextSecondary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }
                            TactileButton {
                                text: "Manage on playit.gg"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: blaze.openUrl("https://playit.gg/account/tunnels")
                            }
                            TactileButton {
                                text: "Cancel"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 30
                                ToolTip.visible: isHovered
                                ToolTip.delay: 250
                                ToolTip.text: "Cancel tunnel setup and stop the server"
                                onClicked: {
                                    blaze.dismissPlayitError()
                                    if (blaze.serverRunning) blaze.stopServerGracefully()
                                    else if (blaze.serverBusy) blaze.killServer()
                                }
                            }
                        }

                        Repeater {
                            model: blaze.serverTunnelExistingTunnels
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 44
                                color: blaze.themeBgInput
                                radius: blaze.themeRadiusSmall
                                border.color: blaze.themeBorderStrong
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12; anchors.rightMargin: 8
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: (modelData.displayAddress && modelData.displayAddress.length > 0)
                                                  ? modelData.displayAddress
                                                  : (modelData.name || "Minecraft Java Tunnel")
                                            color: "#5CE083"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: (modelData.name || "Minecraft Java Tunnel") +
                                                  (modelData.usedByServer && modelData.usedByServer.length > 0
                                                   ? ("  |  Used by: " + modelData.usedByServer)
                                                   : "  |  Not assigned to any Blaze server")
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        text: "Use Existing Tunnel"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 30
                                        onClicked: blaze.reuseExistingPlayitTunnel(modelData.id)
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorderSubtle }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: "Or switch this server to another mode:"
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            TactileButton {
                                text: "Switch to Port Forwarding"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: {
                                    root.pendingPortForwardAction = { kind: "limit_switch" }
                                    serverNetworkGuideModal.openPortForwardConsent(blaze.selectedServerConfig.port || 25565)
                                }
                            }
                            TactileButton {
                                text: "Switch to Localhost"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: blaze.setSelectedServerNetworkMode("localhost")
                            }
                        }
                    }
                }

                // playit.gg Error Banner
                Rectangle {
                    visible: blaze.serverTunnelState === "error" && blaze.serverTunnelServerId === (blaze.selectedServerConfig.id || "") && blaze.serverTunnelError.length > 0
                    Layout.fillWidth: true
                    implicitHeight: playitErrRow.implicitHeight + 16
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#2B1418"
                        border.color: "#E05263"
                        border.width: 1
                    }

                    RowLayout {
                        id: playitErrRow
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: "playit.gg Tunnel Error: " + blaze.serverTunnelError
                            color: "#FF8A96"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                        TactileButton {
                            text: "Retry"
                            variant: "primary"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: blaze.startPlayitTunnel()
                        }
                        TactileButton {
                            text: "Dismiss"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: blaze.dismissPlayitError()
                        }
                    }
                }

                // Direct Port Forwarding (UPnP / NAT-PMP) CGNAT & Unavailable Diagnostic Banner
                Rectangle {
                    id: pfDiagBanner
                    readonly property var ni: blaze.serverNetworkInfo || ({})
                    readonly property bool isPfThis: (blaze.selectedServerConfig.networkMode || "") === "port_forward" &&
                                                     String(ni.portForwardServerId || "") === (blaze.selectedServerConfig.id || "")
                    readonly property bool isCgnat: ni.portForwardState === "cgnat"
                    readonly property bool isUnavail: ni.portForwardState === "unavailable"
                    visible: isPfThis && (isCgnat || isUnavail) && String(ni.portForwardError || "").length > 0
                    Layout.fillWidth: true
                    implicitHeight: pfDiagRow.implicitHeight + 20
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#221A10"
                        border.color: "#C8942A"
                        border.width: 1

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 3
                            color: "#FFCA63"
                        }
                    }

                    RowLayout {
                        id: pfDiagRow
                        anchors.fill: parent
                        anchors.leftMargin: 16; anchors.rightMargin: 12
                        anchors.topMargin: 10; anchors.bottomMargin: 10
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: pfDiagBanner.isCgnat
                                      ? "CGNAT Detected — Direct Port Forwarding Blocked"
                                      : "Automatic Port Forwarding (UPnP / NAT-PMP) Unavailable"
                                color: "#FFCA63"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                            }
                            Text {
                                Layout.fillWidth: true
                                text: String(pfDiagBanner.ni.portForwardError || "")
                                color: blaze.themeTextSecondary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }

                        TactileButton {
                            text: "Switch to playit.gg"
                            variant: "emerald"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: blaze.setSelectedServerNetworkMode("playit")
                        }
                        TactileButton {
                            text: "Router Guide"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: serverNetworkGuideModal.openForMode("port_forward", false, blaze.selectedServerConfig.port || 25565, "")
                        }
                        TactileButton {
                            text: "Retry"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: blaze.startPortForwarding()
                        }
                        TactileButton {
                            text: "Dismiss"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: blaze.dismissPortForwardBanner()
                        }
                    }
                }

                // Live Telemetry Stat Boxes when running (RAM / CPU / PLAYERS / UPTIME)
                RowLayout {
                    visible: blaze.serverRunning
                    Layout.fillWidth: true
                    spacing: 8

                    // RAM Box
                    Rectangle {
                        id: ramStatBox
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusCard
                        readonly property int curRam: Number(blaze.serverTelemetry.ramMb || 0)
                        readonly property int maxRam: Math.max(1, Number(blaze.serverTelemetry.maxRamMb || blaze.selectedServerConfig.ramMb || 2048))
                        readonly property real ramRatio: Math.min(1.0, curRam / maxRam)

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                anchors.topMargin: 5; anchors.bottomMargin: 6
                                spacing: 1
                                Text {
                                    text: "RAM"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                                Text {
                                    text: ramStatBox.curRam + " / " + ramStatBox.maxRam + " MB"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                height: 2
                                width: Math.round(parent.width * ramStatBox.ramRatio)
                                color: ramStatBox.ramRatio > 0.85 ? "#FF9E4A" : (blaze.isModernTheme ? "#1BD96A" : "#27B85A")
                                Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                            }
                        }
                    }

                    // CPU Box
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusCard

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                anchors.topMargin: 5; anchors.bottomMargin: 6
                                spacing: 1
                                Text {
                                    text: "CPU"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                                Text {
                                    text: Number(blaze.serverTelemetry.cpuPercent || 0).toFixed(1) + "%"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }

                    // PLAYERS Box
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusCard

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                anchors.topMargin: 5; anchors.bottomMargin: 6
                                spacing: 1
                                Text {
                                    text: "PLAYERS"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                                Text {
                                    text: (blaze.serverTelemetry.onlineCount || 0) + " / " + (blaze.serverTelemetry.maxPlayers || 20)
                                    color: blaze.accentSoft
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }

                    // UPTIME Box
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusCard

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                anchors.topMargin: 5; anchors.bottomMargin: 6
                                spacing: 1
                                Text {
                                    text: "UPTIME"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 8
                                }
                                Text {
                                    text: blaze.serverTelemetry.uptimeText || "0m 00s"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }
            }
        }

        // Client-Only Mod Crash Auto-Fix Banner
        Rectangle {
            visible: Boolean(blaze.serverCrashModAlert && blaze.serverCrashModAlert.found)
            Layout.fillWidth: true
            implicitHeight: crashRow.implicitHeight + 20
            color: "#2B1418"
            radius: blaze.themeRadiusCard
            border.color: "#E05263"
            border.width: 1

            RowLayout {
                id: crashRow
                anchors.fill: parent; anchors.margins: 12; spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text {
                        text: "Client-Only Mod Crash Detected: " + (blaze.serverCrashModAlert.modName || blaze.serverCrashModAlert.modFile || "")
                        color: "#FF8A96"; font.family: blaze.pixelFontFamily; font.pixelSize: 11
                    }
                    Text {
                        text: (blaze.serverCrashModAlert.modFile || "") + " - " + (blaze.serverCrashModAlert.reason || "Tried to load client classes on a dedicated server.")
                        color: "#F0C8CE"; font.family: blaze.monoFontFamily; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                }
                TactileButton {
                    text: "Disable Mod & Restart"; variant: "emerald"; fontSize: 10; implicitHeight: 34
                    enabledButton: !blaze.serverRunning && !blaze.serverBusy
                    onClicked: blaze.disableCrashModAndRestart()
                }
                TactileButton { text: "Dismiss"; variant: "ghost"; fontSize: 10; implicitHeight: 34; onClicked: blaze.dismissServerCrashAlert() }
            }
        }

        // 5 Tabs strictly inheriting HomeView.qml SubTabPill style
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            SubTabPill { tabId: "console"; label: "Console" }
            SubTabPill {
                tabId: "content"
                label: blaze.selectedServerConfig.isPlugin ? "Plugins" : (blaze.selectedServerConfig.isModded ? "Mods" : "Plugins / Mods")
                badgeCount: (blaze.serverContentItems || []).length
            }
            SubTabPill { tabId: "files"; label: "Files" }
            SubTabPill { tabId: "logs"; label: "Logs" }
            SubTabPill {
                tabId: "snapshots"
                label: "Snapshots"
                badgeCount: (blaze.serverSnapshots || []).length
            }
            Item { Layout.fillWidth: true }
        }

        // =====================================================================
        // TAB 1: Live Console
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "console"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: "#090B0F"; border.color: blaze.themeBorderSubtle; border.width: 1
                }
                ListView {
                    id: srvLogList
                    anchors.fill: parent; anchors.margins: 14; clip: true; spacing: 2
                    model: blaze.serverLogs
                    onCountChanged: if (count > 0) positionViewAtEnd()
                    delegate: Text {
                        width: srvLogList.width
                        text: modelData
                        font.family: blaze.monoFontFamily; font.pixelSize: 12; wrapMode: Text.WrapAnywhere
                        color: {
                            if (modelData.indexOf("> ") === 0) return "#FFAE63"
                            if (modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0) return "#FF6E7A"
                            if (modelData.indexOf("WARN") >= 0) return "#FFCA63"
                            if (modelData.indexOf("Done (") >= 0 || modelData.indexOf("[BLAZE]") === 0) return "#5AF094"
                            return "#C8CEDE"
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: cmdInput
                    Layout.fillWidth: true; implicitHeight: 40
                    readonly property bool thisServerRunning: Boolean(blaze.selectedServerConfig.running)
                    enabled: thisServerRunning
                    placeholderText: thisServerRunning
                                     ? "Send command (op " + blaze.accountName + ", whitelist add <name>, gamemode creative, stop)..."
                                     : "Start this server to type console commands..."
                    placeholderTextColor: "#62687A"; color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 14
                    onAccepted: {
                        if (thisServerRunning && text.trim().length > 0) { blaze.sendServerCommand(text); text = "" }
                    }
                    background: OreFieldBg { focused: cmdInput.activeFocus }
                }
                TactileButton {
                    text: "Send"; variant: "primary"; fontSize: 11; implicitWidth: 96; implicitHeight: 40
                    enabledButton: Boolean(blaze.selectedServerConfig.running) && cmdInput.text.trim().length > 0
                    onClicked: { blaze.sendServerCommand(cmdInput.text); cmdInput.text = "" }
                }
                TactileButton {
                    text: "Clear"; variant: "ghost"; fontSize: 11; implicitHeight: 40
                    onClicked: blaze.clearServerLogs()
                }
            }
        }

        // =====================================================================
        // TAB 2: Plugins / Mods Manager (Inherits HomeView.qml Mods UI 1:1!)
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "content"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // Top Toolbar: [ Search installed plugins/mods... ]  [ + Browse Hub ]  [ ... ]
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: contentFilterField
                    visible: (blaze.serverContentItems || []).length > 0
                    Layout.fillWidth: true
                    implicitHeight: 38
                    placeholderText: "Search installed " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + "..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 14
                    onTextChanged: root.contentSearch = text
                    background: OreFieldBg { focused: contentFilterField.activeFocus }
                }

                Item {
                    visible: (blaze.serverContentItems || []).length === 0
                    Layout.fillWidth: true
                }

                TactileButton {
                    readonly property int updCount: root.serverUpdatableCount()
                    visible: updCount > 0
                    text: blaze.serverContentUpdating ? "Updating..." : ("Update All (" + updCount + ")")
                    variant: "amber"
                    fontSize: 11
                    enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating && blaze.serverHubInstallingId.length === 0
                    implicitHeight: 38
                    ToolTip.visible: isHovered
                    ToolTip.delay: 200
                    ToolTip.text: (blaze.serverRunning || blaze.serverBusy)
                                  ? "Stop server before updating"
                                  : ("Update all " + updCount + " outdated " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " in one click")
                    onClicked: blaze.updateAllServerContent()
                }

                TactileButton {
                    text: "Browse Hub"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 38
                    ToolTip.visible: isHovered
                    ToolTip.delay: 250
                    ToolTip.text: blaze.selectedServerConfig.isPlugin
                                  ? "Browse and install Modrinth Plugins inside Blaze Launcher"
                                  : "Browse and install Modrinth Server Mods inside Blaze Launcher"
                    onClicked: root.openServerHubBrowser()
                }

                Item {
                    implicitWidth: 38
                    implicitHeight: 38

                    TactileButton {
                        id: srvContentMoreBtn
                        anchors.fill: parent
                        text: ""
                        iconKind: "dots"
                        variant: "ghost"
                        implicitHeight: 38
                        ToolTip.visible: isHovered
                        ToolTip.delay: 250
                        ToolTip.text: "More options"
                        onClicked: srvContentMorePopup.open()
                    }

                    Popup {
                        id: srvContentMorePopup
                        x: srvContentMoreBtn.width - width
                        y: srvContentMoreBtn.height + 4
                        width: 224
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
                        contentItem: Item {
                            implicitWidth: 212
                            implicitHeight: srvContentMoreCol.implicitHeight
                            ColumnLayout {
                                id: srvContentMoreCol
                                anchors.fill: parent
                                spacing: 2

                                MenuRowItem {
                                    visible: (blaze.serverContentItems || []).length > 0
                                    label: root.contentSelectionMode ? "Exit selection mode" : "Select items"
                                    onTriggered: {
                                        srvContentMorePopup.close()
                                        if (root.contentSelectionMode) root.exitContentSelectionMode()
                                        else root.contentSelectionMode = true
                                    }
                                }
                                MenuRowItem {
                                    label: "Add local .jar..."
                                    onTriggered: {
                                        srvContentMorePopup.close()
                                        serverJarPicker.open()
                                    }
                                }
                                MenuRowItem {
                                    visible: Boolean(blaze.selectedServerConfig.sourceInstanceId)
                                    label: "Sync from linked instance..."
                                    onTriggered: {
                                        srvContentMorePopup.close()
                                        if (!blaze.serverRunning && !blaze.serverBusy) createSrvModal.openForSync()
                                    }
                                }
                                MenuRowItem {
                                    label: "Open " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " folder"
                                    onTriggered: {
                                        srvContentMorePopup.close()
                                        blaze.openServerSubfolder(blaze.selectedServerConfig.isPlugin ? "plugins" : "mods")
                                    }
                                }
                                MenuRowItem {
                                    label: "Refresh list"
                                    onTriggered: {
                                        srvContentMorePopup.close()
                                        blaze.refreshSelectedServerContent()
                                        blaze.syncSelectedServerContent()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Bulk Multi-Select Actions Bar (visible when "Select items" is active from the three-dots menu)
            Rectangle {
                visible: root.contentSelectionMode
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
                        text: root.contentSelectedCount + " SELECTED"
                        color: "#FFFFFF"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                    }

                    TactileButton {
                        visible: root.filteredServerContent().length > 0
                        text: root.allVisibleContentSelected() ? "Deselect All" : "Select All"
                        variant: "link"
                        fontSize: 10
                        onClicked: root.toggleSelectAllContent()
                    }

                    Item { Layout.fillWidth: true }

                    TactileButton {
                        text: "Enable"
                        variant: "emerald"
                        fontSize: 10
                        enabledButton: root.contentSelectedCount > 0 && !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating
                        implicitHeight: 30
                        onClicked: blaze.bulkSetServerContentEnabled(root.selectedContentFilesList(), true)
                    }

                    TactileButton {
                        text: "Disable"
                        variant: "ghost"
                        fontSize: 10
                        enabledButton: root.contentSelectedCount > 0 && !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating
                        implicitHeight: 30
                        onClicked: blaze.bulkSetServerContentEnabled(root.selectedContentFilesList(), false)
                    }

                    TactileButton {
                        visible: root.contentSelectedUpdatableCount > 0
                        text: "Update (" + root.contentSelectedUpdatableCount + ")"
                        variant: "amber"
                        fontSize: 10
                        enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating && blaze.serverHubInstallingId.length === 0
                        implicitHeight: 30
                        onClicked: blaze.bulkUpdateServerContent(root.selectedContentFilesList())
                    }

                    TactileButton {
                        visible: !root.confirmingBulkRemove
                        text: "Remove"
                        variant: "danger"
                        fontSize: 10
                        enabledButton: root.contentSelectedCount > 0 && !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating
                        implicitHeight: 30
                        onClicked: root.confirmingBulkRemove = true
                    }

                    TactileButton {
                        visible: root.confirmingBulkRemove
                        text: "Confirm Remove (" + root.contentSelectedCount + ")?"
                        variant: "danger"
                        fontSize: 10
                        enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating
                        implicitHeight: 30
                        onClicked: {
                            var files = root.selectedContentFilesList()
                            root.clearContentSelection()
                            blaze.bulkDeleteServerContent(files)
                        }
                    }

                    TactileButton {
                        text: "Done"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 30
                        onClicked: root.exitContentSelectionMode()
                    }
                }
            }

            // Sharp OreUI Drop Zone + Virtualized Items ListView (Exact HomeView.qml Mods Tab!)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 220
                color: blaze.themeBgFrame

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: srvContentDropArea.containsDrag ? blaze.accentTint : blaze.themeBgCard
                    border.width: 1
                    border.color: srvContentDropArea.containsDrag ? blaze.accentBright : blaze.themeBorder
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }
                }

                DropArea {
                    id: srvContentDropArea
                    anchors.fill: parent
                    onDropped: function(drop) {
                        if (drop.hasUrls) {
                            for (var i = 0; i < drop.urls.length; ++i) {
                                blaze.importServerContentFile(drop.urls[i].toString())
                            }
                        }
                    }
                }

                ListView {
                    id: srvContentList
                    visible: root.filteredServerContent().length > 0
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    clip: true
                    cacheBuffer: 260
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.filteredServerContent()
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: srvPackRow
                        width: srvContentList.width - (srvContentList.ScrollBar.vertical.visible ? 10 : 0)
                        height: 62
                        color: blaze.themeBgFrame

                        readonly property string itemTitle: (modelData.projectTitle && modelData.projectTitle.length > 0)
                                                            ? modelData.projectTitle
                                                            : (modelData.displayName || modelData.fileName || "")
                        readonly property string itemIconKey: modelData.iconKey || ""
                        readonly property bool hasModrinthMeta: Boolean(modelData.projectId && modelData.projectId.length > 0)
                        readonly property bool isOutdated: Boolean(modelData.hasUpdate) && !Boolean(modelData.pinned) && hasModrinthMeta
                        readonly property bool isRowSelected: root.contentSelectionMode && Boolean(root.contentSelectedMap[modelData.fileName])

                        HoverHandler { id: srvRowHover }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: (root.contentSelectionMode || srvPackRow.hasModrinthMeta) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (root.contentSelectionMode) {
                                    root.toggleContentSelected(modelData.fileName)
                                    return
                                }
                                if (srvPackRow.hasModrinthMeta) {
                                    root.requestOpenProject(
                                        (modelData.platform && modelData.platform.length > 0) ? modelData.platform : "modrinth",
                                        modelData.projectId,
                                        srvPackRow.itemTitle,
                                        srvPackRow.itemIconKey,
                                        root.serverContentHubType()
                                    )
                                }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: srvPackRow.isRowSelected
                                   ? blaze.accentTint
                                   : (srvRowHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCard)
                            border.width: 1
                            border.color: srvPackRow.isRowSelected
                                          ? blaze.accentBright
                                          : (srvPackRow.isOutdated && blaze.isVolcanicTheme
                                             ? "#B87822"
                                             : (srvRowHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            SrvPackCheckBox {
                                visible: root.contentSelectionMode
                                Layout.alignment: Qt.AlignVCenter
                                checked: srvPackRow.isRowSelected
                                onToggled: root.toggleContentSelected(modelData.fileName)
                            }

                            // Left: 42x42 Icon Thumbnail via image://modicon/ (supports WebP/PNG/JPG!)
                            Rectangle {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBgFrame
                                opacity: modelData.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgPopup
                                    border.color: modelData.enabled ? blaze.themeBorderStrong : "#242836"
                                    border.width: 1
                                    clip: true

                                    Image {
                                        id: srvRowIcon
                                        anchors.fill: parent
                                        source: srvPackRow.itemIconKey.length > 0 ? ("image://modicon/" + srvPackRow.itemIconKey) : ""
                                        sourceSize: Qt.size(72, 72)
                                        cache: false
                                        asynchronous: true
                                        smooth: true
                                        fillMode: Image.PreserveAspectCrop
                                        visible: status === Image.Ready
                                    }

                                    Text {
                                        visible: srvRowIcon.status !== Image.Ready
                                        anchors.centerIn: parent
                                        text: srvPackRow.itemTitle.substring(0, 2).toUpperCase()
                                        color: blaze.accentSoft
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 12
                                    }
                                }
                            }

                            // Center-Left: Title + by Author / Local file + PINNED / DISABLED badges
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 180
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 3
                                opacity: modelData.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Text {
                                    text: srvPackRow.itemTitle
                                    color: blaze.themeTextPrimary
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
                                        text: (modelData.author && modelData.author.length > 0)
                                              ? ("by " + modelData.author)
                                              : ((modelData.projectId && modelData.projectId.length > 0)
                                                 ? (modelData.sizeLabel || ((modelData.sizeKb || 0) + " KB"))
                                                 : ("Local file  |  " + (modelData.sizeLabel || ((modelData.sizeKb || 0) + " KB"))))
                                        color: "#8E97AD"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: 260
                                    }

                                    Rectangle {
                                        visible: Boolean(modelData.pinned)
                                        color: "#1B2038"
                                        border.color: "#5C78E6"
                                        border.width: 1
                                        implicitWidth: srvPinLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: srvPinLbl
                                            anchors.centerIn: parent
                                            text: "PINNED"
                                            color: "#9DB2FF"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        visible: !modelData.enabled
                                        color: "#222634"
                                        border.color: blaze.themeBorderStrong
                                        border.width: 1
                                        implicitWidth: srvDisLbl.implicitWidth + 10
                                        implicitHeight: 16
                                        Text {
                                            id: srvDisLbl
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

                            // Center-Right: Installed Version + Subtle .jar Filename
                            ColumnLayout {
                                Layout.preferredWidth: 276
                                Layout.minimumWidth: 160
                                Layout.maximumWidth: 300
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                opacity: modelData.enabled ? 1.0 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 160 } }

                                Text {
                                    text: (modelData.installedVersion && modelData.installedVersion.length > 0)
                                          ? modelData.installedVersion
                                          : (modelData.sizeLabel || ((modelData.sizeKb || 0) + " KB"))
                                    color: srvPackRow.isOutdated ? "#FFBE5C" : blaze.themeTextSecondary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: modelData.displayName || modelData.fileName || ""
                                    color: "#677086"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            // Per-row Amber Update Button (matches HomeView.qml)
                            TactileButton {
                                visible: srvPackRow.isOutdated
                                text: (blaze.serverHubInstallingId === modelData.projectId || blaze.serverContentUpdating) ? "Updating" : "Update"
                                variant: "amber"
                                fontSize: 11
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverContentUpdating && blaze.serverHubInstallingId.length === 0
                                implicitHeight: 32
                                ToolTip.visible: isHovered
                                ToolTip.delay: 200
                                ToolTip.text: (blaze.serverRunning || blaze.serverBusy)
                                              ? "Stop server before updating"
                                              : ("Update from " + (modelData.installedVersion || "current") + " to " + (modelData.latestVersion || "latest"))
                                onClicked: blaze.installServerHubProject(
                                    modelData.projectId,
                                    srvPackRow.itemTitle,
                                    modelData.slug || "",
                                    modelData.iconUrl || "",
                                    modelData.author || "",
                                    modelData.latestVersionId || ""
                                )
                            }

                            // Right: Exact Theme-Adaptive Toggle Switch (Volcanic square beveled / Classic flat / Modern pill)
                            Rectangle {
                                id: srvToggleSwitch
                                Layout.preferredWidth: 46
                                Layout.preferredHeight: 26
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBgFrame
                                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                opacity: (!blaze.serverRunning && !blaze.serverBusy) ? 1.0 : 0.45

                                property bool animateReady: false
                                Component.onCompleted: Qt.callLater(function() { srvToggleSwitch.animateReady = true })

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                    color: modelData.enabled
                                           ? (srvSwMouse.containsMouse ? "#25BA52" : (blaze.isModernTheme ? "#1BD96A" : "#1FA347"))
                                           : (srvSwMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
                                    border.width: blaze.isModernTheme ? (modelData.enabled ? 0 : 1) : 1
                                    border.color: modelData.enabled ? "#5CE083" : blaze.themeBorder
                                    Behavior on color {
                                        enabled: srvToggleSwitch.animateReady
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on border.color {
                                        enabled: srvToggleSwitch.animateReady
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }
                                }

                                Rectangle {
                                    y: blaze.isModernTheme ? 3 : 4
                                    width: blaze.isModernTheme ? 20 : 18
                                    height: blaze.isModernTheme ? 20 : 18
                                    radius: blaze.isModernTheme ? 10 : (blaze.isClassicTheme ? 2 : 0)
                                    x: modelData.enabled ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
                                    color: "#FFFFFF"
                                    border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
                                    border.width: blaze.isVolcanicTheme ? 1 : 0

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
                                        enabled: srvToggleSwitch.animateReady
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                }

                                MouseArea {
                                    id: srvSwMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !blaze.serverRunning && !blaze.serverBusy
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: blaze.toggleServerContentItem(modelData.fileName)
                                }

                                ToolTip.visible: srvSwMouse.containsMouse
                                ToolTip.delay: 300
                                ToolTip.text: (blaze.serverRunning || blaze.serverBusy)
                                              ? "Stop server before toggling"
                                              : (modelData.enabled ? "Disable" : "Enable")
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 11
                                implicitHeight: 32
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                onClicked: blaze.deleteServerContentItem(modelData.fileName)
                            }

                            Item {
                                implicitWidth: 32
                                implicitHeight: 32

                                TactileButton {
                                    id: srvRowMoreBtn
                                    anchors.fill: parent
                                    text: ""
                                    iconKind: "dots"
                                    variant: "ghost"
                                    implicitHeight: 32
                                    ToolTip.visible: isHovered
                                    ToolTip.delay: 250
                                    ToolTip.text: "Actions"
                                    onClicked: srvRowMenuPop.open()
                                }

                                Popup {
                                    id: srvRowMenuPop
                                    x: srvRowMoreBtn.width - width
                                    y: srvRowMoreBtn.height + 4
                                    width: 204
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
                                    contentItem: Item {
                                        implicitWidth: 192
                                        implicitHeight: srvRowMenuCol.implicitHeight
                                        ColumnLayout {
                                            id: srvRowMenuCol
                                            anchors.fill: parent
                                            spacing: 2

                                            MenuRowItem {
                                                label: Boolean(modelData.pinned) ? "Unpin from Top" : "Pin to Top"
                                                onTriggered: {
                                                    srvRowMenuPop.close()
                                                    blaze.toggleServerContentPin(modelData.fileName)
                                                }
                                            }
                                            MenuRowItem {
                                                visible: Boolean(modelData.slug && modelData.slug.length > 0)
                                                label: "Open on Modrinth"
                                                onTriggered: {
                                                    srvRowMenuPop.close()
                                                    Qt.openUrlExternally("https://modrinth.com/project/" + modelData.slug)
                                                }
                                            }
                                            MenuRowItem {
                                                label: "Open " + (blaze.selectedServerConfig.isPlugin ? "Plugins" : "Mods") + " Folder"
                                                onTriggered: {
                                                    srvRowMenuPop.close()
                                                    blaze.openServerSubfolder(blaze.selectedServerConfig.isPlugin ? "plugins" : "mods")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Clean Empty State matching HomeView.qml
                ColumnLayout {
                    visible: root.filteredServerContent().length === 0
                    anchors.centerIn: parent
                    spacing: 10

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: (blaze.serverContentItems || []).length === 0
                              ? ("No " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " installed on this server yet.")
                              : ("No matching " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " found.")
                        color: blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: (blaze.serverContentItems || []).length === 0
                              ? "Drag and drop .jar files here, or browse Modrinth."
                              : "Try clearing your search filter."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                    TactileButton {
                        visible: (blaze.serverContentItems || []).length === 0
                        Layout.alignment: Qt.AlignHCenter
                        text: blaze.selectedServerConfig.isPlugin ? "Browse Modrinth Plugins" : "Browse Modrinth Mods"
                        iconKind: "plus"
                        variant: "primary"
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: root.openServerHubBrowser()
                    }
                }
            }
        }

        // =====================================================================
        // TAB 3: Server Files Browser (Strictly inherits HomeView.qml Files Tab!)
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "files"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // Row 1 (Browsing): [ Up Arrow ]  [ Search files and folders in this directory... ]  [ ... ]
            // Row 1 (Editing):  [ Back Arrow ] [ server / path ] [ Save File ]
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    visible: root.editingFileRelPath.length === 0
                    text: ""
                    iconKind: "arrow_up"
                    variant: "ghost"
                    enabledButton: root.filesCurrentDir.length > 0
                    implicitWidth: 38; implicitHeight: 38
                    ToolTip.visible: isHovered; ToolTip.delay: 250; ToolTip.text: "Up one folder"
                    onClicked: { srvFilesSearchInput.text = ""; root.navigateFilesUp() }
                }

                TactileButton {
                    visible: root.editingFileRelPath.length > 0
                    text: ""
                    iconKind: "arrow_left"
                    variant: "ghost"
                    implicitWidth: 38; implicitHeight: 38
                    ToolTip.visible: isHovered; ToolTip.delay: 250; ToolTip.text: "Back to files"
                    onClicked: { root.editingFileRelPath = ""; root.refreshFilesTab() }
                }

                TextField {
                    id: srvFilesSearchInput
                    visible: root.editingFileRelPath.length === 0
                    Layout.fillWidth: true; implicitHeight: 38
                    placeholderText: "Search files and folders in this directory..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily; font.pixelSize: 12
                    leftPadding: 14; rightPadding: 12
                    onTextChanged: root.filesSearchQuery = text
                    background: OreFieldBg { focused: srvFilesSearchInput.activeFocus }
                }

                Rectangle {
                    visible: root.editingFileRelPath.length > 0
                    Layout.fillWidth: true; implicitHeight: 38
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusControl
                        color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        text: "server / " + root.editingFileRelPath
                        color: blaze.themeTextSecondary; font.family: blaze.monoFontFamily; font.pixelSize: 12
                        elide: Text.ElideMiddle
                    }
                }

                TactileButton {
                    visible: root.editingFileRelPath.length > 0
                    text: "Save File"; variant: "primary"; fontSize: 11; implicitHeight: 38
                    onClicked: blaze.writeServerTextFile(root.editingFileRelPath, fileEditorArea.text)
                }

                Item {
                    visible: root.editingFileRelPath.length === 0
                    implicitWidth: 38; implicitHeight: 38
                    TactileButton {
                        id: srvFilesDotsBtn
                        anchors.fill: parent; text: ""; iconKind: "dots"; variant: "ghost"; implicitHeight: 38
                        ToolTip.visible: isHovered; ToolTip.delay: 250; ToolTip.text: "Folder actions"
                        onClicked: srvFilesToolbarMenu.open()
                    }
                    Popup {
                        id: srvFilesToolbarMenu
                        x: srvFilesDotsBtn.width - width; y: srvFilesDotsBtn.height + 4
                        width: 226; padding: 6
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                        background: Rectangle {
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                            }
                        }
                        contentItem: Item {
                            implicitWidth: 214
                            implicitHeight: sfMenuCol.implicitHeight
                            ColumnLayout {
                                id: sfMenuCol
                                anchors.fill: parent; spacing: 2
                                MenuRowItem {
                                    label: "+ New Folder"
                                    onTriggered: {
                                        srvFilesToolbarMenu.close()
                                        newFolderField.text = ""
                                        root.creatingFolderInline = true
                                        newFolderField.forceActiveFocus()
                                    }
                                }
                                MenuRowItem {
                                    label: "Open in File Explorer"
                                    onTriggered: { srvFilesToolbarMenu.close(); blaze.openServerPathInOs(root.filesCurrentDir) }
                                }
                                MenuRowItem {
                                    label: "Refresh Directory"
                                    onTriggered: { srvFilesToolbarMenu.close(); root.refreshFilesTab() }
                                }
                            }
                        }
                    }
                }
            }

            // Inline New Folder Row
            RowLayout {
                visible: root.creatingFolderInline && root.editingFileRelPath.length === 0
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: newFolderField; Layout.fillWidth: true; implicitHeight: 36
                    placeholderText: "New folder name..."
                    placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 12
                    onAccepted: {
                        if (text.trim().length > 0 && blaze.createServerFolder(root.filesCurrentDir, text)) {
                            root.creatingFolderInline = false; root.refreshFilesTab()
                        }
                    }
                    background: OreFieldBg { focused: newFolderField.activeFocus }
                }
                TactileButton {
                    text: "Create"; variant: "primary"; fontSize: 10; implicitHeight: 36
                    enabledButton: newFolderField.text.trim().length > 0
                    onClicked: {
                        if (blaze.createServerFolder(root.filesCurrentDir, newFolderField.text)) {
                            root.creatingFolderInline = false; root.refreshFilesTab()
                        }
                    }
                }
                TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 10; implicitHeight: 36; onClicked: root.creatingFolderInline = false }
            }

            // Breadcrumb & Item Count Row (exact HomeView.qml style)
            RowLayout {
                visible: root.editingFileRelPath.length === 0
                Layout.fillWidth: true
                Text {
                    text: root.filesCurrentDir.length > 0 ? ("server / " + root.filesCurrentDir.replace(/\//g, " / ")) : "server"
                    color: blaze.themeTextSecondary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                }
                Text {
                    text: root.filteredFilesList().length + " items"
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }

            // Inline Text Editor OR Directory List (strictly matching HomeView.qml)
            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: root.editingFileRelPath.length > 0 ? "#090B0F" : blaze.themeBgCard
                    border.color: blaze.themeBorder; border.width: 1
                }

                ScrollView {
                    visible: root.editingFileRelPath.length > 0
                    anchors.fill: parent; anchors.margins: 10; clip: true
                    TextArea {
                        id: fileEditorArea
                        color: "#D8DFEE"; font.family: blaze.monoFontFamily; font.pixelSize: 12
                        wrapMode: TextArea.NoWrap; background: null
                    }
                }

                ListView {
                    id: srvFilesListView
                    visible: root.editingFileRelPath.length === 0
                    anchors.fill: parent; anchors.margins: 10; clip: true; spacing: 4
                    model: root.filteredFilesList()
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: sfRow
                        width: srvFilesListView.width
                        height: 44
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusControl

                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: fRowMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                            border.color: fRowMa.containsMouse ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                            border.width: 1
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 8
                            spacing: 12

                            // Crisp drawn amber Folder or Document icon matching HomeView.qml!
                            Canvas {
                                width: 18; height: 16
                                property bool dirFlag: Boolean(modelData.isDir)
                                property bool textFlag: Boolean(modelData.isText)
                                onDirFlagChanged: requestPaint()
                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    if (dirFlag) {
                                        ctx.fillStyle = "#E5A43B"
                                        ctx.fillRect(1, 2, 7, 3)
                                        ctx.fillRect(1, 4, 16, 10)
                                        ctx.fillStyle = "#C48224"
                                        ctx.fillRect(1, 12, 16, 2)
                                    } else {
                                        ctx.fillStyle = textFlag ? "#8BE9FD" : "#8F9BB3"
                                        ctx.fillRect(3, 1, 9, 14)
                                        ctx.fillRect(12, 4, 3, 11)
                                        ctx.fillStyle = "#0F131D"
                                        ctx.fillRect(5, 5, 7, 1.5)
                                        ctx.fillRect(5, 8, 7, 1.5)
                                        ctx.fillRect(5, 11, 5, 1.5)
                                    }
                                }
                            }

                            Text {
                                text: modelData.name
                                color: Boolean(modelData.snapshotIgnored)
                                       ? blaze.themeTextDim
                                       : (modelData.isDir ? "#F0C36D" : blaze.themeTextPrimary)
                                font.family: blaze.monoFontFamily; font.pixelSize: 12
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }

                            Rectangle {
                                visible: Boolean(modelData.snapshotIgnored)
                                implicitWidth: srvIgnBadgeTxt.implicitWidth + 10
                                implicitHeight: 18
                                radius: blaze.themeRadiusSmall
                                color: "#212735"
                                border.color: "#3F4B66"
                                border.width: 1
                                Text {
                                    id: srvIgnBadgeTxt
                                    anchors.centerIn: parent
                                    text: "IGNORED"
                                    color: "#9AA7C4"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }
                            }

                            Text {
                                text: modelData.modifiedAt || ""
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily; font.pixelSize: 10
                            }

                            Text {
                                Layout.preferredWidth: 68
                                horizontalAlignment: Text.AlignRight
                                text: modelData.isDir ? "Folder" : root.formatFileSize(modelData.sizeBytes)
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily; font.pixelSize: 10
                            }

                            // Row 3-dot Menu (Edit / Open / Ignore in Snapshots / Delete) matching HomeView.qml
                            Item {
                                implicitWidth: 32; implicitHeight: 28
                                TactileButton {
                                    id: sfRowDots
                                    anchors.fill: parent; text: ""; iconKind: "dots"; variant: "ghost"; implicitHeight: 28
                                    onClicked: sfRowPopup.open()
                                }
                                Popup {
                                    id: sfRowPopup
                                    x: sfRowDots.width - width; y: sfRowDots.height + 4
                                    width: 236; padding: 6
                                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                    background: Rectangle {
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                            color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                        }
                                    }
                                    contentItem: Item {
                                        implicitWidth: 224
                                        implicitHeight: sfRowMenuCol.implicitHeight
                                        ColumnLayout {
                                            id: sfRowMenuCol
                                            anchors.fill: parent; spacing: 2
                                            MenuRowItem {
                                                visible: Boolean(modelData.isDir) || Boolean(modelData.isText)
                                                label: modelData.isDir ? "Open Folder" : "Edit File"
                                                onTriggered: { sfRowPopup.close(); root.openServerFile(modelData) }
                                            }
                                            MenuRowItem {
                                                label: Boolean(modelData.snapshotIgnored) ? "Remove from Snapshot Ignore" : "Add to Snapshot Ignore"
                                                onTriggered: {
                                                    sfRowPopup.close()
                                                    if (blaze.toggleServerSnapshotIgnorePath(modelData.relPath, Boolean(modelData.isDir))) {
                                                        root.refreshFilesTab()
                                                    }
                                                }
                                            }
                                            MenuRowItem {
                                                label: "Reveal in Explorer"
                                                onTriggered: { sfRowPopup.close(); blaze.openServerPathInOs(modelData.relPath) }
                                            }
                                            MenuRowItem {
                                                label: "Delete"
                                                danger: true
                                                onTriggered: {
                                                    sfRowPopup.close()
                                                    if (blaze.deleteServerFile(modelData.relPath)) root.refreshFilesTab()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: fRowMa
                            anchors.fill: parent
                            anchors.rightMargin: 44
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openServerFile(modelData)
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 4: Server Logs (Strictly inherits HomeView.qml Logs Tab!)
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "logs"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                OreComboBox {
                    id: srvLogCombo
                    visible: root.serverLogFileNames.length > 0
                    Layout.preferredWidth: 260
                    implicitHeight: 42
                    label: ""
                    displayValue: root.selectedLogFile
                    model: root.serverLogFileNames
                    currentIndex: Math.max(0, root.serverLogFileNames.indexOf(root.selectedLogFile))
                    onActivated: function(idx) {
                        if (idx >= 0 && idx < root.serverLogFileNames.length)
                            root.selectLogFileByName(root.serverLogFileNames[idx])
                    }
                }

                TextField {
                    id: logFilterInput
                    visible: root.selectedLogLines.length > 0
                    Layout.fillWidth: true
                    implicitHeight: 42
                    placeholderText: "Search lines in " + (root.selectedLogFile || "latest.log") + "..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily; font.pixelSize: 12
                    leftPadding: 12
                    onTextChanged: root.logSearchText = text
                    background: OreFieldBg { focused: logFilterInput.activeFocus }
                }

                Item {
                    visible: root.selectedLogLines.length === 0
                    Layout.fillWidth: true
                }

                TactileButton {
                    text: "Refresh"; variant: "ghost"; fontSize: 11; implicitHeight: 42
                    onClicked: root.refreshLogsTab()
                }
                TactileButton {
                    visible: root.selectedLogLines.length > 0
                    text: "Copy"; variant: "ghost"; fontSize: 11; implicitHeight: 42
                    onClicked: blaze.copyToClipboard(root.filteredLogLinesList().join("\n"))
                }
                TactileButton {
                    text: "logs Folder"; iconKind: "folder"; variant: "ghost"; fontSize: 11; implicitHeight: 42
                    onClicked: blaze.openServerSubfolder("logs")
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame

                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: "#090B0F"; border.color: blaze.themeBorderSubtle; border.width: 1
                }

                ListView {
                    id: srvLogFileListView
                    visible: root.selectedLogLines.length > 0
                    anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 2
                    model: root.activePane === "logs" ? root.filteredLogLinesList() : []
                    onCountChanged: if (count > 0) positionViewAtEnd()

                    delegate: Text {
                        width: srvLogFileListView.width
                        text: modelData
                        font.family: blaze.monoFontFamily; font.pixelSize: 12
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
                    visible: root.selectedLogLines.length === 0
                    anchors.centerIn: parent; spacing: 8
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No logs recorded for '" + (blaze.selectedServerConfig.name || "server") + "' yet."
                        color: blaze.themeTextSecondary; font.family: blaze.pixelFontFamily; font.pixelSize: 12
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Start this server once to generate logs/latest.log."
                        color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                    }
                }
            }
        }

        // =====================================================================
        // TAB 5: Server Snapshots (Reuses InstanceSnapshotsTab.qml 1:1!)
        // =====================================================================
        InstanceSnapshotsTab {
            id: serverSnapshotsTab
            visible: root.activePane === "snapshots"
            serverMode: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            onRequestOpenSnapshotSettings: serverSettingsModal.openSection("snapshots")
        }
    }

    // =========================================================================
    // VIEW 3: IN-APP MODRINTH PLUGINS / SERVER MODS BROWSER (Inherits InstanceContentBrowserView!)
    // =========================================================================
    ColumnLayout {
        visible: root.viewingServerDetail && root.browsingServerHub && Boolean(blaze.selectedServerConfig.id)
        anchors.fill: parent
        anchors.margins: 20
        spacing: 14

        // Top Bar: Back + Title + Context Badge
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            TactileButton {
                text: "Back to Server"
                iconKind: "arrow_left"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 38
                onClicked: {
                    root.browsingServerHub = false
                    blaze.refreshSelectedServerContent()
                    blaze.syncSelectedServerContent()
                }
            }

            ColumnLayout {
                Layout.fillWidth: true; spacing: 2
                Text {
                    text: blaze.selectedServerConfig.isPlugin
                          ? ("Browse Modrinth Plugins  —  " + (blaze.selectedServerConfig.name || ""))
                          : (blaze.selectedServerConfig.isModded
                             ? ("Browse Modrinth Server Mods  —  " + (blaze.selectedServerConfig.name || ""))
                             : ("Browse Modrinth Datapacks  —  " + (blaze.selectedServerConfig.name || "")))
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                }
                Text {
                    text: "Filtered for " + (blaze.selectedServerConfig.platform || "") +
                          (root.hubFilterVersion ? (" " + (blaze.selectedServerConfig.mcVersion || "")) : " (All MC versions)") +
                          "  |  " + blaze.serverHubTotalHits + " compatible projects"
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }
        }

        // Search + Version Filter + Sort Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TextField {
                id: hubSearchInput
                Layout.fillWidth: true
                implicitHeight: 42
                placeholderText: blaze.selectedServerConfig.isPlugin
                                 ? "Search Modrinth plugins (e.g. LuckPerms, EssentialsX, WorldEdit, Simple Voice Chat)..."
                                 : "Search Modrinth server mods (e.g. Lithium, Simple Voice Chat, Chunky, FerriteCore)..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.uiFontFamily; font.pixelSize: 12; leftPadding: 14
                onAccepted: {
                    root.hubQuery = text
                    root.hubPage = 1
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1, root.hubFilterVersion)
                }
                background: OreFieldBg { focused: hubSearchInput.activeFocus }
            }

            TactileButton {
                text: root.hubFilterVersion
                      ? ("MC " + (blaze.selectedServerConfig.mcVersion || ""))
                      : "All Versions"
                variant: root.hubFilterVersion ? "primary" : "ghost"
                fontSize: 10
                implicitHeight: 42
                ToolTip.visible: isHovered
                ToolTip.delay: 250
                ToolTip.text: root.hubFilterVersion
                              ? "Filtering to exact Minecraft version. Click to show plugins/mods across all versions."
                              : "Showing all Minecraft versions. Click to filter strictly to this server's Minecraft version."
                onClicked: {
                    root.hubFilterVersion = !root.hubFilterVersion
                    root.hubQuery = hubSearchInput.text
                    root.hubPage = 1
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1, root.hubFilterVersion)
                }
            }

            OreComboBox {
                id: hubSortCombo
                Layout.preferredWidth: 168
                implicitHeight: 42
                label: ""
                model: ["Downloads", "Relevance", "Newest"]
                onActivated: function(idx) {
                    var vals = ["downloads", "relevance", "newest"]
                    root.hubSort = vals[idx] || "downloads"
                    root.hubQuery = hubSearchInput.text
                    root.hubPage = 1
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1, root.hubFilterVersion)
                }
            }

            TactileButton {
                text: "Search"
                variant: "primary"
                fontSize: 11
                implicitWidth: 108
                implicitHeight: 42
                onClicked: {
                    root.hubQuery = hubSearchInput.text
                    root.hubPage = 1
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1, root.hubFilterVersion)
                }
            }
        }

        // Results List
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
            }

            RowLayout {
                visible: blaze.serverHubBusy
                anchors.centerIn: parent; spacing: 10
                BlazeSpinner { size: 24 }
                Text { text: "Searching Modrinth..."; color: blaze.themeTextSecondary; font.family: blaze.pixelFontFamily; font.pixelSize: 12 }
            }

            // Network / API Error State with Retry
            ColumnLayout {
                visible: !blaze.serverHubBusy && blaze.serverHubError.length > 0
                anchors.centerIn: parent
                width: Math.min(520, parent.width - 48)
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Could not reach Modrinth"
                    color: blaze.themeDangerFg
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.serverHubError
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
                TactileButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Retry Search"
                    variant: "primary"
                    fontSize: 10
                    implicitWidth: 136
                    implicitHeight: 36
                    onClicked: blaze.searchServerHub(root.hubQuery, root.hubSort, root.hubPage, root.hubFilterVersion)
                }
            }

            // Genuine Empty Result State
            ColumnLayout {
                visible: !blaze.serverHubBusy && blaze.serverHubError.length === 0 && (blaze.serverHubResults || []).length === 0
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 48)
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "No compatible Modrinth projects found for your search."
                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 13
                }
                TactileButton {
                    visible: root.hubFilterVersion
                    Layout.alignment: Qt.AlignHCenter
                    text: "Show All Minecraft Versions"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        root.hubFilterVersion = false
                        root.hubPage = 1
                        blaze.searchServerHub(root.hubQuery, root.hubSort, 1, false)
                    }
                }
            }

            ListView {
                id: srvHubListView
                visible: !blaze.serverHubBusy && blaze.serverHubError.length === 0
                anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 8
                model: blaze.serverHubResults
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    id: hubCard
                    width: Math.max(200, srvHubListView.width - 14)
                    height: 82
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    HoverHandler { id: hubCardHover }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.requestOpenProject(
                                "modrinth",
                                modelData.projectId || "",
                                modelData.title || modelData.slug || "",
                                modelData.iconKey || "",
                                root.serverContentHubType()
                            )
                        }
                    }

                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: hubCardHover.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: hubCardHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder; border.width: 1
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }
                    }

                    RowLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 14

                        Rectangle {
                            width: 54; height: 54; radius: blaze.themeRadiusControl
                            color: blaze.themeBgPopup; border.color: blaze.themeBorder; border.width: 1
                            clip: true
                            Text {
                                visible: hubIconImg.status !== Image.Ready
                                anchors.centerIn: parent
                                text: String(modelData.title || modelData.slug || "?").slice(0, 2).toUpperCase()
                                color: blaze.accentSoft
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                            }
                            Image {
                                id: hubIconImg
                                anchors.fill: parent
                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                sourceSize: Qt.size(72, 72)
                                cache: false
                                asynchronous: true
                                smooth: true
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Text {
                                    text: modelData.title || modelData.slug
                                    color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: "by " + (modelData.author || "unknown") + "  |  " + root.formatDownloads(modelData.downloads) + " downloads"
                                    color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                            Text {
                                text: modelData.summary || ""
                                color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 11
                                elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap; Layout.fillWidth: true
                            }
                        }

                        TactileButton {
                            readonly property bool isInst: Boolean(modelData.installed)
                            readonly property bool isWorking: blaze.serverHubInstallingId === modelData.projectId
                            text: isWorking ? "Installing..." : (isInst ? "Installed" : "Install")
                            variant: isInst ? "ghost" : "emerald"
                            fontSize: 10
                            implicitWidth: 112
                            implicitHeight: 36
                            enabledButton: !isInst && !isWorking && blaze.serverHubInstallingId.length === 0
                            onClicked: blaze.installServerHubProject(modelData.projectId, modelData.title, modelData.slug, modelData.iconUrl, modelData.author || "")
                        }
                    }
                }
            }
        }

        // Pagination Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Item { Layout.fillWidth: true }
            TactileButton {
                text: "Previous"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                enabledButton: !blaze.serverHubBusy && root.hubPage > 1
                onClicked: { root.hubPage--; blaze.searchServerHub(root.hubQuery, root.hubSort, root.hubPage, root.hubFilterVersion) }
            }
            Text {
                text: "Page " + root.hubPage + " of " + Math.max(1, Math.ceil((blaze.serverHubTotalHits || 1) / 20))
                color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11
            }
            TactileButton {
                text: "Next"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                enabledButton: !blaze.serverHubBusy && (root.hubPage * 20) < (blaze.serverHubTotalHits || 0)
                onClicked: { root.hubPage++; blaze.searchServerHub(root.hubQuery, root.hubSort, root.hubPage, root.hubFilterVersion) }
            }
            Item { Layout.fillWidth: true }
        }
    }

    // =========================================================================
    // SERVER SETTINGS MODAL (Rich MOTD Editor + Full server.properties + JVM + Players)
    // =========================================================================
    ServerSettingsModal {
        id: serverSettingsModal
        onRequestPortForwardConsent: function(serverPort) {
            root.pendingPortForwardAction = { kind: "settings_save" }
            serverNetworkGuideModal.openPortForwardConsent(serverPort)
        }
    }

    ServerNetworkGuideModal {
        id: serverNetworkGuideModal
        onConsentConfirmed: {
            var act = root.pendingPortForwardAction
            root.pendingPortForwardAction = null
            if (!act) return
            if (act.kind === "create_blank") {
                blaze.createServer(act.name, act.platform, act.version, act.ramMb, act.port, act.eula, "port_forward")
                createSrvModal.close()
                root.viewingServerDetail = true
                root.activePane = "console"
                root.refreshFilesTab()
                root.refreshLogsTab()
            } else if (act.kind === "create_instance") {
                blaze.createServerFromInstance(act.instId, act.name, act.ramMb, act.port, act.eula, act.copyConfigs, act.files, "port_forward", Boolean(act.autoSync), act.worldFolder || "")
                createSrvModal.close()
                root.viewingServerDetail = true
                root.activePane = "console"
                root.refreshFilesTab()
                root.refreshLogsTab()
            } else if (act.kind === "settings_save") {
                serverSettingsModal.confirmAndSavePortForward()
            } else if (act.kind === "limit_switch") {
                blaze.setSelectedServerNetworkMode("port_forward")
            }
        }
        onConsentSwitchToPlayit: {
            var act = root.pendingPortForwardAction
            root.pendingPortForwardAction = null
            if (!act) return
            if (act.kind === "create_blank") {
                blaze.createServer(act.name, act.platform, act.version, act.ramMb, act.port, act.eula, "playit")
                createSrvModal.close()
                root.viewingServerDetail = true
                root.activePane = "console"
                root.refreshFilesTab()
                root.refreshLogsTab()
                if (!blaze.hideServerNetworkGuide) {
                    serverNetworkGuideModal.openForMode("playit", true, act.port, "")
                }
            } else if (act.kind === "create_instance") {
                blaze.createServerFromInstance(act.instId, act.name, act.ramMb, act.port, act.eula, act.copyConfigs, act.files, "playit", Boolean(act.autoSync), act.worldFolder || "")
                createSrvModal.close()
                root.viewingServerDetail = true
                root.activePane = "console"
                root.refreshFilesTab()
                root.refreshLogsTab()
                if (!blaze.hideServerNetworkGuide) {
                    serverNetworkGuideModal.openForMode("playit", true, act.port, "")
                }
            } else if (act.kind === "settings_save") {
                serverSettingsModal.switchToPlayitAndSave()
            }
        }
    }

    // =========================================================================
    // UNIFIED CREATE / HOST FROM INSTANCE / SYNC MODAL
    // =========================================================================
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: createMode === "blank" ? 560 : 720
        height: createMode === "blank"
                ? Math.min(720, blankModeCol.implicitHeight + 148)
                : Math.min(createMode === "instance" ? 760 : 685, Overlay.overlay ? Overlay.overlay.height - 40 : 740)
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string createMode: "blank" // "blank", "instance", "sync"
        readonly property var platformList: ["Paper", "Purpur", "Vanilla", "Fabric", "Quilt", "Forge", "NeoForge"]
        property string selectedBlankPlatform: "Paper"
        property string preferredBlankVersion: ""
        property string selectedNetworkMode: "playit" // "playit", "port_forward", "localhost"
        property string chosenInstId: ""
        property var availableInstWorlds: []
        property string selectedWorldFolder: ""
        property var selectedWorldObj: null
        property string modFilterText: ""
        property var checkedMap: ({})
        property int includeCount: 0
        property int skippedCount: 0

        function resetBlankFields() {
            newSrvName.text = "Survival Server"
            newSrvPort.text = "25565"
            newSrvRam.value = 4096
            newSrvEula.checked = true
            selectedBlankPlatform = "Paper"
            preferredBlankVersion = ""
            selectedNetworkMode = "playit"
            newSrvPlatCombo.currentIndex = 0
            newSrvVer.currentIndex = 0
            blaze.fetchServerPlatformVersions("Paper")
        }

        function syncBlankVersionSelection() {
            var list = blaze.serverPlatformVersions || []
            if (blaze.serverPlatformVersionsBusy || list.length === 0) {
                newSrvVer.currentIndex = 0
                return
            }
            var idx = preferredBlankVersion.length > 0 ? list.indexOf(preferredBlankVersion) : -1
            newSrvVer.currentIndex = idx >= 0 ? idx : 0
        }

        function instanceLabels() {
            var arr = blaze.instances || []
            var out = []
            for (var i = 0; i < arr.length; ++i) {
                out.push((arr[i].name || "Instance") + "  (" + (arr[i].loader || "Vanilla") + " " + (arr[i].mcVersion || "") + ")")
            }
            return out
        }

        function rebuildCheckedMap() {
            var list = blaze.serverInstanceAnalysis || []
            var m = {}
            var inc = 0, skp = 0
            for (var i = 0; i < list.length; ++i) {
                var val = Boolean(list[i].include)
                m[list[i].fileName] = val
                if (val) inc++; else skp++
            }
            checkedMap = m; includeCount = inc; skippedCount = skp
        }

        function toggleFileChecked(fname) {
            var m = Object.assign({}, checkedMap)
            m[fname] = !Boolean(m[fname])
            checkedMap = m
            var inc = 0, skp = 0
            var list = blaze.serverInstanceAnalysis || []
            for (var i = 0; i < list.length; ++i) {
                if (Boolean(checkedMap[list[i].fileName])) inc++; else skp++
            }
            includeCount = inc; skippedCount = skp
        }

        function selectedIncludedFiles() {
            var out = []
            var list = blaze.serverInstanceAnalysis || []
            for (var i = 0; i < list.length; ++i) {
                if (Boolean(checkedMap[list[i].fileName])) out.push(list[i].fileName)
            }
            return out
        }

        function filteredAnalysis() {
            var list = blaze.serverInstanceAnalysis || []
            var q = modFilterText.trim().toLowerCase()
            if (!q.length) return list
            var out = []
            for (var i = 0; i < list.length; ++i) {
                var it = list[i]
                if (String(it.displayName || "").toLowerCase().indexOf(q) >= 0 ||
                    String(it.modId || "").toLowerCase().indexOf(q) >= 0 ||
                    String(it.reason || "").toLowerCase().indexOf(q) >= 0) {
                    out.push(it)
                }
            }
            return out
        }

        function selectWorldByFolder(folderName) {
            var target = folderName || ""
            if (target.length === 0) {
                selectedWorldFolder = ""
                selectedWorldObj = null
                return
            }
            var list = availableInstWorlds || []
            for (var i = 0; i < list.length; ++i) {
                if (list[i].folderName === target) {
                    selectedWorldFolder = target
                    selectedWorldObj = list[i]
                    return
                }
            }
            selectedWorldFolder = ""
            selectedWorldObj = null
        }

        function selectInstanceIndex(idx, preselectWorldFolder) {
            var arr = blaze.instances || []
            if (idx < 0 || idx >= arr.length) return
            var inst = arr[idx]
            chosenInstId = inst.id
            availableInstWorlds = blaze.getWorldsForInstance(inst.id) || []
            selectWorldByFolder(preselectWorldFolder || "")
            if (createMode === "instance") {
                instSrvNameField.text = (selectedWorldObj && selectedWorldObj.displayName)
                                        ? (selectedWorldObj.displayName + " Server")
                                        : ((inst.name || "Modded") + " Server")
            }
            blaze.analyzeInstanceForServer(inst.id)
        }

        function switchToInstanceMode(targetInstId, targetWorldFolder) {
            createMode = "instance"
            modFilterText = ""; instModSearch.text = ""
            instSrvPortField.text = "25565"; instSrvRamSlider.value = 4096
            instCopyConfigsCheck.checked = true; instEulaCheck.checked = true; instAutoSyncCheck.checked = true
            var arr = blaze.instances || []
            var pickIdx = 0
            if (targetInstId && targetInstId.length > 0) {
                for (var i = 0; i < arr.length; ++i) {
                    if (arr[i].id === targetInstId) { pickIdx = i; break }
                }
            }
            instPickerCombo.currentIndex = pickIdx
            selectInstanceIndex(pickIdx, targetWorldFolder || "")
        }

        function openBlank() { createMode = "blank"; resetBlankFields(); open() }
        function openFromInstance(targetInstId, targetWorldFolder) { resetBlankFields(); open(); switchToInstanceMode(targetInstId || "", targetWorldFolder || "") }
        function openForSync() {
            createMode = "sync"; modFilterText = ""; instModSearch.text = ""; instCopyConfigsCheck.checked = true
            chosenInstId = blaze.selectedServerConfig.sourceInstanceId || ""
            open()
            if (chosenInstId.length > 0) blaze.analyzeInstanceForServer(chosenInstId)
        }

        Connections {
            target: blaze
            function onServerAnalysisChanged() { if (!blaze.serverAnalysisBusy) createSrvModal.rebuildCheckedMap() }
            function onServerPlatformVersionsChanged() { createSrvModal.syncBlankVersionSelection() }
        }

        Overlay.modal: Rectangle { color: "#C8050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 22; spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: createSrvModal.createMode === "sync" ? "Sync Server from Linked Instance" : "Create Local Server"
                        color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true
                    }
                    TactileButton { text: ""; iconKind: "close"; variant: "ghost"; implicitWidth: 34; implicitHeight: 34; onClicked: createSrvModal.close() }
                }

                RowLayout {
                    visible: createSrvModal.createMode !== "sync"
                    Layout.fillWidth: true; spacing: 8
                    TactileButton {
                        Layout.fillWidth: true; text: "Blank Server"
                        variant: createSrvModal.createMode === "blank" ? "primary" : "ghost"; fontSize: 11; implicitHeight: 34
                        onClicked: createSrvModal.createMode = "blank"
                    }
                    TactileButton {
                        Layout.fillWidth: true; text: "From Instance"
                        variant: createSrvModal.createMode === "instance" ? "primary" : "ghost"; fontSize: 11; implicitHeight: 34
                        enabledButton: (blaze.instances || []).length > 0
                        onClicked: createSrvModal.switchToInstanceMode("")
                    }
                }

                // Blank Server Mode
                ColumnLayout {
                    id: blankModeCol
                    visible: createSrvModal.createMode === "blank"
                    Layout.fillWidth: true; spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 5
                        Text { text: "SERVER NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: newSrvName; Layout.fillWidth: true; implicitHeight: 38; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 12
                            background: OreFieldBg { focused: newSrvName.activeFocus }
                        }
                    }

                    OreComboBox {
                        id: newSrvPlatCombo; Layout.fillWidth: true; implicitHeight: 46
                        label: "PLATFORM"; model: createSrvModal.platformList
                        onActivated: function(idx) {
                            var plat = createSrvModal.platformList[idx] || "Paper"
                            createSrvModal.selectedBlankPlatform = plat
                            var curList = blaze.serverPlatformVersions || []
                            createSrvModal.preferredBlankVersion = (!blaze.serverPlatformVersionsBusy && newSrvVer.currentIndex >= 0 && newSrvVer.currentIndex < curList.length)
                                                                   ? curList[newSrvVer.currentIndex]
                                                                   : ""
                            blaze.fetchServerPlatformVersions(plat)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        OreComboBox {
                            id: newSrvVer; Layout.fillWidth: true; implicitHeight: 46
                            label: "MINECRAFT VERSION"
                            enabled: !blaze.serverPlatformVersionsBusy && (blaze.serverPlatformVersions || []).length > 0
                            model: blaze.serverPlatformVersionsBusy
                                   ? ["Loading available versions..."]
                                   : ((blaze.serverPlatformVersions || []).length > 0 ? blaze.serverPlatformVersions : ["No builds available"])
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 128; spacing: 4
                            Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: newSrvPort; Layout.fillWidth: true; implicitHeight: 36; text: "25565"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: newSrvPort.activeFocus }
                            }
                        }
                    }

                    RowLayout {
                        visible: !blaze.serverPlatformVersionsBusy && blaze.serverPlatformVersionsError.length > 0
                        Layout.fillWidth: true; spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: blaze.serverPlatformVersionsError
                            color: blaze.themeDangerFg
                            font.family: blaze.monoFontFamily; font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                        TactileButton {
                            text: "Retry"; variant: "ghost"; fontSize: 9; implicitHeight: 28
                            onClicked: blaze.fetchServerPlatformVersions(createSrvModal.selectedBlankPlatform)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "SERVER RAM"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(newSrvRam.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                        }
                        OreSlider { id: newSrvRam; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096 }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { text: "SERVER ACCESS / CONNECTION MODE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            TactileButton {
                                Layout.fillWidth: true
                                text: "playit.gg"
                                variant: createSrvModal.selectedNetworkMode === "playit" ? "primary" : "ghost"
                                fontSize: 10; implicitHeight: 34
                                onClicked: createSrvModal.selectedNetworkMode = "playit"
                            }
                            TactileButton {
                                Layout.fillWidth: true
                                text: "Port Forwarding"
                                variant: createSrvModal.selectedNetworkMode === "port_forward" ? "primary" : "ghost"
                                fontSize: 10; implicitHeight: 34
                                onClicked: createSrvModal.selectedNetworkMode = "port_forward"
                            }
                            TactileButton {
                                Layout.fillWidth: true
                                text: "Localhost"
                                variant: createSrvModal.selectedNetworkMode === "localhost" ? "primary" : "ghost"
                                fontSize: 10; implicitHeight: 34
                                onClicked: createSrvModal.selectedNetworkMode = "localhost"
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: createSrvModal.selectedNetworkMode === "playit"
                                  ? "Free public Minecraft address (no router setup, hides your home IP). Full guide shown after creating."
                                  : (createSrvModal.selectedNetworkMode === "port_forward"
                                     ? "Direct router port forwarding (lowest ping, exposes your home IP). Security confirmation shown before creating."
                                     : "Private server for this PC (and same Wi-Fi/LAN). You can make it public anytime later.")
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                        }
                    }

                    OreCheck { id: newSrvEula; checked: true; text: "I agree to the Minecraft EULA" }

                    RowLayout {
                        Layout.fillWidth: true; Item { Layout.fillWidth: true }
                        TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: createSrvModal.close() }
                        TactileButton {
                            text: "Create Server"; variant: "emerald"; fontSize: 11; implicitWidth: 164
                            enabledButton: newSrvEula.checked &&
                                           !blaze.serverPlatformVersionsBusy &&
                                           (blaze.serverPlatformVersions || []).length > 0 &&
                                           newSrvVer.currentIndex >= 0 && newSrvVer.currentIndex < (blaze.serverPlatformVersions || []).length
                            onClicked: {
                                var chosenVer = (blaze.serverPlatformVersions || [])[newSrvVer.currentIndex] || ""
                                if (!chosenVer.length) return
                                var chosenPort = parseInt(newSrvPort.text) || 25565
                                var chosenMode = createSrvModal.selectedNetworkMode
                                var chosenPlat = createSrvModal.platformList[newSrvPlatCombo.currentIndex] || "Paper"
                                if (chosenMode === "port_forward") {
                                    root.pendingPortForwardAction = {
                                        kind: "create_blank",
                                        name: newSrvName.text,
                                        platform: chosenPlat,
                                        version: chosenVer,
                                        ramMb: Math.round(newSrvRam.value),
                                        port: chosenPort,
                                        eula: newSrvEula.checked
                                    }
                                    serverNetworkGuideModal.openPortForwardConsent(chosenPort)
                                    return
                                }
                                blaze.createServer(
                                    newSrvName.text,
                                    chosenPlat,
                                    chosenVer,
                                    Math.round(newSrvRam.value),
                                    chosenPort,
                                    newSrvEula.checked,
                                    chosenMode)
                                createSrvModal.close()
                                root.viewingServerDetail = true
                                root.activePane = "console"
                                root.refreshFilesTab()
                                root.refreshLogsTab()
                                if (!blaze.hideServerNetworkGuide) {
                                    serverNetworkGuideModal.openForMode(chosenMode, true, chosenPort, "")
                                }
                            }
                        }
                    }
                }

                // From Instance / Sync Mode
                ColumnLayout {
                    visible: createSrvModal.createMode !== "blank"
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10

                    Text {
                        text: "3-layer scanner automatically skips client-only mods (Modrinth tags, JAR manifests & known client list)."
                        color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                    }

                    RowLayout {
                        visible: createSrvModal.createMode === "instance"
                        Layout.fillWidth: true; spacing: 10
                        OreComboBox {
                            id: instPickerCombo; Layout.fillWidth: true; implicitHeight: 46
                            label: "SOURCE CLIENT INSTANCE"; model: createSrvModal.instanceLabels()
                            onActivated: function(idx) { createSrvModal.selectInstanceIndex(idx) }
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 220; spacing: 4
                            Text { text: "SERVER NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: instSrvNameField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: instSrvNameField.activeFocus }
                            }
                        }
                    }

                    RowLayout {
                        visible: createSrvModal.createMode === "instance"
                        Layout.fillWidth: true; spacing: 12
                        ColumnLayout {
                            Layout.preferredWidth: 110; spacing: 4
                            Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: instSrvPortField; Layout.fillWidth: true; implicitHeight: 34; text: "25565"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: instSrvPortField.activeFocus }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "SERVER RAM"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                Text { text: Math.round(instSrvRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                            OreSlider { id: instSrvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096 }
                        }
                    }

                    // World Selector Dropdown (with visible world icons)
                    ColumnLayout {
                        visible: createSrvModal.createMode === "instance"
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: "INSTALL WORLD FROM INSTANCE"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 10
                        }

                        Item {
                            id: instWorldSelectorBtn
                            Layout.fillWidth: true
                            implicitHeight: 44

                            Rectangle {
                                anchors.fill: parent
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusControl
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusControl
                                    color: instWorldBtnHover.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput
                                    border.color: (instWorldMenuPopup.opened || instWorldBtnHover.containsMouse) ? blaze.accentBright : blaze.themeBorder
                                    border.width: 1
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 12
                                spacing: 10

                                // Selected World Icon (28x28)
                                Rectangle {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    Layout.alignment: Qt.AlignVCenter
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 1
                                        color: "#141822"; border.color: blaze.themeBorder; border.width: 1; clip: true
                                        Image {
                                            visible: Boolean(createSrvModal.selectedWorldObj && createSrvModal.selectedWorldObj.hasIcon)
                                            anchors.fill: parent
                                            source: (createSrvModal.selectedWorldObj && createSrvModal.selectedWorldObj.hasIcon)
                                                    ? createSrvModal.selectedWorldObj.iconUrl : ""
                                            sourceSize: Qt.size(56, 56)
                                            smooth: false
                                            fillMode: Image.PreserveAspectCrop
                                        }
                                        Column {
                                            visible: !Boolean(createSrvModal.selectedWorldObj && createSrvModal.selectedWorldObj.hasIcon)
                                            anchors.fill: parent
                                            Rectangle { width: parent.width; height: 8; color: "#52BA47" }
                                            Rectangle { width: parent.width; height: 2; color: "#3A8F32" }
                                            Rectangle { width: parent.width; height: parent.height - 10; color: "#6E4C32" }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: createSrvModal.selectedWorldObj
                                              ? (createSrvModal.selectedWorldObj.displayName || createSrvModal.selectedWorldObj.folderName)
                                              : "New Blank World (Default)"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: createSrvModal.selectedWorldObj
                                              ? ((createSrvModal.selectedWorldObj.gameMode || "Survival") +
                                                 (createSrvModal.selectedWorldObj.playTime ? ("  |  " + createSrvModal.selectedWorldObj.playTime) : "") +
                                                 (createSrvModal.selectedWorldObj.lastPlayed ? ("  |  " + createSrvModal.selectedWorldObj.lastPlayed) : ""))
                                              : (createSrvModal.availableInstWorlds.length > 0
                                                 ? ("Generate a fresh world (" + createSrvModal.availableInstWorlds.length + " saved world" + (createSrvModal.availableInstWorlds.length === 1 ? "" : "s") + " available)")
                                                 : "Generate a fresh world (no saved worlds found in this instance)")
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Text {
                                    text: instWorldMenuPopup.opened ? "\u25B4" : "\u25BE"
                                    color: blaze.themeTextMuted
                                    font.pixelSize: 12
                                }
                            }

                            MouseArea {
                                id: instWorldBtnHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (instWorldMenuPopup.opened) instWorldMenuPopup.close()
                                    else instWorldMenuPopup.open()
                                }
                            }

                            Popup {
                                id: instWorldMenuPopup
                                y: instWorldSelectorBtn.height + 4
                                width: instWorldSelectorBtn.width
                                padding: 6
                                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                                background: Rectangle {
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: blaze.themeBgPopup
                                        border.color: blaze.themeBorderStrong
                                        border.width: 1
                                    }
                                }

                                contentItem: ListView {
                                    implicitHeight: Math.min(260, contentHeight)
                                    clip: true
                                    spacing: 4
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    model: {
                                        var items = [{ isBlank: true, folderName: "", displayName: "New Blank World (Default)", hasIcon: false, iconUrl: "", gameMode: "", playTime: "", lastPlayed: "" }]
                                        var ws = createSrvModal.availableInstWorlds || []
                                        for (var i = 0; i < ws.length; ++i) items.push(ws[i])
                                        return items
                                    }
                                    delegate: Rectangle {
                                        id: wOptRow
                                        width: ListView.view ? ListView.view.width : 400
                                        height: 44
                                        radius: blaze.themeRadiusSmall
                                        readonly property bool isSel: (modelData.folderName || "") === createSrvModal.selectedWorldFolder
                                        color: isSel ? blaze.accentTint : (wOptMa.containsMouse ? blaze.themeBgCardHover : "transparent")
                                        border.width: isSel ? 1 : 0
                                        border.color: blaze.accentBright

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 10
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 32
                                                Layout.preferredHeight: 32
                                                Layout.alignment: Qt.AlignVCenter
                                                color: blaze.themeBgFrame
                                                Rectangle {
                                                    anchors.fill: parent; anchors.margins: 1
                                                    color: "#141822"; border.color: blaze.themeBorder; border.width: 1; clip: true
                                                    Image {
                                                        visible: Boolean(modelData.hasIcon)
                                                        anchors.fill: parent
                                                        source: modelData.hasIcon ? modelData.iconUrl : ""
                                                        sourceSize: Qt.size(64, 64)
                                                        smooth: false
                                                        fillMode: Image.PreserveAspectCrop
                                                    }
                                                    Column {
                                                        visible: !Boolean(modelData.hasIcon)
                                                        anchors.fill: parent
                                                        Rectangle { width: parent.width; height: 9; color: "#52BA47" }
                                                        Rectangle { width: parent.width; height: 2; color: "#3A8F32" }
                                                        Rectangle { width: parent.width; height: parent.height - 11; color: "#6E4C32" }
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    text: modelData.displayName || modelData.folderName
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.uiFontFamily
                                                    font.pixelSize: 12
                                                    font.weight: isSel ? Font.DemiBold : Font.Medium
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    text: modelData.isBlank
                                                          ? "Generate a fresh world on first server start"
                                                          : ((modelData.gameMode || "Survival") +
                                                             (modelData.playTime ? ("  |  " + modelData.playTime) : "") +
                                                             (modelData.lastPlayed ? ("  |  " + modelData.lastPlayed) : ""))
                                                    color: blaze.themeTextMuted
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: wOptMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                createSrvModal.selectWorldByFolder(modelData.folderName || "")
                                                instWorldMenuPopup.close()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            implicitWidth: incBadgeTxt.implicitWidth + 14; implicitHeight: 26; radius: 4
                            color: "#15281F"; border.color: "#2F8A59"; border.width: 1
                            Text { id: incBadgeTxt; anchors.centerIn: parent; text: "Server Mods: " + createSrvModal.includeCount; color: "#6CF5A8"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                        }
                        Rectangle {
                            implicitWidth: skpBadgeTxt.implicitWidth + 14; implicitHeight: 26; radius: 4
                            color: "#2B2112"; border.color: "#B87A2A"; border.width: 1
                            Text { id: skpBadgeTxt; anchors.centerIn: parent; text: "Client-Only Skipped: " + createSrvModal.skippedCount; color: "#FFCA63"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                        }
                        TextField {
                            id: instModSearch; Layout.fillWidth: true; implicitHeight: 32
                            placeholderText: "Filter mods to review or override..."; placeholderTextColor: "#5E6578"
                            color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 11; leftPadding: 10
                            onTextChanged: createSrvModal.modFilterText = text
                            background: OreFieldBg { focused: instModSearch.activeFocus }
                        }
                        TactileButton { text: "Reset Auto"; variant: "ghost"; fontSize: 9; implicitHeight: 32; onClicked: createSrvModal.rebuildCheckedMap() }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        color: blaze.themeBgFrame
                        Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard; color: "#0C0F16"; border.color: blaze.themeBorder; border.width: 1 }

                        RowLayout {
                            visible: blaze.serverAnalysisBusy
                            anchors.centerIn: parent; spacing: 10
                            BlazeSpinner { size: 22 }
                            Text { text: "Inspecting mod JARs & Modrinth metadata..."; color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 12 }
                        }

                        Text {
                            visible: !blaze.serverAnalysisBusy && (blaze.serverInstanceAnalysis || []).length === 0
                            anchors.centerIn: parent
                            text: "No mods in this instance (will create a clean server for the instance's loader & version)."
                            color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                        }

                        ListView {
                            id: analysisList
                            visible: !blaze.serverAnalysisBusy
                            anchors.fill: parent; anchors.margins: 10; clip: true; spacing: 5
                            model: createSrvModal.filteredAnalysis()
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            delegate: Rectangle {
                                id: analysisRow
                                width: analysisList.width; height: 44; radius: 4
                                readonly property bool isChecked: Boolean(createSrvModal.checkedMap[modelData.fileName])
                                color: isChecked ? "#121A26" : "#161318"
                                border.color: isChecked ? "#273A55" : "#38282C"; border.width: 1

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                    Rectangle {
                                        width: 18; height: 18; radius: 3
                                        color: analysisRow.isChecked ? blaze.accentColor : "#191E2A"
                                        border.color: analysisRow.isChecked ? blaze.accentSoft : blaze.themeBorderStrong; border.width: 1
                                        Text { visible: analysisRow.isChecked; anchors.centerIn: parent; text: "x"; color: "#FFFFFF"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 1
                                        Text { text: modelData.displayName || modelData.fileName; color: analysisRow.isChecked ? blaze.themeTextPrimary : blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Text { text: (modelData.modId ? (modelData.modId + "  |  ") : "") + (modelData.reason || ""); color: modelData.clientOnly ? "#E6AE55" : "#7E89A3"; font.family: blaze.monoFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                    }
                                    Rectangle {
                                        implicitWidth: tagTxt.implicitWidth + 10; implicitHeight: 18; radius: 3
                                        color: modelData.clientOnly ? "#302312" : "#14291E"
                                        border.color: modelData.clientOnly ? "#B87A2A" : "#2D8053"; border.width: 1
                                        Text { id: tagTxt; anchors.centerIn: parent; text: modelData.clientOnly ? "CLIENT-ONLY" : "SERVER"; color: modelData.clientOnly ? "#FFCA63" : "#6CF5A8"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                    }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: createSrvModal.toggleFileChecked(modelData.fileName) }
                            }
                        }
                    }

                    RowLayout {
                        visible: createSrvModal.createMode === "instance"
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "ACCESS MODE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TactileButton {
                            text: "playit.gg"
                            variant: createSrvModal.selectedNetworkMode === "playit" ? "primary" : "ghost"
                            fontSize: 9; implicitHeight: 28
                            onClicked: createSrvModal.selectedNetworkMode = "playit"
                        }
                        TactileButton {
                            text: "Port Forwarding"
                            variant: createSrvModal.selectedNetworkMode === "port_forward" ? "primary" : "ghost"
                            fontSize: 9; implicitHeight: 28
                            onClicked: createSrvModal.selectedNetworkMode = "port_forward"
                        }
                        TactileButton {
                            text: "Localhost"
                            variant: createSrvModal.selectedNetworkMode === "localhost" ? "primary" : "ghost"
                            fontSize: 9; implicitHeight: 28
                            onClicked: createSrvModal.selectedNetworkMode = "localhost"
                        }
                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 14
                        OreCheck { id: instCopyConfigsCheck; checked: true; text: "Copy config/, defaultconfigs/, kubejs/ & scripts/" }
                        OreCheck { id: instEulaCheck; visible: createSrvModal.createMode === "instance"; checked: true; text: "Accept Minecraft EULA" }
                    }

                    OreCheck {
                        id: instAutoSyncCheck
                        visible: createSrvModal.createMode === "instance"
                        checked: true
                        text: "Auto-sync mods when I add or change mods in this instance"
                    }

                    RowLayout {
                        Layout.fillWidth: true; Item { Layout.fillWidth: true }
                        TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: createSrvModal.close() }
                        TactileButton {
                            text: createSrvModal.createMode === "sync" ? "Sync Server (Auto-Snapshot)" : "Create Dedicated Server"
                            variant: "emerald"; fontSize: 11; implicitWidth: 230
                            enabledButton: !blaze.serverAnalysisBusy &&
                                           (createSrvModal.createMode === "sync" || instEulaCheck.checked) &&
                                           createSrvModal.chosenInstId.length > 0
                            onClicked: {
                                var files = createSrvModal.selectedIncludedFiles()
                                if (createSrvModal.createMode === "sync") {
                                    blaze.syncSelectedServerFromSourceInstance(instCopyConfigsCheck.checked, files)
                                    createSrvModal.close()
                                } else {
                                    var chosenPort = parseInt(instSrvPortField.text) || 25565
                                    var chosenMode = createSrvModal.selectedNetworkMode
                                    if (chosenMode === "port_forward") {
                                        root.pendingPortForwardAction = {
                                            kind: "create_instance",
                                            instId: createSrvModal.chosenInstId,
                                            name: instSrvNameField.text,
                                            ramMb: Math.round(instSrvRamSlider.value),
                                            port: chosenPort,
                                            eula: instEulaCheck.checked,
                                            copyConfigs: instCopyConfigsCheck.checked,
                                            files: files,
                                            autoSync: instAutoSyncCheck.checked,
                                            worldFolder: createSrvModal.selectedWorldFolder
                                        }
                                        serverNetworkGuideModal.openPortForwardConsent(chosenPort)
                                        return
                                    }
                                    blaze.createServerFromInstance(
                                        createSrvModal.chosenInstId, instSrvNameField.text,
                                        Math.round(instSrvRamSlider.value), chosenPort,
                                        instEulaCheck.checked, instCopyConfigsCheck.checked, files, chosenMode,
                                        instAutoSyncCheck.checked, createSrvModal.selectedWorldFolder)
                                    root.viewingServerDetail = true
                                    root.activePane = "console"
                                    root.refreshFilesTab()
                                    root.refreshLogsTab()
                                    createSrvModal.close()
                                    if (!blaze.hideServerNetworkGuide) {
                                        serverNetworkGuideModal.openForMode(chosenMode, true, chosenPort, "")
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
