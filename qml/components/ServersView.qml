import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    // Two-level navigation inheriting HomeDashboardView -> HomeView
    property bool viewingServerDetail: false
    property string activePane: "console" // "console", "content", "files", "logs", "snapshots"
    property bool confirmingHeroDelete: false
    property string contentSearch: ""

    // Server Files tab state
    property string filesCurrentDir: ""
    property var serverFilesList: []
    property string editingFileRelPath: ""
    property bool creatingFolderInline: false

    // Server Logs tab state
    property var serverLogFilesList: []
    property string selectedLogFile: ""
    property string selectedLogContent: ""
    property string logSearchText: ""

    function openCreateFromInstance(instanceId) {
        createSrvModal.openFromInstance(instanceId || "")
    }

    function openServerDetail(serverId) {
        confirmingHeroDelete = false
        blaze.selectServer(serverId)
        viewingServerDetail = true
        activePane = "console"
        editingFileRelPath = ""
        filesCurrentDir = ""
        refreshFilesTab()
        refreshLogsTab()
    }

    function refreshFilesTab() {
        if (!blaze.selectedServerConfig || !blaze.selectedServerConfig.id) {
            serverFilesList = []
            return
        }
        serverFilesList = blaze.listServerFiles(filesCurrentDir)
    }

    function navigateFilesUp() {
        if (!filesCurrentDir.length) return
        var idx = filesCurrentDir.lastIndexOf("/")
        filesCurrentDir = idx >= 0 ? filesCurrentDir.slice(0, idx) : ""
        editingFileRelPath = ""
        refreshFilesTab()
    }

    function openServerFile(item) {
        if (item.isDir) {
            filesCurrentDir = item.relPath
            editingFileRelPath = ""
            refreshFilesTab()
        } else if (item.isText) {
            editingFileRelPath = item.relPath
            fileEditorArea.text = blaze.readServerTextFile(item.relPath)
        } else {
            blaze.openServerPathInOs(item.relPath)
        }
    }

    function refreshLogsTab() {
        if (!blaze.selectedServerConfig || !blaze.selectedServerConfig.id) {
            serverLogFilesList = []
            selectedLogFile = ""
            selectedLogContent = ""
            return
        }
        var list = blaze.listServerLogFiles()
        serverLogFilesList = list
        if (list.length > 0) {
            var keep = false
            for (var i = 0; i < list.length; ++i) {
                if (list[i].name === selectedLogFile) { keep = true; break }
            }
            if (!keep) selectedLogFile = list[0].name
            selectedLogContent = blaze.readServerLogFile(selectedLogFile)
        } else {
            selectedLogFile = ""
            selectedLogContent = ""
        }
    }

    function filteredLogDisplay() {
        var raw = selectedLogContent || ""
        var q = logSearchText.trim().toLowerCase()
        if (!q.length) return raw
        var lines = raw.split("\n")
        var out = []
        for (var i = 0; i < lines.length; ++i) {
            if (lines[i].toLowerCase().indexOf(q) >= 0) out.push(lines[i])
        }
        return out.join("\n")
    }

    function openModrinthForServer() {
        var c = blaze.selectedServerConfig || {}
        var plat = String(c.platform || "paper").toLowerCase()
        var ver = encodeURIComponent(String(c.mcVersion || ""))
        var url = "https://modrinth.com/plugins"
        if (c.isPlugin) {
            url = "https://modrinth.com/plugins?g=categories:" + encodeURIComponent(plat) + (ver.length ? ("&v=" + ver) : "")
        } else if (c.isModded) {
            url = "https://modrinth.com/mods?g=categories:" + encodeURIComponent(plat) +
                  (ver.length ? ("&v=" + ver) : "") +
                  "&e=server_side:required&e=server_side:optional"
        } else {
            url = "https://modrinth.com/datapacks" + (ver.length ? ("?v=" + ver) : "")
        }
        blaze.openUrl(url)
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
        visible: root.viewingServerDetail && Boolean(blaze.selectedServerConfig.id)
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
                                                label: "Players, Whitelist & OPs..."
                                                onTriggered: { srvMorePopup.close(); serverSettingsModal.openSection("players") }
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

        // 5 Tabs matching Mockup #2 (Console | Plg/Mods | Files | Logs | Snapshot)
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            TactileButton {
                text: "Console"
                variant: root.activePane === "console" ? "primary" : "ghost"
                fontSize: 10; implicitHeight: 34
                onClicked: root.activePane = "console"
            }
            TactileButton {
                text: (blaze.selectedServerConfig.isPlugin ? "Plugins" : (blaze.selectedServerConfig.isModded ? "Mods" : "Plugins / Mods")) +
                      " (" + (blaze.serverContentItems ? blaze.serverContentItems.length : 0) + ")"
                variant: root.activePane === "content" ? "primary" : "ghost"
                fontSize: 10; implicitHeight: 34
                onClicked: { blaze.refreshSelectedServerContent(); root.activePane = "content" }
            }
            TactileButton {
                text: "Files"
                variant: root.activePane === "files" ? "primary" : "ghost"
                fontSize: 10; implicitHeight: 34
                onClicked: { root.refreshFilesTab(); root.activePane = "files" }
            }
            TactileButton {
                text: "Logs"
                variant: root.activePane === "logs" ? "primary" : "ghost"
                fontSize: 10; implicitHeight: 34
                onClicked: { root.refreshLogsTab(); root.activePane = "logs" }
            }
            TactileButton {
                text: "Snapshots (" + (blaze.serverSnapshots ? blaze.serverSnapshots.length : 0) + ")"
                variant: root.activePane === "snapshots" ? "primary" : "ghost"
                fontSize: 10; implicitHeight: 34
                onClicked: { blaze.refreshServerSnapshots(); root.activePane = "snapshots" }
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
                                  ? "Open Modrinth Plugins page filtered for this server"
                                  : "Open Modrinth Mods page filtered for this server"
                    onClicked: root.openModrinthForServer()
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
        // TAB 3: Server Files Browser & Inline Text/Config Editor
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "files"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // Top Path & Toolbar
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TactileButton {
                    text: "Up"
                    variant: "ghost"; fontSize: 10; implicitHeight: 34
                    enabledButton: root.filesCurrentDir.length > 0 && root.editingFileRelPath.length === 0
                    onClicked: root.navigateFilesUp()
                }
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 34; radius: 4
                    color: "#0E121B"; border.color: blaze.themeBorder; border.width: 1
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 12
                        text: root.editingFileRelPath.length > 0
                              ? ("Editing: /" + root.editingFileRelPath)
                              : ("/" + root.filesCurrentDir)
                        color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 11
                    }
                }
                TactileButton {
                    visible: root.editingFileRelPath.length === 0
                    text: "+ Folder"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                    onClicked: { root.creatingFolderInline = !root.creatingFolderInline; newFolderField.text = "" }
                }
                TactileButton {
                    visible: root.editingFileRelPath.length === 0
                    text: "Open in Explorer"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                    onClicked: blaze.openServerPathInOs(root.filesCurrentDir)
                }
                TactileButton {
                    visible: root.editingFileRelPath.length === 0
                    text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                    onClicked: root.refreshFilesTab()
                }
                TactileButton {
                    visible: root.editingFileRelPath.length > 0
                    text: "Save File"; variant: "emerald"; fontSize: 10; implicitHeight: 34
                    onClicked: blaze.writeServerTextFile(root.editingFileRelPath, fileEditorArea.text)
                }
                TactileButton {
                    visible: root.editingFileRelPath.length > 0
                    text: "Close Editor"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                    onClicked: { root.editingFileRelPath = ""; root.refreshFilesTab() }
                }
            }

            // Inline New Folder Bar
            RowLayout {
                visible: root.creatingFolderInline && root.editingFileRelPath.length === 0
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: newFolderField; Layout.fillWidth: true; implicitHeight: 34
                    placeholderText: "New folder name..."
                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                    background: OreFieldBg { focused: newFolderField.activeFocus }
                }
                TactileButton {
                    text: "Create"; variant: "primary"; fontSize: 10; implicitHeight: 34
                    enabledButton: newFolderField.text.trim().length > 0
                    onClicked: {
                        if (blaze.createServerFolder(root.filesCurrentDir, newFolderField.text)) {
                            root.creatingFolderInline = false
                            root.refreshFilesTab()
                        }
                    }
                }
            }

            // File List OR Inline Text Editor
            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: root.editingFileRelPath.length > 0 ? "#090B0F" : blaze.themeBgCard
                    border.color: blaze.themeBorder; border.width: 1
                }

                // Inline Text Editor
                ScrollView {
                    visible: root.editingFileRelPath.length > 0
                    anchors.fill: parent; anchors.margins: 10; clip: true
                    TextArea {
                        id: fileEditorArea
                        color: "#D8DFEE"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        wrapMode: TextArea.NoWrap
                        background: null
                    }
                }

                // Directory Listing
                ListView {
                    id: srvFilesListView
                    visible: root.editingFileRelPath.length === 0
                    anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 4
                    model: root.serverFilesList
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        width: srvFilesListView.width; height: 40; radius: 4
                        color: fRowMa.containsMouse ? "#171D2B" : "#10141E"
                        border.color: fRowMa.containsMouse ? blaze.accentBorderMuted : "#1C2232"; border.width: 1

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                            Rectangle {
                                implicitWidth: fTag.implicitWidth + 10; implicitHeight: 18; radius: 3
                                color: modelData.isDir ? "#1B263B" : (modelData.isText ? "#172920" : "#1F2230")
                                Text {
                                    id: fTag; anchors.centerIn: parent
                                    text: modelData.isDir ? "DIR" : (modelData.isText ? "EDIT" : "FILE")
                                    color: modelData.isDir ? "#8BE9FD" : (modelData.isText ? "#6CF5A8" : "#9BA4BA")
                                    font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                }
                            }
                            Text {
                                text: modelData.name
                                color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                visible: !modelData.isDir
                                text: root.formatFileSize(modelData.sizeBytes)
                                color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10
                            }
                            TactileButton {
                                text: "Delete"; variant: "ghost"; fontSize: 9; implicitHeight: 24
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                onClicked: {
                                    if (blaze.deleteServerFile(modelData.relPath)) root.refreshFilesTab()
                                }
                            }
                        }

                        MouseArea {
                            id: fRowMa
                            anchors.fill: parent
                            anchors.rightMargin: 76
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openServerFile(modelData)
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 4: Server Logs Browser (latest.log & .log.gz archive viewer)
        // =====================================================================
        RowLayout {
            visible: root.activePane === "logs"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // Left Log Files List
            Rectangle {
                Layout.preferredWidth: 230
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 10; spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "LOG FILES"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9; Layout.fillWidth: true }
                        TactileButton { text: "Refresh"; variant: "ghost"; fontSize: 9; implicitHeight: 24; onClicked: root.refreshLogsTab() }
                    }
                    Text {
                        visible: root.serverLogFilesList.length === 0
                        text: "No log files in logs/ yet."
                        color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                    }
                    ListView {
                        id: logFilesLv
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                        model: root.serverLogFilesList
                        delegate: Rectangle {
                            width: logFilesLv.width; height: 38; radius: 4
                            readonly property bool isSel: root.selectedLogFile === modelData.name
                            color: isSel ? blaze.accentTint : (lfMa.containsMouse ? blaze.themeBgCardHover : "#10141E")
                            border.color: isSel ? blaze.accentColor : "#1E2434"; border.width: 1
                            ColumnLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 1
                                Text { text: modelData.name; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: (modelData.sizeKb || 0) + " KB"; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 9 }
                            }
                            MouseArea {
                                id: lfMa
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedLogFile = modelData.name
                                    root.selectedLogContent = blaze.readServerLogFile(modelData.name)
                                }
                            }
                        }
                    }
                    TactileButton {
                        Layout.fillWidth: true; text: "Open logs/ Folder"; variant: "ghost"; fontSize: 9; implicitHeight: 28
                        onClicked: blaze.openServerSubfolder("logs")
                    }
                }
            }

            // Right Log Reader
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    TextField {
                        id: logFilterInput
                        Layout.fillWidth: true; implicitHeight: 34
                        placeholderText: "Filter lines in " + (root.selectedLogFile || "log") + "..."
                        placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                        onTextChanged: root.logSearchText = text
                        background: OreFieldBg { focused: logFilterInput.activeFocus }
                    }
                    TactileButton {
                        text: "Copy Log"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                        enabledButton: root.selectedLogContent.length > 0
                        onClicked: blaze.copyToClipboard(root.filteredLogDisplay())
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: "#090B0F"; border.color: blaze.themeBorderSubtle; border.width: 1
                    }
                    ScrollView {
                        anchors.fill: parent; anchors.margins: 10; clip: true
                        TextArea {
                            readOnly: true
                            text: root.filteredLogDisplay()
                            color: "#C8CEDE"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            wrapMode: TextArea.WrapAnywhere
                            background: null
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 5: Server Snapshots
        // =====================================================================
        ColumnLayout {
            visible: root.activePane === "snapshots"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: srvSnapLabelField
                    Layout.fillWidth: true; implicitHeight: 38
                    placeholderText: "Snapshot message (e.g. Before adding Create mod)..."
                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 12
                    background: OreFieldBg { focused: srvSnapLabelField.activeFocus }
                }
                TactileButton {
                    text: blaze.serverSnapshotsBusy ? "Working..." : "+ Create Snapshot"
                    variant: "primary"; fontSize: 10; implicitHeight: 38
                    enabledButton: !blaze.serverSnapshotsBusy
                    onClicked: { blaze.createServerSnapshot(srvSnapLabelField.text); srvSnapLabelField.text = "" }
                }
                TactileButton { text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 38; onClicked: blaze.refreshServerSnapshots() }
            }

            Text {
                text: "Tracks server mods/plugins, config/, kubejs/, scripts/, server.properties, ops.json & whitelist.json  |  Storage: " + (blaze.serverSnapshotsStorageLabel || "0 B")
                color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11
            }

            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }
                Text {
                    visible: !blaze.serverSnapshots || blaze.serverSnapshots.length === 0
                    anchors.centerIn: parent
                    text: "No snapshots for this server yet. Create one before changing mods or configs."
                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 13
                }
                ListView {
                    id: srvSnapList
                    anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 8
                    model: blaze.serverSnapshots
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    delegate: Rectangle {
                        width: srvSnapList.width; height: 64; radius: 6
                        color: modelData.isHead ? "#161E2B" : "#111520"
                        border.color: modelData.isHead ? blaze.accentColor : "#22293C"; border.width: 1
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                RowLayout {
                                    spacing: 8
                                    Text { text: modelData.label || "Snapshot"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Rectangle {
                                        visible: Boolean(modelData.isHead)
                                        implicitWidth: 42; implicitHeight: 16; radius: 3; color: blaze.accentColor
                                        Text { anchors.centerIn: parent; text: "HEAD"; color: "#FFFFFF"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                    }
                                    Rectangle {
                                        visible: Boolean(modelData.isAuto)
                                        implicitWidth: 42; implicitHeight: 16; radius: 3; color: "#28334A"
                                        Text { anchors.centerIn: parent; text: "AUTO"; color: "#9CB4E0"; font.family: blaze.pixelFontFamily; font.pixelSize: 8 }
                                    }
                                }
                                Text {
                                    text: (modelData.createdAt || "") + "  |  " + (modelData.modCount || 0) + " mods/plugins  |  " + (modelData.configCount || 0) + " configs"
                                    color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10
                                }
                            }
                            TactileButton {
                                text: "Restore"; variant: "emerald"; fontSize: 10; implicitHeight: 30
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverSnapshotsBusy
                                onClicked: blaze.rollbackServerSnapshot(modelData.id)
                            }
                            TactileButton {
                                text: "Delete"; variant: "ghost"; fontSize: 10; implicitHeight: 30
                                enabledButton: !blaze.serverSnapshotsBusy
                                onClicked: blaze.deleteServerSnapshot(modelData.id)
                            }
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
