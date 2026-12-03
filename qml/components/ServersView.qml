import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

RowLayout {
    id: root
    spacing: 0

    property string activePane: "console" // "console", "properties", "players", "content", "snapshots"
    property bool confirmingDelete: false
    property string srvGamemode: "survival"
    property string srvDifficulty: "normal"
    property string srvJvmPreset: "aikar"
    property string srvLevelType: "minecraft:normal"
    property string contentSearch: ""
    property string playerInput: ""
    property string banReasonInput: ""

    function platformAccent(plat) {
        var p = String(plat || "").toLowerCase()
        if (p === "fabric" || p === "quilt") return "#8BE9FD"
        if (p === "neoforge" || p === "forge") return "#FFB86C"
        if (p === "paper" || p === "purpur") return "#5AF094"
        return "#C8CEDE"
    }

    function syncServerProps() {
        var c = blaze.selectedServerConfig
        if (!c || !c.id) return
        srvPortField.text = String(c.port || 25565)
        srvMotdField.text = c.motd || ""
        srvMaxPlayersField.text = String(c.maxPlayers || 20)
        srvRamSlider.value = c.ramMb || 4096
        srvOnlineCheck.checked = (c.onlineMode !== undefined) ? Boolean(c.onlineMode) : true
        srvEulaCheck.checked = (c.eulaAccepted !== undefined) ? Boolean(c.eulaAccepted) : true
        srvGamemode = c.gamemode || "survival"
        srvDifficulty = c.difficulty || "normal"
        srvJvmPreset = c.jvmPreset || "aikar"
        srvCustomJvmField.text = c.customJvmArgs || ""
        srvPvpCheck.checked = (c.pvp !== undefined) ? Boolean(c.pvp) : true
        srvWhitelistCheck.checked = Boolean(c.whiteList)
        srvAllowFlightCheck.checked = Boolean(c.allowFlight)
        srvHardcoreCheck.checked = Boolean(c.hardcore)
        srvCmdBlockCheck.checked = Boolean(c.enableCommandBlock)
        srvSecureProfileCheck.checked = (c.enforceSecureProfile !== undefined) ? Boolean(c.enforceSecureProfile) : true
        srvViewDistField.text = String(c.viewDistance || 10)
        srvSimDistField.text = String(c.simulationDistance || 10)
        srvSpawnProtField.text = String(c.spawnProtection !== undefined ? c.spawnProtection : 16)
        srvSeedField.text = c.levelSeed || ""
        srvLevelType = c.levelType || "minecraft:normal"
        srvResPackField.text = c.resourcePack || ""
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

    Connections {
        target: blaze
        function onServersChanged() { root.syncServerProps() }
    }
    Component.onCompleted: {
        syncServerProps()
        blaze.refreshSelectedServerPlayers()
        blaze.refreshSelectedServerContent()
        blaze.refreshServerSnapshots()
    }

    FileDialog {
        id: serverJarPicker
        title: "Select Mod or Plugin JAR"
        nameFilters: ["JAR Files (*.jar)", "All Files (*)"]
        onAccepted: blaze.importServerContentFile(selectedFile)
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

    // =========================================================================
    // Left Server List Sidebar
    // =========================================================================
    Rectangle {
        Layout.preferredWidth: 268
        Layout.fillHeight: true
        color: "#0D0F15"

        Rectangle { anchors.right: parent.right; height: parent.height; width: 2; color: blaze.themeBgFrame }
        Rectangle { anchors.right: parent.right; anchors.rightMargin: 2; height: parent.height; width: 1; color: blaze.themeBgCardHover }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: "LOCAL SERVERS"
                    color: blaze.themeTextMuted
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "+ New"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 28
                    onClicked: createSrvModal.open()
                }
            }

            TactileButton {
                Layout.fillWidth: true
                text: "Host Instance as Server"
                variant: "emerald"
                fontSize: 10
                implicitHeight: 32
                enabledButton: (blaze.instances || []).length > 0
                onClicked: hostFromInstModal.openForCreate()
            }

            ListView {
                id: srvList
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 6
                clip: true
                model: blaze.servers

                delegate: Rectangle {
                    id: srvCard
                    width: srvList.width
                    height: 66
                    color: blaze.themeBgFrame
                    readonly property bool isSel: Boolean(modelData.selected)
                    readonly property bool isRun: Boolean(modelData.running)

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: srvCard.isSel ? blaze.accentTint : (srvMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgPopup)
                        border.color: srvCard.isSel ? blaze.accentColor : blaze.themeBorder
                        border.width: 1

                        Rectangle {
                            visible: srvCard.isSel
                            width: 3
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            color: blaze.accentColor
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: modelData.name || "Server"
                                color: srvCard.isSel ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 13
                                font.weight: srvCard.isSel ? Font.Bold : Font.Medium
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            RowLayout {
                                spacing: 6
                                Rectangle {
                                    implicitWidth: platLbl.implicitWidth + 10
                                    implicitHeight: 17
                                    radius: 3
                                    color: "#141824"
                                    border.color: root.platformAccent(modelData.platform)
                                    border.width: 1
                                    Text {
                                        id: platLbl
                                        anchors.centerIn: parent
                                        text: String(modelData.platform || "Vanilla").toUpperCase()
                                        color: root.platformAccent(modelData.platform)
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }
                                Text {
                                    text: (modelData.mcVersion || "") + "  :" + (modelData.port || 25565)
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        Rectangle {
                            width: 9; height: 9; radius: 5
                            color: srvCard.isRun ? "#3BE382" : "#384056"
                            border.color: srvCard.isRun ? "#80FFB4" : "#515A72"
                            border.width: 1
                        }
                    }

                    MouseArea {
                        id: srvMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.confirmingDelete = false
                            blaze.selectServer(modelData.id)
                        }
                    }
                }
            }

            // Delete Server confirmation row
            RowLayout {
                Layout.fillWidth: true
                visible: Boolean(blaze.selectedServerConfig.id)
                spacing: 6

                TactileButton {
                    visible: !root.confirmingDelete
                    Layout.fillWidth: true
                    text: "Delete Selected Server"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    enabledButton: !blaze.serverRunning && !blaze.serverBusy
                    onClicked: root.confirmingDelete = true
                }
                TactileButton {
                    visible: root.confirmingDelete
                    Layout.fillWidth: true
                    text: "Confirm Delete"
                    variant: "danger"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: {
                        root.confirmingDelete = false
                        blaze.deleteSelectedServer()
                    }
                }
                TactileButton {
                    visible: root.confirmingDelete
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: root.confirmingDelete = false
                }
            }
        }
    }

    // =========================================================================
    // Right Main Server Workspace
    // =========================================================================
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        // Empty State
        ColumnLayout {
            visible: !Boolean(blaze.selectedServerConfig.id)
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
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10
                TactileButton {
                    text: "+ Create Blank Server"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 40
                    onClicked: createSrvModal.open()
                }
                TactileButton {
                    text: "Host Instance as Server"
                    variant: "emerald"
                    fontSize: 11
                    implicitHeight: 40
                    enabledButton: (blaze.instances || []).length > 0
                    onClicked: hostFromInstModal.openForCreate()
                }
            }
        }

        // Selected Server View
        ColumnLayout {
            visible: Boolean(blaze.selectedServerConfig.id)
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // Header Card with Controls & Live Telemetry
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: srvHdrCol.implicitHeight + 28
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
                    id: srvHdrCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                spacing: 8
                                Text {
                                    text: blaze.selectedServerConfig.name || "Server"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 17
                                }
                                Rectangle {
                                    implicitWidth: hdrPlatTxt.implicitWidth + 12
                                    implicitHeight: 20
                                    radius: 4
                                    color: "#141824"
                                    border.color: root.platformAccent(blaze.selectedServerConfig.platform)
                                    border.width: 1
                                    Text {
                                        id: hdrPlatTxt
                                        anchors.centerIn: parent
                                        text: (blaze.selectedServerConfig.platform || "") + " " + (blaze.selectedServerConfig.mcVersion || "")
                                        color: root.platformAccent(blaze.selectedServerConfig.platform)
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }
                                Rectangle {
                                    visible: Boolean(blaze.selectedServerConfig.sourceInstanceName)
                                    implicitWidth: srcInstLbl.implicitWidth + 12
                                    implicitHeight: 20
                                    radius: 4
                                    color: "#18221D"
                                    border.color: "#2E8B57"
                                    border.width: 1
                                    Text {
                                        id: srcInstLbl
                                        anchors.centerIn: parent
                                        text: "Linked: " + (blaze.selectedServerConfig.sourceInstanceName || "")
                                        color: "#6CF5A8"
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Text {
                                text: blaze.serverStatus.length > 0
                                      ? blaze.serverStatus
                                      : ("Stopped  |  localhost:" + (blaze.selectedServerConfig.port || 25565) +
                                         "  |  " + (blaze.selectedServerConfig.ramMb || 4096) + " MB  |  JVM: " +
                                         String(blaze.selectedServerConfig.jvmPreset || "aikar").toUpperCase())
                                color: blaze.serverRunning ? "#5AF094" : blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                        }

                        // Action Buttons
                        RowLayout {
                            spacing: 6

                            TactileButton {
                                visible: !blaze.serverRunning && !blaze.serverBusy
                                text: "Start Server"
                                variant: "emerald"
                                fontSize: 11
                                implicitHeight: 38
                                implicitWidth: 132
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
                                text: "Copy Address"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 38
                                onClicked: blaze.copyToClipboard("localhost:" + (blaze.selectedServerConfig.port || 25565))
                            }
                            TactileButton {
                                visible: Boolean(blaze.selectedServerConfig.sourceInstanceId)
                                text: "Sync Instance"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 38
                                enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                onClicked: hostFromInstModal.openForSync()
                            }
                            TactileButton {
                                text: "Folder"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 38
                                onClicked: blaze.openServerSubfolder("")
                            }
                        }
                    }

                    // Live Telemetry Strip (visible while running)
                    Rectangle {
                        visible: blaze.serverRunning
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: 5
                        color: "#0C1018"
                        border.color: blaze.serverTelemetry.ready ? "#2A6B48" : "#5D4B21"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 18

                            RowLayout {
                                spacing: 6
                                Rectangle {
                                    width: 8; height: 8; radius: 4
                                    color: blaze.serverTelemetry.ready ? "#3BE382" : "#FFCA63"
                                }
                                Text {
                                    text: blaze.serverTelemetry.ready ? "ONLINE" : "STARTING"
                                    color: blaze.serverTelemetry.ready ? "#5AF094" : "#FFCA63"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 9
                                }
                            }

                            Text {
                                text: "RAM " + (blaze.serverTelemetry.ramMb || 0) + " / " + (blaze.serverTelemetry.maxRamMb || 4096) + " MB"
                                color: "#D4DAE8"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                            Text {
                                text: "CPU " + Number(blaze.serverTelemetry.cpuPercent || 0).toFixed(1) + "%"
                                color: "#D4DAE8"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                            Text {
                                text: "PLAYERS " + (blaze.serverTelemetry.onlineCount || 0) + " / " + (blaze.serverTelemetry.maxPlayers || 20)
                                color: "#8BE9FD"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "UPTIME " + (blaze.serverTelemetry.uptimeText || "0m 00s")
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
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
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text {
                            text: "Client-Only Mod Crash Detected: " + (blaze.serverCrashModAlert.modName || blaze.serverCrashModAlert.modFile || "")
                            color: "#FF8A96"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 11
                        }
                        Text {
                            text: (blaze.serverCrashModAlert.modFile || "") + "  —  " + (blaze.serverCrashModAlert.reason || "Tried to load client classes on a dedicated server.")
                            color: "#F0C8CE"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: "Disable Mod & Restart"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 34
                        enabledButton: !blaze.serverRunning && !blaze.serverBusy
                        onClicked: blaze.disableCrashModAndRestart()
                    }
                    TactileButton {
                        text: "Dismiss"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: blaze.dismissServerCrashAlert()
                    }
                }
            }

            // Sub-Navigation Tabs
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                TactileButton {
                    text: "Console"
                    variant: root.activePane === "console" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: root.activePane = "console"
                }
                TactileButton {
                    text: "Properties & JVM"
                    variant: root.activePane === "properties" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        root.syncServerProps()
                        root.activePane = "properties"
                    }
                }
                TactileButton {
                    text: "Players (" + (blaze.serverOnlinePlayers ? blaze.serverOnlinePlayers.length : 0) + ")"
                    variant: root.activePane === "players" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        blaze.refreshSelectedServerPlayers()
                        root.activePane = "players"
                    }
                }
                TactileButton {
                    visible: Boolean(blaze.selectedServerConfig.isModded) || Boolean(blaze.selectedServerConfig.isPlugin)
                    text: (blaze.selectedServerConfig.isPlugin ? "Plugins" : "Mods") + " (" + (blaze.serverContentItems ? blaze.serverContentItems.length : 0) + ")"
                    variant: root.activePane === "content" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        blaze.refreshSelectedServerContent()
                        root.activePane = "content"
                    }
                }
                TactileButton {
                    text: "Snapshots (" + (blaze.serverSnapshots ? blaze.serverSnapshots.length : 0) + ")"
                    variant: root.activePane === "snapshots" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: {
                        blaze.refreshServerSnapshots()
                        root.activePane = "snapshots"
                    }
                }
                Item { Layout.fillWidth: true }
            }

            // =================================================================
            // TAB 1: Live Console
            // =================================================================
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
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#090B0F"
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                    }

                    ListView {
                        id: srvLogList
                        anchors.fill: parent
                        anchors.margins: 14
                        clip: true
                        spacing: 2
                        model: blaze.serverLogs
                        onCountChanged: if (count > 0) positionViewAtEnd()
                        delegate: Text {
                            width: srvLogList.width
                            text: modelData
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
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
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: cmdInput
                        Layout.fillWidth: true
                        implicitHeight: 40
                        enabled: blaze.serverRunning
                        placeholderText: blaze.serverRunning
                                         ? "Send command (op " + blaze.accountName + ", whitelist add <name>, gamemode creative, stop)..."
                                         : "Start the server to type console commands..."
                        placeholderTextColor: "#62687A"
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 14
                        onAccepted: {
                            if (text.trim().length > 0) {
                                blaze.sendServerCommand(text)
                                text = ""
                            }
                        }
                        background: OreFieldBg { focused: cmdInput.activeFocus }
                    }

                    TactileButton {
                        text: "Send"
                        variant: "primary"
                        fontSize: 11
                        enabledButton: blaze.serverRunning && cmdInput.text.trim().length > 0
                        implicitWidth: 96
                        implicitHeight: 40
                        onClicked: {
                            blaze.sendServerCommand(cmdInput.text)
                            cmdInput.text = ""
                        }
                    }

                    TactileButton {
                        text: "Clear"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 40
                        onClicked: blaze.clearServerLogs()
                    }
                }
            }

            // =================================================================
            // TAB 2: Full server.properties & JVM Tuning
            // =================================================================
            ScrollView {
                visible: root.activePane === "properties"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                ColumnLayout {
                    width: Math.min(880, parent.width)
                    spacing: 12

                    // Card A: Core & Gameplay
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: corePropsCol.implicitHeight + 36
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
                            id: corePropsCol
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            Text { text: "CORE & GAMEPLAY (server.properties)"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 11 }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                ColumnLayout {
                                    Layout.preferredWidth: 120; spacing: 5
                                    Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvPortField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvPortField.activeFocus }
                                    }
                                }
                                ColumnLayout {
                                    Layout.preferredWidth: 120; spacing: 5
                                    Text { text: "MAX PLAYERS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvMaxPlayersField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvMaxPlayersField.activeFocus }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 5
                                    Text { text: "MOTD (SERVER LIST MESSAGE)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvMotdField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvMotdField.activeFocus }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 18
                                ColumnLayout {
                                    spacing: 5
                                    Text { text: "GAMEMODE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    RowLayout {
                                        spacing: 6
                                        Repeater {
                                            model: ["survival", "creative", "adventure", "spectator"]
                                            delegate: TactileButton {
                                                text: modelData
                                                variant: root.srvGamemode === modelData ? "primary" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 30
                                                onClicked: root.srvGamemode = modelData
                                            }
                                        }
                                    }
                                }
                                ColumnLayout {
                                    spacing: 5
                                    Text { text: "DIFFICULTY"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    RowLayout {
                                        spacing: 6
                                        Repeater {
                                            model: ["peaceful", "easy", "normal", "hard"]
                                            delegate: TactileButton {
                                                text: modelData
                                                variant: root.srvDifficulty === modelData ? "primary" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 30
                                                onClicked: root.srvDifficulty = modelData
                                            }
                                        }
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 3
                                columnSpacing: 14
                                rowSpacing: 6
                                OreCheck { id: srvPvpCheck; text: "Enable PvP" }
                                OreCheck { id: srvAllowFlightCheck; text: "Allow Flight (modded elytra/jetpacks)" }
                                OreCheck { id: srvHardcoreCheck; text: "Hardcore Mode" }
                                OreCheck { id: srvCmdBlockCheck; text: "Enable Command Blocks" }
                                OreCheck { id: srvWhitelistCheck; text: "Enforce Whitelist" }
                                OreCheck { id: srvOnlineCheck; text: "Online Mode (Mojang Auth)" }
                            }
                        }
                    }

                    // Card B: World & Chunk Performance
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: worldPropsCol.implicitHeight + 36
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
                            id: worldPropsCol
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            Text { text: "WORLD, CHUNKS & SECURITY"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 11 }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 5
                                    Text { text: "WORLD SEED (OPTIONAL)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvSeedField; Layout.fillWidth: true; implicitHeight: 36; placeholderText: "Leave empty for random seed"
                                        placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvSeedField.activeFocus }
                                    }
                                }
                                ColumnLayout {
                                    Layout.preferredWidth: 130; spacing: 5
                                    Text { text: "VIEW DIST"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvViewDistField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvViewDistField.activeFocus }
                                    }
                                }
                                ColumnLayout {
                                    Layout.preferredWidth: 130; spacing: 5
                                    Text { text: "SIM DIST"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvSimDistField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvSimDistField.activeFocus }
                                    }
                                }
                                ColumnLayout {
                                    Layout.preferredWidth: 130; spacing: 5
                                    Text { text: "SPAWN PROT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    TextField {
                                        id: srvSpawnProtField; Layout.fillWidth: true; implicitHeight: 36; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                        background: OreFieldBg { focused: srvSpawnProtField.activeFocus }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: "LEVEL TYPE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { label: "Default", val: "minecraft:normal" },
                                            { label: "Flat", val: "minecraft:flat" },
                                            { label: "Large Biomes", val: "minecraft:large_biomes" },
                                            { label: "Amplified", val: "minecraft:amplified" }
                                        ]
                                        delegate: TactileButton {
                                            text: modelData.label
                                            variant: root.srvLevelType === modelData.val ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: root.srvLevelType = modelData.val
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: "SERVER RESOURCE PACK URL (OPTIONAL)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvResPackField; Layout.fillWidth: true; implicitHeight: 36; placeholderText: "https://..."
                                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: OreFieldBg { focused: srvResPackField.activeFocus }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 18
                                OreCheck { id: srvSecureProfileCheck; text: "Enforce Secure Chat Profile" }
                                OreCheck { id: srvEulaCheck; text: "Accept Minecraft EULA (eula=true)" }
                            }
                        }
                    }

                    // Card C: JVM & Memory Tuning
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: jvmPropsCol.implicitHeight + 36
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
                            id: jvmPropsCol
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 12

                            Text { text: "JVM MEMORY & GC TUNING"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 11 }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "SERVER MEMORY"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                Text { text: Math.round(srvRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                            }
                            Slider {
                                id: srvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512
                                background: Rectangle {
                                    x: srvRamSlider.leftPadding
                                    y: srvRamSlider.topPadding + srvRamSlider.availableHeight / 2 - 5
                                    width: srvRamSlider.availableWidth; height: 10; color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                                        radius: blaze.themeRadiusCard
                                        Rectangle { width: srvRamSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                                    }
                                }
                                handle: Rectangle {
                                    x: srvRamSlider.leftPadding + srvRamSlider.visualPosition * (srvRamSlider.availableWidth - width)
                                    y: srvRamSlider.topPadding + srvRamSlider.availableHeight / 2 - height / 2
                                    implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
                                    Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1; radius: blaze.themeRadiusControl }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: "GC FLAGS PRESET"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { id: "aikar", label: "Aikar's Flags (Recommended)" },
                                            { id: "zgc", label: "Generational ZGC (Java 21+)" },
                                            { id: "g1gc", label: "Default G1GC" },
                                            { id: "custom", label: "Custom Only" }
                                        ]
                                        delegate: TactileButton {
                                            text: modelData.label
                                            variant: root.srvJvmPreset === modelData.id ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: root.srvJvmPreset = modelData.id
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: "EXTRA / CUSTOM JVM ARGS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvCustomJvmField; Layout.fillWidth: true; implicitHeight: 36
                                    placeholderText: "Optional extra JVM flags (e.g. -Dusing.aikars.flags=https://mcflags.emc.gs)"
                                    placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: OreFieldBg { focused: srvCustomJvmField.activeFocus }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                TactileButton {
                                    text: "Save All Properties"
                                    variant: "primary"
                                    fontSize: 11
                                    implicitWidth: 190
                                    implicitHeight: 40
                                    onClicked: blaze.saveSelectedServerConfig({
                                        port: parseInt(srvPortField.text) || 25565,
                                        maxPlayers: parseInt(srvMaxPlayersField.text) || 20,
                                        motd: srvMotdField.text,
                                        gamemode: root.srvGamemode,
                                        difficulty: root.srvDifficulty,
                                        ramMb: Math.round(srvRamSlider.value),
                                        onlineMode: srvOnlineCheck.checked,
                                        eulaAccepted: srvEulaCheck.checked,
                                        jvmPreset: root.srvJvmPreset,
                                        customJvmArgs: srvCustomJvmField.text,
                                        pvp: srvPvpCheck.checked,
                                        whiteList: srvWhitelistCheck.checked,
                                        allowFlight: srvAllowFlightCheck.checked,
                                        hardcore: srvHardcoreCheck.checked,
                                        enableCommandBlock: srvCmdBlockCheck.checked,
                                        viewDistance: parseInt(srvViewDistField.text) || 10,
                                        simulationDistance: parseInt(srvSimDistField.text) || 10,
                                        spawnProtection: isNaN(parseInt(srvSpawnProtField.text)) ? 16 : parseInt(srvSpawnProtField.text),
                                        levelSeed: srvSeedField.text,
                                        levelType: root.srvLevelType,
                                        enforceSecureProfile: srvSecureProfileCheck.checked,
                                        resourcePack: srvResPackField.text
                                    })
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 16 }
                }
            }

            // =================================================================
            // TAB 3: Players (Live Online, Whitelist, OPs, Banned)
            // =================================================================
            ScrollView {
                visible: root.activePane === "players"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                ColumnLayout {
                    width: Math.min(920, parent.width)
                    spacing: 12

                    // Quick Action Bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: playerAddRow.implicitHeight + 28
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                            color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                        }
                        RowLayout {
                            id: playerAddRow
                            anchors.fill: parent; anchors.margins: 14; spacing: 8

                            TextField {
                                id: playerUserInput
                                Layout.preferredWidth: 210; implicitHeight: 36
                                placeholderText: "Minecraft username..."
                                placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: playerUserInput.activeFocus }
                            }
                            TextField {
                                id: playerBanReasonField
                                Layout.fillWidth: true; implicitHeight: 36
                                placeholderText: "Optional kick/ban reason..."
                                placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: playerBanReasonField.activeFocus }
                            }
                            TactileButton {
                                text: "+ Whitelist"; variant: "emerald"; fontSize: 10; implicitHeight: 36
                                enabledButton: playerUserInput.text.trim().length > 0
                                onClicked: { blaze.serverPlayerAction("whitelist_add", playerUserInput.text); playerUserInput.text = "" }
                            }
                            TactileButton {
                                text: "+ OP"; variant: "primary"; fontSize: 10; implicitHeight: 36
                                enabledButton: playerUserInput.text.trim().length > 0
                                onClicked: { blaze.serverPlayerAction("op", playerUserInput.text); playerUserInput.text = "" }
                            }
                            TactileButton {
                                text: "Ban"; variant: "danger"; fontSize: 10; implicitHeight: 36
                                enabledButton: playerUserInput.text.trim().length > 0
                                onClicked: { blaze.serverPlayerAction("ban", playerUserInput.text, playerBanReasonField.text); playerUserInput.text = ""; playerBanReasonField.text = "" }
                            }
                            TactileButton {
                                text: "Refresh"; variant: "ghost"; fontSize: 10; implicitHeight: 36
                                onClicked: blaze.refreshSelectedServerPlayers()
                            }
                        }
                    }

                    // Online Now Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: onlineCol.implicitHeight + 28
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                            color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                        }
                        ColumnLayout {
                            id: onlineCol
                            anchors.fill: parent; anchors.margins: 14; spacing: 8

                            Text {
                                text: "ONLINE NOW (" + (blaze.serverOnlinePlayers ? blaze.serverOnlinePlayers.length : 0) + ")"
                                color: "#5AF094"; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                            }
                            Text {
                                visible: !blaze.serverOnlinePlayers || blaze.serverOnlinePlayers.length === 0
                                text: blaze.serverRunning ? "No players connected right now." : "Start the server to see live connected players."
                                color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12
                            }
                            Repeater {
                                model: blaze.serverOnlinePlayers
                                delegate: Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 40; radius: 5
                                    color: "#111622"; border.color: "#223044"; border.width: 1
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                                        Rectangle { width: 8; height: 8; radius: 4; color: "#3BE382" }
                                        Text { text: modelData; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; Layout.fillWidth: true }
                                        TactileButton { text: "OP"; variant: "ghost"; fontSize: 9; implicitHeight: 26; onClicked: blaze.serverPlayerAction("op", modelData) }
                                        TactileButton { text: "Kick"; variant: "ghost"; fontSize: 9; implicitHeight: 26; onClicked: blaze.serverPlayerAction("kick", modelData) }
                                        TactileButton { text: "Ban"; variant: "danger"; fontSize: 9; implicitHeight: 26; onClicked: blaze.serverPlayerAction("ban", modelData) }
                                    }
                                }
                            }
                        }
                    }

                    // Whitelist + OPs + Bans Grid
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        Layout.alignment: Qt.AlignTop

                        // Whitelist Card
                        Rectangle {
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                            implicitHeight: Math.max(150, wlCol.implicitHeight + 28)
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }
                            ColumnLayout {
                                id: wlCol
                                anchors.fill: parent; anchors.margins: 14; spacing: 8
                                Text {
                                    text: "WHITELIST (" + ((blaze.serverPlayersState.whitelist || []).length) + ")"
                                    color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                }
                                Text {
                                    visible: (blaze.serverPlayersState.whitelist || []).length === 0
                                    text: "No whitelisted players in whitelist.json."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                                }
                                Repeater {
                                    model: blaze.serverPlayersState.whitelist || []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 36; radius: 4; color: "#111520"
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                            Text { text: modelData.name; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                                            TactileButton { text: "Remove"; variant: "ghost"; fontSize: 9; implicitHeight: 24; onClicked: blaze.serverPlayerAction("whitelist_remove", modelData.name) }
                                        }
                                    }
                                }
                            }
                        }

                        // Operators Card
                        Rectangle {
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                            implicitHeight: Math.max(150, opsCol.implicitHeight + 28)
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }
                            ColumnLayout {
                                id: opsCol
                                anchors.fill: parent; anchors.margins: 14; spacing: 8
                                Text {
                                    text: "OPERATORS (" + ((blaze.serverPlayersState.ops || []).length) + ")"
                                    color: "#FFCA63"; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                }
                                Text {
                                    visible: (blaze.serverPlayersState.ops || []).length === 0
                                    text: "No operators in ops.json."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                                }
                                Repeater {
                                    model: blaze.serverPlayersState.ops || []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 36; radius: 4; color: "#111520"
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                            Text { text: modelData.name + " (Lv " + (modelData.level || 4) + ")"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                                            TactileButton { text: "De-OP"; variant: "ghost"; fontSize: 9; implicitHeight: 24; onClicked: blaze.serverPlayerAction("deop", modelData.name) }
                                        }
                                    }
                                }
                            }
                        }

                        // Banned Card
                        Rectangle {
                            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                            implicitHeight: Math.max(150, banCol.implicitHeight + 28)
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }
                            ColumnLayout {
                                id: banCol
                                anchors.fill: parent; anchors.margins: 14; spacing: 8
                                Text {
                                    text: "BANNED (" + ((blaze.serverPlayersState.banned || []).length) + ")"
                                    color: "#FF6E7A"; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                }
                                Text {
                                    visible: (blaze.serverPlayersState.banned || []).length === 0
                                    text: "No banned players."
                                    color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                                }
                                Repeater {
                                    model: blaze.serverPlayersState.banned || []
                                    delegate: Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 46; radius: 4; color: "#1B1218"
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 2
                                                Text { text: modelData.name; color: "#FF9AA4"; font.family: blaze.monoFontFamily; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text { text: modelData.reason || "Banned"; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                            }
                                            TactileButton { text: "Pardon"; variant: "ghost"; fontSize: 9; implicitHeight: 24; onClicked: blaze.serverPlayerAction("pardon", modelData.name) }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 16 }
                }
            }

            // =================================================================
            // TAB 4: Server Mods / Plugins Manager
            // =================================================================
            ColumnLayout {
                visible: root.activePane === "content"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: contentFilterField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Filter installed server " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + "..."
                        placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 12
                        onTextChanged: root.contentSearch = text
                        background: OreFieldBg { focused: contentFilterField.activeFocus }
                    }
                    TactileButton {
                        text: "+ Add JAR"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 38
                        onClicked: serverJarPicker.open()
                    }
                    TactileButton {
                        visible: Boolean(blaze.selectedServerConfig.sourceInstanceId)
                        text: "Sync from Instance"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 38
                        enabledButton: !blaze.serverRunning && !blaze.serverBusy
                        onClicked: hostFromInstModal.openForSync()
                    }
                    TactileButton {
                        text: "Open Folder"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 38
                        onClicked: blaze.openServerSubfolder(blaze.selectedServerConfig.isPlugin ? "plugins" : "mods")
                    }
                    TactileButton {
                        text: "Refresh"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 38
                        onClicked: blaze.refreshSelectedServerContent()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                    }

                    Text {
                        visible: root.filteredServerContent().length === 0
                        anchors.centerIn: parent
                        text: "No server " + (blaze.selectedServerConfig.isPlugin ? "plugins" : "mods") + " found. Click '+ Add JAR' or drop files into the folder."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 13
                    }

                    ListView {
                        id: srvContentList
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        spacing: 6
                        model: root.filteredServerContent()
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            width: srvContentList.width
                            height: 48
                            radius: 5
                            color: modelData.enabled ? "#111622" : "#101218"
                            border.color: modelData.enabled ? "#253048" : "#1D202B"
                            border.width: 1
                            opacity: modelData.enabled ? 1.0 : 0.65

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: modelData.displayName || modelData.fileName
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: (modelData.sizeKb || 0) + " KB  |  " + (modelData.enabled ? "Enabled" : "Disabled")
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                    }
                                }

                                TactileButton {
                                    text: modelData.enabled ? "Disable" : "Enable"
                                    variant: modelData.enabled ? "ghost" : "emerald"
                                    fontSize: 9
                                    implicitHeight: 28
                                    enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                    onClicked: blaze.toggleServerContentItem(modelData.fileName)
                                }
                                TactileButton {
                                    text: "Remove"
                                    variant: "danger"
                                    fontSize: 9
                                    implicitHeight: 28
                                    enabledButton: !blaze.serverRunning && !blaze.serverBusy
                                    onClicked: blaze.deleteServerContentItem(modelData.fileName)
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // TAB 5: Server Snapshots (Powered by Blaze Git Snapshot Engine)
            // =================================================================
            ColumnLayout {
                visible: root.activePane === "snapshots"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: srvSnapLabelField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Snapshot message (e.g. Before adding Create mod)..."
                        placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; leftPadding: 12
                        background: OreFieldBg { focused: srvSnapLabelField.activeFocus }
                    }
                    TactileButton {
                        text: blaze.serverSnapshotsBusy ? "Working..." : "+ Create Snapshot"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 38
                        enabledButton: !blaze.serverSnapshotsBusy
                        onClicked: {
                            blaze.createServerSnapshot(srvSnapLabelField.text)
                            srvSnapLabelField.text = ""
                        }
                    }
                    TactileButton {
                        text: "Refresh"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 38
                        onClicked: blaze.refreshServerSnapshots()
                    }
                }

                Text {
                    text: "Tracks server mods/plugins, config/, kubejs/, scripts/, server.properties, ops.json & whitelist.json  |  Storage: " + (blaze.serverSnapshotsStorageLabel || "0 B")
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                    }

                    Text {
                        visible: !blaze.serverSnapshots || blaze.serverSnapshots.length === 0
                        anchors.centerIn: parent
                        text: "No snapshots for this server yet. Create one before changing mods or configs."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 13
                    }

                    ListView {
                        id: srvSnapList
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        spacing: 8
                        model: blaze.serverSnapshots
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            width: srvSnapList.width
                            height: 64
                            radius: 6
                            color: modelData.isHead ? "#161E2B" : "#111520"
                            border.color: modelData.isHead ? blaze.accentColor : "#22293C"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: modelData.label || "Snapshot"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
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
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                    }
                                }

                                TactileButton {
                                    text: "Restore"
                                    variant: "emerald"
                                    fontSize: 10
                                    implicitHeight: 30
                                    enabledButton: !blaze.serverRunning && !blaze.serverBusy && !blaze.serverSnapshotsBusy
                                    onClicked: blaze.rollbackServerSnapshot(modelData.id)
                                }
                                TactileButton {
                                    text: "Delete"
                                    variant: "ghost"
                                    fontSize: 10
                                    implicitHeight: 30
                                    enabledButton: !blaze.serverSnapshotsBusy
                                    onClicked: blaze.deleteServerSnapshot(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // MODAL 1: Create Blank Local Server (All 7 Platforms)
    // =========================================================================
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: 540
        height: createSrvBody.implicitHeight + 48
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string chosenPlat: "Paper"

        onOpened: {
            newSrvName.text = "Survival Server"
            newSrvPort.text = "25565"
            newSrvRam.value = 4096
            newSrvEula.checked = true
            chosenPlat = "Paper"
            var idx = blaze.versionOptions.indexOf("1.21.4")
            newSrvVer.currentIndex = idx >= 0 ? idx : 0
        }

        Overlay.modal: Rectangle { color: "#C0050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                id: createSrvBody
                anchors.fill: parent
                anchors.margins: 22
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Create Local Server"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true }
                    TactileButton {
                        text: ""
                        iconKind: "close"
                        variant: "ghost"
                        implicitWidth: 34; implicitHeight: 34
                        onClicked: createSrvModal.close()
                    }
                }

                Text { text: "SERVER NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                TextField {
                    id: newSrvName; Layout.fillWidth: true; implicitHeight: 38; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 12
                    background: OreFieldBg { focused: newSrvName.activeFocus }
                }

                Text { text: "PLATFORM (PLUGINS / MODS / VANILLA)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 6
                    rowSpacing: 6
                    Repeater {
                        model: ["Paper", "Purpur", "Vanilla", "Fabric", "Quilt", "Forge", "NeoForge"]
                        delegate: TactileButton {
                            Layout.fillWidth: true
                            text: modelData
                            variant: createSrvModal.chosenPlat === modelData ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 34
                            onClicked: createSrvModal.chosenPlat = modelData
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    OreComboBox {
                        id: newSrvVer
                        Layout.fillWidth: true
                        implicitHeight: 46
                        label: "MINECRAFT VERSION"
                        model: blaze.versionOptions
                    }
                    ColumnLayout {
                        Layout.preferredWidth: 128; spacing: 4
                        Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: newSrvPort; Layout.fillWidth: true; implicitHeight: 34; text: "25565"; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                            background: OreFieldBg { focused: newSrvPort.activeFocus }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "SERVER RAM"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                    Text { text: Math.round(newSrvRam.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                }
                Slider {
                    id: newSrvRam; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096
                    background: Rectangle {
                        x: newSrvRam.leftPadding
                        y: newSrvRam.topPadding + newSrvRam.availableHeight / 2 - 5
                        width: newSrvRam.availableWidth; height: 10; color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                            radius: blaze.themeRadiusCard
                            Rectangle { width: newSrvRam.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                        }
                    }
                    handle: Rectangle {
                        x: newSrvRam.leftPadding + newSrvRam.visualPosition * (newSrvRam.availableWidth - width)
                        y: newSrvRam.topPadding + newSrvRam.availableHeight / 2 - height / 2
                        implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
                        Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1; radius: blaze.themeRadiusControl }
                    }
                }

                OreCheck { id: newSrvEula; checked: true; text: "I agree to the Minecraft EULA" }

                RowLayout {
                    Layout.fillWidth: true; Item { Layout.fillWidth: true }
                    TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: createSrvModal.close() }
                    TactileButton {
                        text: "Create Server"; variant: "emerald"; fontSize: 11; enabledButton: newSrvEula.checked; implicitWidth: 164
                        onClicked: {
                            blaze.createServer(newSrvName.text, createSrvModal.chosenPlat, newSrvVer.currentText, Math.round(newSrvRam.value), parseInt(newSrvPort.text) || 25565, newSrvEula.checked)
                            createSrvModal.close()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // MODAL 2: Host Instance as Dedicated Server / Sync with 3-Layer Mod Stripper
    // =========================================================================
    Popup {
        id: hostFromInstModal
        anchors.centerIn: Overlay.overlay
        width: 720
        height: 640
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property bool syncMode: false
        property string chosenInstId: ""
        property string modFilterText: ""
        property var checkedMap: ({}) // fileName -> bool
        property int includeCount: 0
        property int skippedCount: 0

        function rebuildCheckedMap() {
            var list = blaze.serverInstanceAnalysis || []
            var m = {}
            var inc = 0
            var skp = 0
            for (var i = 0; i < list.length; ++i) {
                var it = list[i]
                var val = Boolean(it.include)
                m[it.fileName] = val
                if (val) inc++
                else skp++
            }
            checkedMap = m
            includeCount = inc
            skippedCount = skp
        }

        function toggleFileChecked(fname) {
            var m = Object.assign({}, checkedMap)
            m[fname] = !Boolean(m[fname])
            checkedMap = m
            var inc = 0
            var skp = 0
            var list = blaze.serverInstanceAnalysis || []
            for (var i = 0; i < list.length; ++i) {
                if (Boolean(checkedMap[list[i].fileName])) inc++
                else skp++
            }
            includeCount = inc
            skippedCount = skp
        }

        function selectedIncludedFiles() {
            var out = []
            var list = blaze.serverInstanceAnalysis || []
            for (var i = 0; i < list.length; ++i) {
                var fn = list[i].fileName
                if (Boolean(checkedMap[fn])) out.push(fn)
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

        function instanceLabels() {
            var arr = blaze.instances || []
            var out = []
            for (var i = 0; i < arr.length; ++i) {
                out.push((arr[i].name || "Instance") + "  (" + (arr[i].loader || "Vanilla") + " " + (arr[i].mcVersion || "") + ")")
            }
            return out
        }

        function selectInstanceIndex(idx) {
            var arr = blaze.instances || []
            if (idx < 0 || idx >= arr.length) return
            var inst = arr[idx]
            chosenInstId = inst.id
            if (!syncMode) {
                instSrvNameField.text = (inst.name || "Modded") + " Server"
            }
            blaze.analyzeInstanceForServer(inst.id)
        }

        function openForCreate() {
            syncMode = false
            modFilterText = ""
            instModSearch.text = ""
            instSrvPortField.text = "25565"
            instSrvRamSlider.value = 4096
            instCopyConfigsCheck.checked = true
            instEulaCheck.checked = true
            open()
            instPickerCombo.currentIndex = 0
            selectInstanceIndex(0)
        }

        function openForSync() {
            syncMode = true
            modFilterText = ""
            instModSearch.text = ""
            instCopyConfigsCheck.checked = true
            chosenInstId = blaze.selectedServerConfig.sourceInstanceId || ""
            open()
            if (chosenInstId.length > 0) {
                blaze.analyzeInstanceForServer(chosenInstId)
            }
        }

        Connections {
            target: blaze
            function onServerAnalysisChanged() {
                if (!blaze.serverAnalysisBusy) hostFromInstModal.rebuildCheckedMap()
            }
        }

        Overlay.modal: Rectangle { color: "#C8050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text {
                            text: hostFromInstModal.syncMode ? "Sync Server from Linked Instance" : "Host Instance as Dedicated Server"
                            color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 15
                        }
                        Text {
                            text: "3-layer scanner automatically skips client-only mods (Modrinth tags, JAR manifests & known client list)."
                            color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11
                        }
                    }
                    TactileButton {
                        text: ""; iconKind: "close"; variant: "ghost"; implicitWidth: 34; implicitHeight: 34
                        onClicked: hostFromInstModal.close()
                    }
                }

                // Instance selector & name (create mode only)
                RowLayout {
                    visible: !hostFromInstModal.syncMode
                    Layout.fillWidth: true
                    spacing: 10

                    OreComboBox {
                        id: instPickerCombo
                        Layout.fillWidth: true
                        implicitHeight: 46
                        label: "SOURCE CLIENT INSTANCE"
                        model: hostFromInstModal.instanceLabels()
                        onActivated: function(idx) { hostFromInstModal.selectInstanceIndex(idx) }
                    }

                    ColumnLayout {
                        Layout.preferredWidth: 220; spacing: 4
                        Text { text: "SERVER NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: instSrvNameField; Layout.fillWidth: true; implicitHeight: 34
                            color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
                            background: OreFieldBg { focused: instSrvNameField.activeFocus }
                        }
                    }
                }

                RowLayout {
                    visible: !hostFromInstModal.syncMode
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.preferredWidth: 110; spacing: 4
                        Text { text: "PORT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: instSrvPortField; Layout.fillWidth: true; implicitHeight: 34; text: "25565"
                            color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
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
                        Slider {
                            id: instSrvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096
                            background: Rectangle {
                                x: instSrvRamSlider.leftPadding
                                y: instSrvRamSlider.topPadding + instSrvRamSlider.availableHeight / 2 - 4
                                width: instSrvRamSlider.availableWidth; height: 8; color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                                    Rectangle { width: instSrvRamSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                                }
                            }
                            handle: Rectangle {
                                x: instSrvRamSlider.leftPadding + instSrvRamSlider.visualPosition * (instSrvRamSlider.availableWidth - width)
                                y: instSrvRamSlider.topPadding + instSrvRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 12; implicitHeight: 20; color: blaze.themeBgFrame
                                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1 }
                            }
                        }
                    }
                }

                // Mod Stripper Summary + Search
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        implicitWidth: incBadgeTxt.implicitWidth + 14; implicitHeight: 26; radius: 4
                        color: "#15281F"; border.color: "#2F8A59"; border.width: 1
                        Text {
                            id: incBadgeTxt; anchors.centerIn: parent
                            text: "Server Mods: " + hostFromInstModal.includeCount
                            color: "#6CF5A8"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }
                    Rectangle {
                        implicitWidth: skpBadgeTxt.implicitWidth + 14; implicitHeight: 26; radius: 4
                        color: "#2B2112"; border.color: "#B87A2A"; border.width: 1
                        Text {
                            id: skpBadgeTxt; anchors.centerIn: parent
                            text: "Client-Only Skipped: " + hostFromInstModal.skippedCount
                            color: "#FFCA63"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }

                    TextField {
                        id: instModSearch
                        Layout.fillWidth: true; implicitHeight: 32
                        placeholderText: "Filter mods to review or override..."
                        placeholderTextColor: "#5E6578"; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 11; leftPadding: 10
                        onTextChanged: hostFromInstModal.modFilterText = text
                        background: OreFieldBg { focused: instModSearch.activeFocus }
                    }

                    TactileButton {
                        text: "Reset Auto"
                        variant: "ghost"
                        fontSize: 9
                        implicitHeight: 32
                        onClicked: hostFromInstModal.rebuildCheckedMap()
                    }
                }

                // Review Checklist Box
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; radius: blaze.themeRadiusCard
                        color: "#0C0F16"; border.color: blaze.themeBorder; border.width: 1
                    }

                    RowLayout {
                        visible: blaze.serverAnalysisBusy
                        anchors.centerIn: parent
                        spacing: 10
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
                        anchors.fill: parent
                        anchors.margins: 10
                        clip: true
                        spacing: 5
                        model: hostFromInstModal.filteredAnalysis()
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            id: analysisRow
                            width: analysisList.width
                            height: 44
                            radius: 4
                            readonly property bool isChecked: Boolean(hostFromInstModal.checkedMap[modelData.fileName])
                            color: isChecked ? "#121A26" : "#161318"
                            border.color: isChecked ? "#273A55" : "#38282C"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Rectangle {
                                    width: 18; height: 18; radius: 3
                                    color: analysisRow.isChecked ? blaze.accentColor : "#191E2A"
                                    border.color: analysisRow.isChecked ? blaze.accentSoft : blaze.themeBorderStrong
                                    border.width: 1
                                    Text {
                                        visible: analysisRow.isChecked
                                        anchors.centerIn: parent
                                        text: "x"
                                        color: "#FFFFFF"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: modelData.displayName || modelData.fileName
                                        color: analysisRow.isChecked ? blaze.themeTextPrimary : blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: (modelData.modId ? (modelData.modId + "  |  ") : "") + (modelData.reason || "")
                                        color: modelData.clientOnly ? "#E6AE55" : "#7E89A3"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Rectangle {
                                    implicitWidth: tagTxt.implicitWidth + 10
                                    implicitHeight: 18
                                    radius: 3
                                    color: modelData.clientOnly ? "#302312" : "#14291E"
                                    border.color: modelData.clientOnly ? "#B87A2A" : "#2D8053"
                                    border.width: 1
                                    Text {
                                        id: tagTxt
                                        anchors.centerIn: parent
                                        text: modelData.clientOnly ? "CLIENT-ONLY" : "SERVER"
                                        color: modelData.clientOnly ? "#FFCA63" : "#6CF5A8"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: hostFromInstModal.toggleFileChecked(modelData.fileName)
                            }
                        }
                    }
                }

                // Bottom options & Confirm
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    OreCheck { id: instCopyConfigsCheck; checked: true; text: "Copy config/, defaultconfigs/, kubejs/ & scripts/" }
                    OreCheck { id: instEulaCheck; visible: !hostFromInstModal.syncMode; checked: true; text: "Accept Minecraft EULA" }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: hostFromInstModal.close() }
                    TactileButton {
                        text: hostFromInstModal.syncMode ? "Sync Server (Auto-Snapshot)" : "Create Dedicated Server"
                        variant: "emerald"
                        fontSize: 11
                        implicitWidth: 230
                        enabledButton: !blaze.serverAnalysisBusy && (hostFromInstModal.syncMode || instEulaCheck.checked) && hostFromInstModal.chosenInstId.length > 0
                        onClicked: {
                            var files = hostFromInstModal.selectedIncludedFiles()
                            if (hostFromInstModal.syncMode) {
                                blaze.syncSelectedServerFromSourceInstance(instCopyConfigsCheck.checked, files)
                            } else {
                                blaze.createServerFromInstance(
                                    hostFromInstModal.chosenInstId,
                                    instSrvNameField.text,
                                    Math.round(instSrvRamSlider.value),
                                    parseInt(instSrvPortField.text) || 25565,
                                    instEulaCheck.checked,
                                    instCopyConfigsCheck.checked,
                                    files
                                )
                            }
                            hostFromInstModal.close()
                        }
                    }
                }
            }
        }
    }
}
