import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: root
    spacing: 0

    property string activePane: "console" // "console" or "properties"
    property bool confirmingDelete: false

    // Sync properties editor whenever selected server changes
    function syncServerProps() {
        var c = blaze.selectedServerConfig
        srvPortField.text = String(c.port || 25565)
        srvMotdField.text = c.motd || ""
        srvMaxPlayersField.text = String(c.maxPlayers || 20)
        srvRamSlider.value = c.ramMb || 4096
        srvOnlineCheck.checked = Boolean(c.onlineMode)
        srvEulaCheck.checked = Boolean(c.eulaAccepted)
        srvGamemode = c.gamemode || "survival"
        srvDifficulty = c.difficulty || "normal"
    }

    property string srvGamemode: "survival"
    property string srvDifficulty: "normal"

    Connections {
        target: blaze
        function onServersChanged() {
            root.syncServerProps()
        }
    }

    Component.onCompleted: syncServerProps()

    // =========================================================================
    // 1. LEFT SERVERS SIDEBAR (244px wide)
    // =========================================================================
    Rectangle {
        Layout.preferredWidth: 244
        Layout.fillHeight: true
        color: "#0A0A10"

        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: "#1F1F30"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.rightMargin: 1
            spacing: 0

            // Header: SERVERS + [+ New]
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 44

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12

                    Text {
                        text: "LOCAL SERVERS"
                        color: "#8D8DA8"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.1
                        Layout.fillWidth: true
                    }

                    TactileButton {
                        text: "+ Create"
                        variant: "primary"
                        pixelFont: true
                        fontSize: 10
                        implicitHeight: 26
                        onClicked: createSrvModal.open()
                    }
                }
            }

            ListView {
                id: srvList
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 4
                clip: true
                model: blaze.servers

                delegate: Rectangle {
                    width: srvList.width
                    height: 56
                    radius: 2
                    readonly property bool isSel: Boolean(modelData.selected)
                    readonly property bool isRun: Boolean(modelData.running)

                    color: isSel ? "#1C1836" : (srvMouse.containsMouse ? "#151522" : "#0F0F18")
                    border.width: 1
                    border.color: isRun ? "#35D673" : (isSel ? "#5E43DB" : "#1D1D2C")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        // Server Rack Badge
                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 2
                            color: isRun ? "#122E1E" : "#1A1830"
                            border.color: isRun ? "#35D673" : "#3A3366"
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: (modelData.platform || "SV").substring(0, 2).toUpperCase()
                                color: isRun ? "#6AF29D" : "#B8A6FF"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.name
                                color: "#F4F4FC"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: isRun
                                      ? ("ONLINE  ·  :" + modelData.port)
                                      : (modelData.platform + " " + modelData.mcVersion + "  ·  :" + modelData.port)
                                color: isRun ? "#45E382" : "#8E8EAA"
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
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
        }
    }

    // =========================================================================
    // 2. MAIN SERVER WORKSPACE (Empty State OR Active Server Control + Console)
    // =========================================================================
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: "#0C0C12"

        // Empty State when 0 servers exist yet
        ColumnLayout {
            visible: blaze.servers.length === 0
            anchors.centerIn: parent
            width: 460
            spacing: 12

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Host a Minecraft Server in One Click"
                color: "#F4F4FC"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 18
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Choose Vanilla, Fabric, Paper, or Purpur, pick a Minecraft version, and launch right inside Blaze Launcher alongside your game client."
                color: "#8E8EAA"
                font.pixelSize: 12
            }

            TactileButton {
                Layout.alignment: Qt.AlignHCenter
                text: "+ Create New Server"
                variant: "emerald"
                pixelFont: true
                implicitWidth: 210
                implicitHeight: 40
                onClicked: createSrvModal.open()
            }
        }

        // Active Server Manager & Live Console
        ColumnLayout {
            visible: blaze.servers.length > 0
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // Top Server Control Banner Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 82
                radius: 2
                color: "#12121D"
                border.color: blaze.serverRunning ? "#2CC968" : "#26263C"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            spacing: 10
                            Text {
                                text: blaze.selectedServerConfig.name || "Server"
                                color: "#F4F4FC"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 16
                            }

                            Rectangle {
                                radius: 2
                                color: blaze.serverRunning ? "#112E1D" : "#1B1932"
                                border.color: blaze.serverRunning ? "#2ED671" : "#3E3570"
                                border.width: 1
                                implicitWidth: stLbl.implicitWidth + 12
                                implicitHeight: 20
                                Text {
                                    id: stLbl
                                    anchors.centerIn: parent
                                    text: blaze.serverRunning
                                          ? "ONLINE"
                                          : (blaze.serverBusy ? "PREPARING" : "OFFLINE")
                                    color: blaze.serverRunning ? "#6BF2A0" : "#C4B5FF"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 9
                                }
                            }
                        }

                        RowLayout {
                            spacing: 10
                            Text {
                                text: (blaze.selectedServerConfig.platform || "Vanilla") + " " +
                                      (blaze.selectedServerConfig.mcVersion || "") + "  ·  " +
                                      (blaze.selectedServerConfig.ramMb || 4096) + " MB RAM  ·  Connect at:"
                                color: "#8E8EAA"
                                font.pixelSize: 12
                            }

                            Rectangle {
                                radius: 2
                                color: "#090910"
                                border.color: "#2C2C44"
                                border.width: 1
                                implicitWidth: ipTxt.implicitWidth + 12
                                implicitHeight: 22

                                Text {
                                    id: ipTxt
                                    anchors.centerIn: parent
                                    text: "localhost:" + (blaze.selectedServerConfig.port || 25565)
                                    color: "#E4DEFF"
                                    font.family: "Consolas"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.copyToClipboard("localhost:" + (blaze.selectedServerConfig.port || 25565))
                                }
                            }

                            Text {
                                visible: blaze.serverStatus.length > 0
                                text: "·  " + blaze.serverStatus
                                color: "#B8A8FF"
                                font.pixelSize: 11
                            }
                        }
                    }

                    TactileButton {
                        visible: !blaze.serverRunning && !blaze.serverBusy
                        text: "Start Server"
                        variant: "emerald"
                        pixelFont: true
                        showPlayTriangle: true
                        implicitWidth: 156
                        implicitHeight: 42
                        onClicked: blaze.startSelectedServer()
                    }

                    TactileButton {
                        visible: blaze.serverRunning
                        text: "Stop (Save)"
                        variant: "amber"
                        pixelFont: true
                        implicitWidth: 132
                        implicitHeight: 42
                        onClicked: blaze.stopServerGracefully()
                    }

                    TactileButton {
                        visible: blaze.serverRunning || blaze.serverBusy
                        text: blaze.serverRunning ? "Kill" : "Cancel"
                        variant: "danger"
                        implicitWidth: 74
                        implicitHeight: 42
                        onClicked: blaze.killServer()
                    }
                }
            }

            // Sub-Navigation Bar: [Server Console] | [server.properties] + Folder / Delete actions
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    text: "Server Console"
                    variant: root.activePane === "console" ? "primary" : "ghost"
                    pixelFont: true
                    fontSize: 11
                    implicitHeight: 32
                    onClicked: root.activePane = "console"
                }

                TactileButton {
                    text: "server.properties"
                    variant: root.activePane === "properties" ? "primary" : "ghost"
                    pixelFont: true
                    fontSize: 11
                    implicitHeight: 32
                    onClicked: {
                        root.syncServerProps()
                        root.activePane = "properties"
                    }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Fabric"
                    text: "Mods Folder"
                    variant: "ghost"
                    implicitHeight: 30
                    onClicked: blaze.openServerSubfolder("mods")
                }

                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Paper" || blaze.selectedServerConfig.platform === "Purpur"
                    text: "Plugins Folder"
                    variant: "ghost"
                    implicitHeight: 30
                    onClicked: blaze.openServerSubfolder("plugins")
                }

                TactileButton {
                    text: "Server Folder"
                    variant: "ghost"
                    implicitHeight: 30
                    onClicked: blaze.openServerSubfolder("")
                }

                TactileButton {
                    visible: !root.confirmingDelete && !blaze.serverRunning
                    text: "Delete"
                    variant: "danger"
                    implicitHeight: 30
                    onClicked: root.confirmingDelete = true
                }

                TactileButton {
                    visible: root.confirmingDelete && !blaze.serverRunning
                    text: "Confirm Delete?"
                    variant: "danger"
                    implicitHeight: 30
                    onClicked: {
                        root.confirmingDelete = false
                        blaze.deleteSelectedServer()
                    }
                }
            }

            // =================================================================
            // PANE 1: INTERACTIVE LIVE SERVER CONSOLE + STDIN COMMAND BAR
            // =================================================================
            ColumnLayout {
                visible: root.activePane === "console"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 2
                    color: "#07070C"
                    border.color: "#222234"
                    border.width: 1

                    ListView {
                        id: srvLogList
                        anchors.fill: parent
                        anchors.margins: 10
                        clip: true
                        spacing: 2
                        model: blaze.serverLogs
                        onCountChanged: if (count > 0) positionViewAtEnd()

                        delegate: Text {
                            width: srvLogList.width
                            text: modelData
                            font.family: "Consolas"
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
                            color: {
                                if (modelData.indexOf("> ") === 0) return "#9BE8B8"
                                if (modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0) return "#FF6E7A"
                                if (modelData.indexOf("WARN") >= 0) return "#FFCA63"
                                if (modelData.indexOf("Done (") >= 0) return "#5AF094"
                                return "#C8C8E0"
                            }
                        }

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    }
                }

                // Live stdin Command Input Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: cmdInput
                        Layout.fillWidth: true
                        implicitHeight: 38
                        enabled: blaze.serverRunning
                        placeholderText: blaze.serverRunning
                                         ? "Enter server command (e.g. op " + blaze.accountName + ", gamemode creative, list, say Hello, stop)..."
                                         : "Start the server to send live console commands..."
                        placeholderTextColor: "#5E5E78"
                        color: "#F4F4FC"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        leftPadding: 12
                        onAccepted: {
                            if (text.trim().length > 0) {
                                blaze.sendServerCommand(text)
                                text = ""
                            }
                        }
                        background: Rectangle {
                            radius: 2
                            color: "#10101A"
                            border.color: cmdInput.activeFocus ? "#35D673" : "#27273C"
                            border.width: 1
                        }
                    }

                    TactileButton {
                        text: "Send"
                        variant: "primary"
                        pixelFont: true
                        enabledButton: blaze.serverRunning && cmdInput.text.trim().length > 0
                        implicitWidth: 96
                        implicitHeight: 38
                        onClicked: {
                            blaze.sendServerCommand(cmdInput.text)
                            cmdInput.text = ""
                        }
                    }

                    TactileButton {
                        text: "Clear"
                        variant: "ghost"
                        implicitHeight: 38
                        onClicked: blaze.clearServerLogs()
                    }
                }
            }

            // =================================================================
            // PANE 2: SERVER.PROPERTIES & MEMORY VISUAL EDITOR
            // =================================================================
            ScrollView {
                visible: root.activePane === "properties"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                Rectangle {
                    width: Math.min(780, parent.width)
                    implicitHeight: propsCol.implicitHeight + 32
                    radius: 2
                    color: "#11111B"
                    border.color: "#232336"
                    border.width: 1

                    ColumnLayout {
                        id: propsCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        Text {
                            text: "Server Configuration (server.properties & JVM)"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 14
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.preferredWidth: 150
                                spacing: 4
                                Text { text: "SERVER PORT"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                TextField {
                                    id: srvPortField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    color: "#F4F4FC"
                                    font.family: "Consolas"
                                    font.pixelSize: 12
                                    leftPadding: 10
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 150
                                spacing: 4
                                Text { text: "MAX PLAYERS"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                TextField {
                                    id: srvMaxPlayersField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    color: "#F4F4FC"
                                    font.family: "Consolas"
                                    font.pixelSize: 12
                                    leftPadding: 10
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: "MOTD (SERVER LIST DESCRIPTION)"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                TextField {
                                    id: srvMotdField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    color: "#F4F4FC"
                                    font.pixelSize: 12
                                    leftPadding: 10
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 18

                            ColumnLayout {
                                spacing: 4
                                Text { text: "DEFAULT GAMEMODE"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["survival", "creative", "adventure"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvGamemode === modelData ? "primary" : "ghost"
                                            implicitHeight: 28
                                            onClicked: root.srvGamemode = modelData
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                spacing: 4
                                Text { text: "DIFFICULTY"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["peaceful", "easy", "normal", "hard"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvDifficulty === modelData ? "primary" : "ghost"
                                            implicitHeight: 28
                                            onClicked: root.srvDifficulty = modelData
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Allocated Server RAM"; color: "#C4C4DC"; font.pixelSize: 12; Layout.fillWidth: true }
                            Text { text: Math.round(srvRamSlider.value) + " MB"; color: "#B4A3FF"; font.family: "Consolas"; font.pixelSize: 12; font.weight: Font.Bold }
                        }
                        Slider {
                            id: srvRamSlider
                            Layout.fillWidth: true
                            from: 1024; to: 16384; stepSize: 512
                        }

                        CheckBox {
                            id: srvOnlineCheck
                            text: "online-mode=true (Uncheck to allow local Offline Test Profiles to join!)"
                            contentItem: Text {
                                text: srvOnlineCheck.text
                                color: "#D8D8EC"
                                font.pixelSize: 12
                                leftPadding: srvOnlineCheck.indicator.width + 8
                                verticalAlignment: Text.AlignVCenter
                            }
                        }

                        CheckBox {
                            id: srvEulaCheck
                            text: "Accept Minecraft EULA (eula=true — required by Mojang to boot server)"
                            contentItem: Text {
                                text: srvEulaCheck.text
                                color: "#D8D8EC"
                                font.pixelSize: 12
                                leftPadding: srvEulaCheck.indicator.width + 8
                                verticalAlignment: Text.AlignVCenter
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            TactileButton {
                                text: "Save Server Properties"
                                variant: "emerald"
                                pixelFont: true
                                implicitWidth: 200
                                implicitHeight: 36
                                onClicked: blaze.saveSelectedServerConfig({
                                    port: parseInt(srvPortField.text) || 25565,
                                    maxPlayers: parseInt(srvMaxPlayersField.text) || 20,
                                    motd: srvMotdField.text,
                                    gamemode: root.srvGamemode,
                                    difficulty: root.srvDifficulty,
                                    ramMb: Math.round(srvRamSlider.value),
                                    onlineMode: srvOnlineCheck.checked,
                                    eulaAccepted: srvEulaCheck.checked
                                })
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // QUICK CREATE SERVER MODAL
    // =========================================================================
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: 490
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string chosenPlat: "Paper"

        onOpened: {
            newSrvName.text = "My Minecraft Server"
            newSrvPort.text = "25565"
            newSrvRam.value = 4096
            newSrvEula.checked = true
            chosenPlat = "Paper"
            // Default to 1.21.4 if present (broadest Paper/Purpur/Fabric support), else index 0
            var idx = blaze.versionOptions.indexOf("1.21.4")
            newSrvVer.currentIndex = idx >= 0 ? idx : 0
        }

        Overlay.modal: Rectangle { color: "#C0050509" }

        background: Rectangle {
            color: "#12121C"
            radius: 2
            border.color: "#32324E"
            border.width: 1
        }

        contentItem: ColumnLayout {
            anchors.margins: 20
            spacing: 10

            Text {
                text: "Create Local Minecraft Server"
                color: "#F4F4FC"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 16
            }

            Text {
                text: "SERVER NAME"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
            }
            TextField {
                id: newSrvName
                Layout.fillWidth: true
                implicitHeight: 36
                text: "My Minecraft Server"
                color: "#F4F4FC"
                font.pixelSize: 13
                leftPadding: 10
                background: Rectangle { radius: 2; color: "#090910"; border.color: "#27273C"; border.width: 1 }
            }

            Text {
                text: "SERVER PLATFORM"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: ["Vanilla", "Fabric", "Paper", "Purpur"]
                    delegate: TactileButton {
                        Layout.fillWidth: true
                        text: modelData
                        variant: createSrvModal.chosenPlat === modelData ? "primary" : "ghost"
                        pixelFont: true
                        fontSize: 11
                        implicitHeight: 34
                        onClicked: createSrvModal.chosenPlat = modelData
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "MINECRAFT VERSION"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                    ComboBox {
                        id: newSrvVer
                        Layout.fillWidth: true
                        implicitHeight: 36
                        model: blaze.versionOptions
                        contentItem: Text {
                            leftPadding: 10
                            text: newSrvVer.displayText
                            color: "#F4F4FC"
                            font.family: "Consolas"
                            font.pixelSize: 12
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle { radius: 2; color: "#090910"; border.color: "#27273C"; border.width: 1 }
                    }
                }

                ColumnLayout {
                    Layout.preferredWidth: 120
                    spacing: 4
                    Text { text: "PORT"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                    TextField {
                        id: newSrvPort
                        Layout.fillWidth: true
                        implicitHeight: 36
                        text: "25565"
                        color: "#F4F4FC"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        leftPadding: 10
                        background: Rectangle { radius: 2; color: "#090910"; border.color: "#27273C"; border.width: 1 }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "SERVER MEMORY"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold; Layout.fillWidth: true }
                Text { text: Math.round(newSrvRam.value) + " MB"; color: "#B4A3FF"; font.family: "Consolas"; font.pixelSize: 12; font.weight: Font.Bold }
            }
            Slider {
                id: newSrvRam
                Layout.fillWidth: true
                from: 1024; to: 16384; stepSize: 512; value: 4096
            }

            CheckBox {
                id: newSrvEula
                checked: true
                text: "I agree to the Minecraft EULA (https://aka.ms/MinecraftEULA)"
                contentItem: Text {
                    text: newSrvEula.text
                    color: "#D8D8EC"
                    font.pixelSize: 12
                    leftPadding: newSrvEula.indicator.width + 8
                    verticalAlignment: Text.AlignVCenter
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Item { Layout.fillWidth: true }

                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    implicitHeight: 36
                    onClicked: createSrvModal.close()
                }

                TactileButton {
                    text: "Create Server"
                    variant: "emerald"
                    pixelFont: true
                    enabledButton: newSrvEula.checked
                    implicitWidth: 156
                    implicitHeight: 36
                    onClicked: {
                        blaze.createServer(
                            newSrvName.text,
                            createSrvModal.chosenPlat,
                            newSrvVer.currentText,
                            Math.round(newSrvRam.value),
                            parseInt(newSrvPort.text) || 25565,
                            newSrvEula.checked
                        )
                        createSrvModal.close()
                    }
                }
            }
        }
    }
}
