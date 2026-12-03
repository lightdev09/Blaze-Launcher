import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    // Two-level navigation inheriting HomeDashboardView -> HomeView -> InstanceContentBrowserView
    property bool viewingServerDetail: false
    property bool browsingServerHub: false
    property string activePane: "console" // "console", "content", "files", "logs", "snapshots"
    property bool confirmingHeroDelete: false
    property string contentSearch: ""

    // In-App Modrinth Server Hub Browser state
    property string hubQuery: ""
    property string hubSort: "downloads"
    property int hubPage: 1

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

    // Server Snapshots Git-style tab state (matching InstanceSnapshotsTab.qml)
    property string selectedSnapId: "__WORKING__"
    property string snapDiffSubTab: "content" // "content", "configs"
    property var snapWorkingDiff: ({})
    property var snapSelectedDiff: ({})

    function openCreateFromInstance(instanceId) {
        createSrvModal.openFromInstance(instanceId || "")
    }

    function openServerDetail(serverId) {
        confirmingHeroDelete = false
        browsingServerHub = false
        blaze.selectServer(serverId)
        viewingServerDetail = true
        activePane = "console"
        editingFileRelPath = ""
        filesCurrentDir = ""
        filesSearchQuery = ""
        refreshFilesTab()
        refreshLogsTab()
        refreshSnapshotsTab()
    }

    function openServerHubBrowser() {
        hubQuery = ""
        hubSort = "downloads"
        hubPage = 1
        browsingServerHub = true
        blaze.searchServerHub("", hubSort, 1)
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

    function refreshSnapshotsTab() {
        blaze.refreshServerSnapshots()
        snapWorkingDiff = blaze.computeServerSnapshotDiff("__WORKING__")
        var snaps = blaze.serverSnapshots || []
        if (snaps.length === 0) {
            selectedSnapId = "__WORKING__"
            snapSelectedDiff = snapWorkingDiff
        } else {
            if (selectedSnapId !== "__WORKING__") {
                var found = false
                for (var i = 0; i < snaps.length; ++i) {
                    if (snaps[i].id === selectedSnapId) { found = true; break }
                }
                if (!found) selectedSnapId = snaps[0].id
            }
            snapSelectedDiff = (selectedSnapId === "__WORKING__")
                               ? snapWorkingDiff
                               : blaze.computeServerSnapshotDiff(selectedSnapId)
        }
    }

    function selectSnapshotItem(sid) {
        selectedSnapId = sid
        snapSelectedDiff = (sid === "__WORKING__")
                           ? snapWorkingDiff
                           : blaze.computeServerSnapshotDiff(sid)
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
            if (String(it.displayName || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.fileName || "").toLowerCase().indexOf(q) >= 0) {
                out.push(it)
            }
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
            }
        }
        function onServerSnapshotsChanged() {
            if (root.activePane === "snapshots" && !blaze.serverSnapshotsBusy) {
                root.snapWorkingDiff = blaze.computeServerSnapshotDiff("__WORKING__")
                if (root.selectedSnapId === "__WORKING__") {
                    root.snapSelectedDiff = root.snapWorkingDiff
                } else {
                    root.snapSelectedDiff = blaze.computeServerSnapshotDiff(root.selectedSnapId)
                }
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
                if (stp.tabId === "content") blaze.refreshSelectedServerContent()
                else if (stp.tabId === "files") root.refreshFilesTab()
                else if (stp.tabId === "logs") root.refreshLogsTab()
                else if (stp.tabId === "snapshots") root.refreshSnapshotsTab()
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

                    // 64x64 Server Icon (clickable to change)
                    Rectangle {
                        Layout.alignment: Qt.AlignTop
                        width: 68; height: 68
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2; color: "#090B10"
                            border.color: icoMa.containsMouse ? blaze.accentSoft : blaze.themeBorderStrong
                            border.width: 1
                            Image {
                                anchors.fill: parent; anchors.margins: 1
                                source: blaze.selectedServerConfig.iconUrl || ""
                                smooth: false
                                fillMode: Image.PreserveAspectCrop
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
                        ToolTip.text: "Click to change server-icon.png (64x64)"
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

                        // Address + Copy Icon Button (Mockup #2)
                        RowLayout {
                            spacing: 8
                            Text {
                                text: "localhost:" + (blaze.selectedServerConfig.port || 25565)
                                color: blaze.serverRunning ? "#5AF094" : blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                            Rectangle {
                                width: 24; height: 22; radius: 4
                                color: copyAddrMa.containsMouse ? blaze.themeBgCardHover : "#141824"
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
                                    onClicked: blaze.copyToClipboard("localhost:" + (blaze.selectedServerConfig.port || 25565))
                                }
                                ToolTip.visible: copyAddrMa.containsMouse
                                ToolTip.delay: 250
                                ToolTip.text: "Copy server address"
                            }
                        }
                    }

                    // Top-Right: [ Settings ] + [ ... ] (Mockup #2 + HomeView.qml)
                    ColumnLayout {
                        Layout.alignment: Qt.AlignTop
                        spacing: 8

                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            spacing: 6

                            TactileButton {
                                text: "Settings"
                                iconKind: "gear"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 36
                                onClicked: serverSettingsModal.openSection("general")
                            }

                            Item {
                                implicitWidth: 36; implicitHeight: 36
                                TactileButton {
                                    id: srvDotsBtn
                                    anchors.fill: parent
                                    text: ""
                                    iconKind: "dots"
                                    variant: "ghost"
                                    implicitHeight: 36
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

                        // Primary Start / Stop CTA (like Play button in HomeView.qml)
                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            spacing: 6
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
                        }
                    }
                }

                // Live Telemetry Bar when running
                Rectangle {
                    visible: blaze.serverRunning
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: 4
                    color: "#0C1018"
                    border.color: blaze.serverTelemetry.ready ? "#2A6B48" : "#5D4B21"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 18
                        RowLayout {
                            spacing: 6
                            Rectangle { width: 8; height: 8; radius: 4; color: blaze.serverTelemetry.ready ? "#3BE382" : "#FFCA63" }
                            Text {
                                text: blaze.serverTelemetry.ready ? "ONLINE" : "STARTING"
                                color: blaze.serverTelemetry.ready ? "#5AF094" : "#FFCA63"
                                font.family: blaze.pixelFontFamily; font.pixelSize: 9
                            }
                        }
                        Text { text: "RAM " + (blaze.serverTelemetry.ramMb || 0) + " / " + (blaze.serverTelemetry.maxRamMb || 4096) + " MB"; color: "#D4DAE8"; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
                        Text { text: "CPU " + Number(blaze.serverTelemetry.cpuPercent || 0).toFixed(1) + "%"; color: "#D4DAE8"; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
                        Text { text: "PLAYERS " + (blaze.serverTelemetry.onlineCount || 0) + " / " + (blaze.serverTelemetry.maxPlayers || 20); color: "#8BE9FD"; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
                        Item { Layout.fillWidth: true }
                        Text { text: "UPTIME " + (blaze.serverTelemetry.uptimeText || "0m 00s"); color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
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
                    enabled: blaze.serverRunning
                    placeholderText: blaze.serverRunning
                                     ? "Send command (op " + blaze.accountName + ", whitelist add <name>, gamemode creative, stop)..."
                                     : "Start the server to type console commands..."
                    placeholderTextColor: "#62687A"; color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 14
                    onAccepted: {
                        if (text.trim().length > 0) { blaze.sendServerCommand(text); text = "" }
                    }
                    background: OreFieldBg { focused: cmdInput.activeFocus }
                }
                TactileButton {
                    text: "Send"; variant: "primary"; fontSize: 11; implicitWidth: 96; implicitHeight: 40
                    enabledButton: blaze.serverRunning && cmdInput.text.trim().length > 0
                    onClicked: { blaze.sendServerCommand(cmdInput.text); cmdInput.text = "" }
                }
                TactileButton {
                    text: "Clear"; variant: "ghost"; fontSize: 11; implicitHeight: 40
                    onClicked: blaze.clearServerLogs()
                }
            }
        }

        // =====================================================================
        // TAB 2: Plugins / Mods Manager
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "content"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: contentFilterField
                    Layout.fillWidth: true; implicitHeight: 38
                    placeholderText: "Filter installed server " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + "..."
                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 12
                    onTextChanged: root.contentSearch = text
                    background: OreFieldBg { focused: contentFilterField.activeFocus }
                }
                TactileButton {
                    text: "+ Add"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 38
                    ToolTip.visible: isHovered
                    ToolTip.delay: 250
                    ToolTip.text: blaze.selectedServerConfig.isPlugin
                                  ? "Browse and install Modrinth Plugins inside Blaze Launcher"
                                  : "Browse and install Modrinth Server Mods inside Blaze Launcher"
                    onClicked: root.openServerHubBrowser()
                }
                TactileButton { text: "+ Add JAR"; variant: "ghost"; fontSize: 10; implicitHeight: 38; onClicked: serverJarPicker.open() }
                TactileButton {
                    visible: Boolean(blaze.selectedServerConfig.sourceInstanceId)
                    text: "Sync from Instance"; variant: "emerald"; fontSize: 10; implicitHeight: 38
                    enabledButton: !blaze.serverRunning && !blaze.serverBusy
                    onClicked: createSrvModal.openForSync()
                }
                TactileButton {
                    text: "Open Folder"; variant: "ghost"; fontSize: 10; implicitHeight: 38
                    onClicked: blaze.openServerSubfolder(blaze.selectedServerConfig.isPlugin ? "plugins" : "mods")
                }
                TactileButton { text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 38; onClicked: blaze.refreshSelectedServerContent() }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }
                Text {
                    visible: root.filteredServerContent().length === 0
                    anchors.centerIn: parent
                    text: "No server " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " found. Click '+ Add' to browse Modrinth or '+ Add JAR' to import locally."
                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 13
                }
                ListView {
                    id: srvContentList
                    anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 6
                    model: root.filteredServerContent()
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    delegate: Rectangle {
                        width: srvContentList.width; height: 48; radius: 5
                        color: modelData.enabled ? "#111622" : "#101218"
                        border.color: modelData.enabled ? "#253048" : "#1D202B"; border.width: 1
                        opacity: modelData.enabled ? 1.0 : 0.65
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: modelData.displayName || modelData.fileName; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: (modelData.sizeKb || 0) + " KB  |  " + (modelData.enabled ? "Enabled" : "Disabled"); color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10 }
                            }
                            TactileButton {
                                text: modelData.enabled ? "Disable" : "Enable"
                                variant: modelData.enabled ? "ghost" : "emerald"; fontSize: 9; implicitHeight: 28
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                onClicked: blaze.toggleServerContentItem(modelData.fileName)
                            }
                            TactileButton {
                                text: "Remove"; variant: "danger"; fontSize: 9; implicitHeight: 28
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                onClicked: blaze.deleteServerContentItem(modelData.fileName)
                            }
                        }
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
                                color: modelData.isDir ? "#F0C36D" : blaze.themeTextPrimary
                                font.family: blaze.monoFontFamily; font.pixelSize: 12
                                elide: Text.ElideRight; Layout.fillWidth: true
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

                            // Row 3-dot Menu (Edit / Open / Delete) matching HomeView.qml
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
                                    width: 196; padding: 6
                                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                    background: Rectangle {
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                            color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                        }
                                    }
                                    contentItem: Item {
                                        implicitWidth: 184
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
        // TAB 5: Server Snapshots (Strictly inherits InstanceSnapshotsTab.qml 2-Column Git Layout!)
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "snapshots"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // Top summary bar matching InstanceSnapshotsTab.qml
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: (blaze.serverSnapshots ? blaze.serverSnapshots.length : 0) +
                          ((blaze.serverSnapshots && blaze.serverSnapshots.length === 1) ? " snapshot" : " snapshots") +
                          "  |  " + (blaze.serverSnapshotsStorageLabel || "0 B")
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    Layout.fillWidth: true
                }
                TactileButton {
                    visible: !blaze.serverSnapshots || blaze.serverSnapshots.length === 0
                    text: "+ Create Snapshot"
                    variant: "primary"; fontSize: 10; implicitHeight: 34
                    enabledButton: !blaze.serverSnapshotsBusy
                    onClicked: { srvCommitMsgField.text = ""; srvCommitSnapPopup.open() }
                }
                TactileButton {
                    text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                    onClicked: root.refreshSnapshotsTab()
                }
            }

            // 2-Column Git Snapshots Workspace (Left: Working Tree + Commits, Right: Diff Viewer)
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // Left Sidebar (268px, exact InstanceSnapshotsTab.qml look)
                Rectangle {
                    Layout.preferredWidth: 268
                    Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                    }

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 10

                        Text { text: "WORKING TREE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }

                        // Current Changes Card
                        Rectangle {
                            id: wtCard
                            Layout.fillWidth: true
                            implicitHeight: 54
                            color: blaze.themeBgFrame
                            readonly property bool isSel: root.selectedSnapId === "__WORKING__"
                            readonly property bool isDirty: Boolean(root.snapWorkingDiff && root.snapWorkingDiff.hasChanges)
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusControl
                                color: wtCard.isSel ? blaze.accentTint : (wtMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput)
                                border.color: wtCard.isSel ? blaze.accentColor : blaze.themeBorder; border.width: 1
                            }
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 10; spacing: 3
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Current Changes"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                    Rectangle {
                                        implicitWidth: wtStTxt.implicitWidth + 10; implicitHeight: 16; radius: blaze.themeRadiusSmall
                                        color: wtCard.isDirty ? "#302312" : "#12291C"
                                        border.color: wtCard.isDirty ? "#D99B2B" : "#29D66B"; border.width: 1
                                        Text {
                                            id: wtStTxt; anchors.centerIn: parent
                                            text: wtCard.isDirty ? "MODIFIED" : "CLEAN"
                                            color: wtCard.isDirty ? "#FFCA63" : "#5AF094"
                                            font.family: blaze.pixelFontFamily; font.pixelSize: 7
                                        }
                                    }
                                }
                                Text {
                                    text: (!blaze.serverSnapshots || blaze.serverSnapshots.length === 0)
                                          ? "No initial snapshot yet"
                                          : (wtCard.isDirty ? "Uncommitted server edits" : "Matches latest HEAD snapshot")
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                            MouseArea {
                                id: wtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectSnapshotItem("__WORKING__")
                            }
                        }

                        Text { text: "SNAPSHOT COMMITS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }

                        ListView {
                            id: srvSnapCommitList
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                            model: blaze.serverSnapshots
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            delegate: Rectangle {
                                id: scCard
                                width: srvSnapCommitList.width
                                height: 72
                                color: blaze.themeBgFrame
                                readonly property bool isSel: root.selectedSnapId === modelData.id

                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusControl
                                    color: scCard.isSel ? blaze.accentTint : (scMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgInput)
                                    border.color: scCard.isSel ? blaze.accentColor : blaze.themeBorder; border.width: 1
                                }

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Text {
                                            text: modelData.label || "Snapshot"
                                            color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                                            elide: Text.ElideRight; Layout.fillWidth: true
                                        }
                                        Item {
                                            implicitWidth: 26; implicitHeight: 24
                                            TactileButton {
                                                id: scDots; anchors.fill: parent; text: ""; iconKind: "dots"; variant: "ghost"; implicitHeight: 24
                                                onClicked: scPop.open()
                                            }
                                            Popup {
                                                id: scPop
                                                x: scDots.width - width; y: scDots.height + 4
                                                width: 180; padding: 6
                                                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                                background: Rectangle {
                                                    color: blaze.themeBgFrame
                                                    Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard; color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1 }
                                                }
                                                contentItem: Item {
                                                    implicitWidth: 168; implicitHeight: scPopCol.implicitHeight
                                                    ColumnLayout {
                                                        id: scPopCol; anchors.fill: parent; spacing: 2
                                                        MenuRowItem {
                                                            label: "Restore Snapshot"
                                                            onTriggered: { scPop.close(); blaze.rollbackServerSnapshot(modelData.id) }
                                                        }
                                                        MenuRowItem {
                                                            label: "Delete Snapshot"
                                                            danger: true
                                                            onTriggered: { scPop.close(); blaze.deleteServerSnapshot(modelData.id) }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        spacing: 5
                                        Rectangle {
                                            visible: Boolean(modelData.isHead)
                                            implicitWidth: 36; implicitHeight: 15; radius: blaze.themeRadiusSmall; color: blaze.accentColor
                                            Text { anchors.centerIn: parent; text: "HEAD"; color: "#FFFFFF"; font.family: blaze.pixelFontFamily; font.pixelSize: 7 }
                                        }
                                        Rectangle {
                                            visible: Boolean(modelData.isAuto)
                                            implicitWidth: 36; implicitHeight: 15; radius: blaze.themeRadiusSmall; color: "#28334A"
                                            Text { anchors.centerIn: parent; text: "AUTO"; color: "#9CB4E0"; font.family: blaze.pixelFontFamily; font.pixelSize: 7 }
                                        }
                                        Text {
                                            text: modelData.createdAt || ""
                                            color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 9; elide: Text.ElideRight; Layout.fillWidth: true
                                        }
                                    }
                                    Text {
                                        text: (modelData.modCount || 0) + " mods/plugins  |  " + (modelData.configCount || 0) + " configs"
                                        color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 9
                                    }
                                }

                                MouseArea {
                                    id: scMa; anchors.fill: parent; anchors.rightMargin: 38; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectSnapshotItem(modelData.id)
                                }
                            }
                        }
                    }
                }

                // Right Diff Panel (matching InstanceSnapshotsTab.qml!)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                    }

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 16; spacing: 12

                        // Commit / Working Tree Header
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text {
                                    text: root.selectedSnapId === "__WORKING__"
                                          ? "Current Working Tree Changes"
                                          : (root.snapSelectedDiff.targetLabel || "Snapshot Details")
                                    color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13
                                }
                                Text {
                                    text: root.selectedSnapId === "__WORKING__"
                                          ? "Comparing live server files against latest HEAD snapshot"
                                          : ("Diff from " + (root.snapSelectedDiff.baseLabel || "initial state"))
                                    color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10
                                }
                            }
                            TactileButton {
                                visible: root.selectedSnapId === "__WORKING__" &&
                                         ((!blaze.serverSnapshots || blaze.serverSnapshots.length === 0) || Boolean(root.snapWorkingDiff && root.snapWorkingDiff.hasChanges))
                                text: (!blaze.serverSnapshots || blaze.serverSnapshots.length === 0) ? "+ Create Initial Snapshot" : "Commit Changes"
                                variant: "primary"; fontSize: 10; implicitHeight: 34
                                enabledButton: !blaze.serverSnapshotsBusy
                                onClicked: { srvCommitMsgField.text = ""; srvCommitSnapPopup.open() }
                            }
                            TactileButton {
                                visible: root.selectedSnapId !== "__WORKING__"
                                text: "Restore This Snapshot"
                                variant: "emerald"; fontSize: 10; implicitHeight: 34
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverSnapshotsBusy
                                onClicked: blaze.rollbackServerSnapshot(root.selectedSnapId)
                            }
                        }

                        // Sub-tabs: Mods & Runtime vs Configs & Scripts
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            TactileButton {
                                text: "Mods / Plugins & Runtime (" + (((root.snapSelectedDiff.modDiffs || []).length) + ((root.snapSelectedDiff.runtimeDiffs || []).length)) + ")"
                                variant: root.snapDiffSubTab === "content" ? "primary" : "ghost"
                                fontSize: 10; implicitHeight: 32
                                onClicked: root.snapDiffSubTab = "content"
                            }
                            TactileButton {
                                text: "Configs & Files (" + ((root.snapSelectedDiff.fileDiffs || []).length) + ")"
                                variant: root.snapDiffSubTab === "configs" ? "primary" : "ghost"
                                fontSize: 10; implicitHeight: 32
                                onClicked: root.snapDiffSubTab = "configs"
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // Diff rows list
                        ScrollView {
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                            contentWidth: availableWidth

                            ColumnLayout {
                                width: parent.width - 8
                                spacing: 6

                                // Empty diff notice
                                Text {
                                    visible: (root.snapDiffSubTab === "content" &&
                                              ((root.snapSelectedDiff.modDiffs || []).length === 0) &&
                                              ((root.snapSelectedDiff.runtimeDiffs || []).length === 0)) ||
                                             (root.snapDiffSubTab === "configs" &&
                                              ((root.snapSelectedDiff.fileDiffs || []).length === 0))
                                    text: root.selectedSnapId === "__WORKING__"
                                          ? ((!blaze.serverSnapshots || blaze.serverSnapshots.length === 0)
                                             ? "Create your first server snapshot to track changes to mods/plugins, server.properties, ops.json, whitelist.json, and configs."
                                             : "Working tree is clean — no changes in this category since HEAD.")
                                          : "No changes recorded in this category for this snapshot."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                                    wrapMode: Text.WordWrap; Layout.fillWidth: true
                                }

                                // Runtime diffs
                                Repeater {
                                    model: root.snapDiffSubTab === "content" ? (root.snapSelectedDiff.runtimeDiffs || []) : []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 36; radius: blaze.themeRadiusControl
                                        color: "#111622"; border.color: "#22304A"; border.width: 1
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                            Rectangle { implicitWidth: 56; implicitHeight: 18; radius: 3; color: "#1B2E4B"; Text { anchors.centerIn: parent; text: "RUNTIME"; color: "#8BE9FD"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 } }
                                            Text { text: modelData.label; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12 }
                                            Text { text: (modelData.oldValue ? (modelData.oldValue + " -> ") : "") + (modelData.newValue || ""); color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                                        }
                                    }
                                }

                                // Mod / Plugin diffs
                                Repeater {
                                    model: root.snapDiffSubTab === "content" ? (root.snapSelectedDiff.modDiffs || []) : []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 38; radius: blaze.themeRadiusControl
                                        color: "#111622"; border.color: "#1E2638"; border.width: 1
                                        readonly property string st: String(modelData.status || "").toUpperCase()
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                            Rectangle {
                                                implicitWidth: 62; implicitHeight: 18; radius: 3
                                                color: st === "ADDED" ? "#132B1D" : (st === "REMOVED" ? "#331419" : "#2E2312")
                                                Text {
                                                    anchors.centerIn: parent; text: st
                                                    color: st === "ADDED" ? "#5AF094" : (st === "REMOVED" ? "#FF7C88" : "#FFCA63")
                                                    font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                                }
                                            }
                                            Text { text: modelData.displayName || modelData.newFile || modelData.oldFile; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
                                            Text { text: modelData.newVersion || modelData.oldVersion || ""; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10 }
                                        }
                                    }
                                }

                                // Config / server.properties file diffs
                                Repeater {
                                    model: root.snapDiffSubTab === "configs" ? (root.snapSelectedDiff.fileDiffs || []) : []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 36; radius: blaze.themeRadiusControl
                                        color: "#111622"; border.color: "#1E2638"; border.width: 1
                                        readonly property string st: String(modelData.status || "").toUpperCase()
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                            Rectangle {
                                                implicitWidth: 68; implicitHeight: 18; radius: 3
                                                color: st === "ADDED" ? "#132B1D" : (st === "REMOVED" ? "#331419" : "#2E2312")
                                                Text {
                                                    anchors.centerIn: parent; text: st
                                                    color: st === "ADDED" ? "#5AF094" : (st === "REMOVED" ? "#FF7C88" : "#FFCA63")
                                                    font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                                }
                                            }
                                            Text { text: modelData.relPath; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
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
                    text: "Filtered for " + (blaze.selectedServerConfig.platform || "") + " " + (blaze.selectedServerConfig.mcVersion || "") + "  |  " + blaze.serverHubTotalHits + " compatible projects"
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }
        }

        // Search + Sort Bar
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
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1)
                }
                background: OreFieldBg { focused: hubSearchInput.activeFocus }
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
                    root.hubPage = 1
                    blaze.searchServerHub(hubSearchInput.text, root.hubSort, 1)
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
                    blaze.searchServerHub(root.hubQuery, root.hubSort, 1)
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

            Text {
                visible: !blaze.serverHubBusy && (blaze.serverHubResults || []).length === 0
                anchors.centerIn: parent
                text: "No compatible Modrinth projects found for your search."
                color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 13
            }

            ListView {
                id: srvHubListView
                visible: !blaze.serverHubBusy
                anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 8
                model: blaze.serverHubResults
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    width: srvHubListView.width
                    height: 78
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorder; border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 14

                        Rectangle {
                            width: 52; height: 52; radius: blaze.themeRadiusControl
                            color: "#0C1018"; border.color: blaze.themeBorder; border.width: 1
                            Image {
                                anchors.fill: parent; anchors.margins: 2
                                source: modelData.iconUrl || ""
                                asynchronous: true
                                fillMode: Image.PreserveAspectFit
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
                            onClicked: blaze.installServerHubProject(modelData.projectId, modelData.title, modelData.slug, modelData.iconUrl)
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
                onClicked: { root.hubPage--; blaze.searchServerHub(root.hubQuery, root.hubSort, root.hubPage) }
            }
            Text {
                text: "Page " + root.hubPage + " of " + Math.max(1, Math.ceil((blaze.serverHubTotalHits || 1) / 20))
                color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11
            }
            TactileButton {
                text: "Next"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                enabledButton: !blaze.serverHubBusy && (root.hubPage * 20) < (blaze.serverHubTotalHits || 0)
                onClicked: { root.hubPage++; blaze.searchServerHub(root.hubQuery, root.hubSort, root.hubPage) }
            }
            Item { Layout.fillWidth: true }
        }
    }

    // Commit / Create Server Snapshot Modal
    Popup {
        id: srvCommitSnapPopup
        anchors.centerIn: Overlay.overlay
        width: 460
        height: 210
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: "#C0050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard; color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1 }
        }
        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 20; spacing: 12
                Text {
                    text: (!blaze.serverSnapshots || blaze.serverSnapshots.length === 0) ? "Create Initial Server Snapshot" : "Commit Server Changes"
                    color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 14
                }
                Text { text: "COMMIT MESSAGE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
                TextField {
                    id: srvCommitMsgField; Layout.fillWidth: true; implicitHeight: 38
                    placeholderText: "e.g. Installed LuckPerms & configured spawn protection..."
                    placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 12
                    background: OreFieldBg { focused: srvCommitMsgField.activeFocus }
                }
                RowLayout {
                    Layout.fillWidth: true; Item { Layout.fillWidth: true }
                    TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 10; onClicked: srvCommitSnapPopup.close() }
                    TactileButton {
                        text: "Commit Snapshot"; variant: "emerald"; fontSize: 10; implicitWidth: 156
                        onClicked: {
                            blaze.createServerSnapshot(srvCommitMsgField.text)
                            srvCommitSnapPopup.close()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // SERVER SETTINGS MODAL (Rich MOTD Editor + Full server.properties + JVM + Players)
    // =========================================================================
    ServerSettingsModal {
        id: serverSettingsModal
    }

    // =========================================================================
    // UNIFIED CREATE / HOST FROM INSTANCE / SYNC MODAL
    // =========================================================================
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: createMode === "blank" ? 540 : 720
        height: createMode === "blank" ? (blankModeCol.implicitHeight + 144) : 650
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string createMode: "blank" // "blank", "instance", "sync"
        readonly property var platformList: ["Paper", "Purpur", "Vanilla", "Fabric", "Quilt", "Forge", "NeoForge"]
        property string chosenInstId: ""
        property string modFilterText: ""
        property var checkedMap: ({})
        property int includeCount: 0
        property int skippedCount: 0

        function resetBlankFields() {
            newSrvName.text = "Survival Server"
            newSrvPort.text = "25565"
            newSrvRam.value = 4096
            newSrvEula.checked = true
            newSrvPlatCombo.currentIndex = 0
            var idx = blaze.versionOptions.indexOf("1.21.4")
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

        function selectInstanceIndex(idx) {
            var arr = blaze.instances || []
            if (idx < 0 || idx >= arr.length) return
            var inst = arr[idx]
            chosenInstId = inst.id
            if (createMode === "instance") instSrvNameField.text = (inst.name || "Modded") + " Server"
            blaze.analyzeInstanceForServer(inst.id)
        }

        function switchToInstanceMode(targetInstId) {
            createMode = "instance"
            modFilterText = ""; instModSearch.text = ""
            instSrvPortField.text = "25565"; instSrvRamSlider.value = 4096
            instCopyConfigsCheck.checked = true; instEulaCheck.checked = true
            var arr = blaze.instances || []
            var pickIdx = 0
            if (targetInstId && targetInstId.length > 0) {
                for (var i = 0; i < arr.length; ++i) {
                    if (arr[i].id === targetInstId) { pickIdx = i; break }
                }
            }
            instPickerCombo.currentIndex = pickIdx
            selectInstanceIndex(pickIdx)
        }

        function openBlank() { createMode = "blank"; resetBlankFields(); open() }
        function openFromInstance(targetInstId) { resetBlankFields(); open(); switchToInstanceMode(targetInstId || "") }
        function openForSync() {
            createMode = "sync"; modFilterText = ""; instModSearch.text = ""; instCopyConfigsCheck.checked = true
            chosenInstId = blaze.selectedServerConfig.sourceInstanceId || ""
            open()
            if (chosenInstId.length > 0) blaze.analyzeInstanceForServer(chosenInstId)
        }

        Connections {
            target: blaze
            function onServerAnalysisChanged() { if (!blaze.serverAnalysisBusy) createSrvModal.rebuildCheckedMap() }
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
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        OreComboBox { id: newSrvVer; Layout.fillWidth: true; implicitHeight: 46; label: "MINECRAFT VERSION"; model: blaze.versionOptions }
                        ColumnLayout {
                            Layout.preferredWidth: 128; spacing: 4
                            Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: newSrvPort; Layout.fillWidth: true; implicitHeight: 36; text: "25565"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: newSrvPort.activeFocus }
                            }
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

                    OreCheck { id: newSrvEula; checked: true; text: "I agree to the Minecraft EULA" }

                    RowLayout {
                        Layout.fillWidth: true; Item { Layout.fillWidth: true }
                        TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: createSrvModal.close() }
                        TactileButton {
                            text: "Create Server"; variant: "emerald"; fontSize: 11; enabledButton: newSrvEula.checked; implicitWidth: 164
                            onClicked: {
                                blaze.createServer(
                                    newSrvName.text,
                                    createSrvModal.platformList[newSrvPlatCombo.currentIndex] || "Paper",
                                    newSrvVer.currentText,
                                    Math.round(newSrvRam.value),
                                    parseInt(newSrvPort.text) || 25565,
                                    newSrvEula.checked)
                                createSrvModal.close()
                                root.viewingServerDetail = true
                                root.activePane = "console"
                                root.refreshFilesTab()
                                root.refreshLogsTab()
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
                        Layout.fillWidth: true; spacing: 14
                        OreCheck { id: instCopyConfigsCheck; checked: true; text: "Copy config/, defaultconfigs/, kubejs/ & scripts/" }
                        OreCheck { id: instEulaCheck; visible: createSrvModal.createMode === "instance"; checked: true; text: "Accept Minecraft EULA" }
                    }

                    RowLayout {
                        Layout.fillWidth: true; Item { Layout.fillWidth: true }
                        TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: createSrvModal.close() }
                        TactileButton {
                            text: createSrvModal.createMode === "sync" ? "Sync Server (Auto-Snapshot)" : "Create Dedicated Server"
                            variant: "emerald"; fontSize: 11; implicitWidth: 230
                            enabledButton: !blaze.serverAnalysisBusy && (createSrvModal.createMode === "sync" || instEulaCheck.checked) && createSrvModal.chosenInstId.length > 0
                            onClicked: {
                                var files = createSrvModal.selectedIncludedFiles()
                                if (createSrvModal.createMode === "sync") {
                                    blaze.syncSelectedServerFromSourceInstance(instCopyConfigsCheck.checked, files)
                                } else {
                                    blaze.createServerFromInstance(
                                        createSrvModal.chosenInstId, instSrvNameField.text,
                                        Math.round(instSrvRamSlider.value), parseInt(instSrvPortField.text) || 25565,
                                        instEulaCheck.checked, instCopyConfigsCheck.checked, files)
                                    root.viewingServerDetail = true
                                    root.activePane = "console"
                                    root.refreshFilesTab()
                                    root.refreshLogsTab()
                                }
                                createSrvModal.close()
                            }
                        }
                    }
                }
            }
        }
    }
}
