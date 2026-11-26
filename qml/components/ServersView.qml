import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: root
    spacing: 0

    property string activePane: "console"
    property bool confirmingDelete: false
    property string srvGamemode: "survival"
    property string srvDifficulty: "normal"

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

    Connections {
        target: blaze
        function onServersChanged() { root.syncServerProps() }
    }
    Component.onCompleted: syncServerProps()

    // Left Server List Sidebar
    Rectangle {
        Layout.preferredWidth: 250
        Layout.fillHeight: true
        color: "#0F1014"

        Rectangle { anchors.right: parent.right; height: parent.height; width: 1; color: "#1F222C" }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "LOCAL SERVERS"
                    color: "#8E95A6"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "+ New"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 28
                    onClicked: createSrvModal.open()
                }
            }

            ListView {
                id: srvList
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 6
                clip: true
                model: blaze.servers

                delegate: Rectangle {
                    width: srvList.width
                    height: 58
                    radius: 10
                    readonly property bool isSel: Boolean(modelData.selected)
                    readonly property bool isRun: Boolean(modelData.running)

                    color: isSel ? "#221912" : (srvMouse.containsMouse ? "#191C25" : "#14161D")
                    border.width: 1
                    border.color: isRun ? "#2AE86E" : (isSel ? "#FF8A24" : "#232733")

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            radius: 8
                            color: isRun ? "#132E1E" : "#261B12"
                            Text {
                                anchors.centerIn: parent
                                text: (modelData.platform || "SV").substring(0, 2).toUpperCase()
                                color: isRun ? "#6AF29D" : "#FFA652"
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.name
                                color: "#F4F5F8"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: isRun
                                      ? ("Online  ·  :" + modelData.port)
                                      : (modelData.platform + " " + modelData.mcVersion + "  ·  :" + modelData.port)
                                color: isRun ? "#2AE86E" : "#8A91A4"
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

    // Right Server Workspace
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: "#121317"

        ColumnLayout {
            visible: blaze.servers.length === 0
            anchors.centerIn: parent
            width: 460
            spacing: 12

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Create & Host a Server in Seconds"
                color: "#F4F5F8"
                font.pixelSize: 20
                font.weight: Font.Bold
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Pick Vanilla, Fabric, Paper, or Purpur. Blaze downloads the server JAR, configures eula.txt & server.properties, and gives you a live interactive console."
                color: "#939AAC"
                font.pixelSize: 13
            }
            TactileButton {
                Layout.alignment: Qt.AlignHCenter
                text: "+ Create New Server"
                variant: "emerald"
                implicitWidth: 200
                implicitHeight: 42
                onClicked: createSrvModal.open()
            }
        }

        ColumnLayout {
            visible: blaze.servers.length > 0
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            // Top Server Header Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 86
                radius: 12
                color: "#161820"
                border.color: blaze.serverRunning ? "#2AE86E" : "#262A36"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            spacing: 10
                            Text {
                                text: blaze.selectedServerConfig.name || "Server"
                                color: "#F4F5F8"
                                font.pixelSize: 18
                                font.weight: Font.Bold
                            }
                            Rectangle {
                                radius: 6
                                color: blaze.serverRunning ? "#132E1E" : "#222633"
                                implicitWidth: stLbl.implicitWidth + 14
                                implicitHeight: 22
                                Text {
                                    id: stLbl
                                    anchors.centerIn: parent
                                    text: blaze.serverRunning ? "ONLINE" : (blaze.serverBusy ? "PREPARING" : "OFFLINE")
                                    color: blaze.serverRunning ? "#6BF2A0" : "#AEB5C6"
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        RowLayout {
                            spacing: 10
                            Text {
                                text: (blaze.selectedServerConfig.platform || "Vanilla") + " " +
                                      (blaze.selectedServerConfig.mcVersion || "") + "  ·  " +
                                      (blaze.selectedServerConfig.ramMb || 4096) + " MB  ·  Address:"
                                color: "#939AAC"
                                font.pixelSize: 12
                            }
                            Rectangle {
                                radius: 6
                                color: "#101217"
                                border.color: "#2B3040"
                                border.width: 1
                                implicitWidth: ipTxt.implicitWidth + 14
                                implicitHeight: 22
                                Text {
                                    id: ipTxt
                                    anchors.centerIn: parent
                                    text: "localhost:" + (blaze.selectedServerConfig.port || 25565)
                                    color: "#FFA857"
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
                        }
                    }

                    TactileButton {
                        visible: !blaze.serverRunning && !blaze.serverBusy
                        text: "Start Server"
                        variant: "emerald"
                        showPlayTriangle: true
                        implicitWidth: 150
                        implicitHeight: 42
                        onClicked: blaze.startSelectedServer()
                    }

                    TactileButton {
                        visible: blaze.serverRunning
                        text: "Stop & Save"
                        variant: "amber"
                        implicitWidth: 126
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

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    text: "Live Console"
                    variant: root.activePane === "console" ? "primary" : "ghost"
                    implicitHeight: 34
                    onClicked: root.activePane = "console"
                }
                TactileButton {
                    text: "server.properties"
                    variant: root.activePane === "properties" ? "primary" : "ghost"
                    implicitHeight: 34
                    onClicked: { root.syncServerProps(); root.activePane = "properties" }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Fabric"
                    text: "Mods Folder"
                    variant: "ghost"
                    implicitHeight: 32
                    onClicked: blaze.openServerSubfolder("mods")
                }
                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Paper" || blaze.selectedServerConfig.platform === "Purpur"
                    text: "Plugins Folder"
                    variant: "ghost"
                    implicitHeight: 32
                    onClicked: blaze.openServerSubfolder("plugins")
                }
                TactileButton {
                    text: "Server Folder"
                    variant: "ghost"
                    implicitHeight: 32
                    onClicked: blaze.openServerSubfolder("")
                }
                TactileButton {
                    visible: !root.confirmingDelete && !blaze.serverRunning
                    text: "Delete"
                    variant: "danger"
                    implicitHeight: 32
                    onClicked: root.confirmingDelete = true
                }
                TactileButton {
                    visible: root.confirmingDelete && !blaze.serverRunning
                    text: "Confirm?"
                    variant: "danger"
                    implicitHeight: 32
                    onClicked: { root.confirmingDelete = false; blaze.deleteSelectedServer() }
                }
            }

            // Console Pane
            ColumnLayout {
                visible: root.activePane === "console"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 12
                    color: "#0B0C10"
                    border.color: "#232734"
                    border.width: 1

                    ListView {
                        id: srvLogList
                        anchors.fill: parent
                        anchors.margins: 12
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
                                if (modelData.indexOf("> ") === 0) return "#FFAE63"
                                if (modelData.indexOf("ERROR") >= 0) return "#FF6E7A"
                                if (modelData.indexOf("WARN") >= 0) return "#FFCA63"
                                if (modelData.indexOf("Done (") >= 0) return "#5AF094"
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
                                         ? "Send command (op " + blaze.accountName + ", gamemode creative, whitelist, stop)..."
                                         : "Start the server to type console commands..."
                        placeholderTextColor: "#62687A"
                        color: "#F4F5F8"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        leftPadding: 14
                        onAccepted: {
                            if (text.trim().length > 0) {
                                blaze.sendServerCommand(text)
                                text = ""
                            }
                        }
                        background: Rectangle {
                            radius: 10
                            color: "#161820"
                            border.color: cmdInput.activeFocus ? "#FF8A24" : "#272B38"
                            border.width: 1
                        }
                    }

                    TactileButton {
                        text: "Send"
                        variant: "primary"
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
                        implicitHeight: 40
                        onClicked: blaze.clearServerLogs()
                    }
                }
            }

            // Properties Pane
            ScrollView {
                visible: root.activePane === "properties"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                Rectangle {
                    width: Math.min(780, parent.width)
                    implicitHeight: propsCol.implicitHeight + 36
                    radius: 12
                    color: "#161820"
                    border.color: "#242834"
                    border.width: 1

                    ColumnLayout {
                        id: propsCol
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.preferredWidth: 140
                                spacing: 4
                                Text { text: "Port"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                TextField {
                                    id: srvPortField
                                    Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; font.family: "Consolas"; leftPadding: 10
                                    background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                                }
                            }
                            ColumnLayout {
                                Layout.preferredWidth: 140
                                spacing: 4
                                Text { text: "Max Players"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                TextField {
                                    id: srvMaxPlayersField
                                    Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; font.family: "Consolas"; leftPadding: 10
                                    background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: "MOTD"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                TextField {
                                    id: srvMotdField
                                    Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; leftPadding: 10
                                    background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 18
                            ColumnLayout {
                                spacing: 4
                                Text { text: "Gamemode"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["survival", "creative", "adventure"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvGamemode === modelData ? "primary" : "ghost"
                                            implicitHeight: 30
                                            onClicked: root.srvGamemode = modelData
                                        }
                                    }
                                }
                            }
                            ColumnLayout {
                                spacing: 4
                                Text { text: "Difficulty"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["peaceful", "easy", "normal", "hard"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvDifficulty === modelData ? "primary" : "ghost"
                                            implicitHeight: 30
                                            onClicked: root.srvDifficulty = modelData
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Server Memory"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                            Text { text: Math.round(srvRamSlider.value) + " MB"; color: "#FFA652"; font.family: "Consolas"; font.weight: Font.Bold }
                        }
                        Slider { id: srvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512 }

                        CheckBox {
                            id: srvOnlineCheck
                            text: "online-mode=true (Uncheck so Offline Profiles can join locally)"
                            contentItem: Text { text: srvOnlineCheck.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: srvOnlineCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
                        }
                        CheckBox {
                            id: srvEulaCheck
                            text: "Accept Minecraft EULA (eula=true)"
                            contentItem: Text { text: srvEulaCheck.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: srvEulaCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            TactileButton {
                                text: "Save Properties"
                                variant: "primary"
                                implicitWidth: 164
                                implicitHeight: 38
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

    // Create Server Modal
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: 480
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

        Overlay.modal: Rectangle { color: "#B807080B" }
        background: Rectangle { color: "#181A22"; radius: 14; border.color: "#2E3344"; border.width: 1 }

        contentItem: ColumnLayout {
            anchors.margins: 22
            spacing: 12

            Text { text: "Create Local Server"; color: "#F4F5F8"; font.pixelSize: 18; font.weight: Font.Bold }

            Text { text: "Server Name"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            TextField {
                id: newSrvName; Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; leftPadding: 12
                background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
            }

            Text { text: "Platform"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                Repeater {
                    model: ["Vanilla", "Fabric", "Paper", "Purpur"]
                    delegate: TactileButton {
                        Layout.fillWidth: true
                        text: modelData
                        variant: createSrvModal.chosenPlat === modelData ? "primary" : "ghost"
                        implicitHeight: 34
                        onClicked: createSrvModal.chosenPlat = modelData
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    Text { text: "Minecraft Version"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                    ComboBox {
                        id: newSrvVer; Layout.fillWidth: true; implicitHeight: 36; model: blaze.versionOptions
                        contentItem: Text { leftPadding: 12; text: newSrvVer.displayText; color: "#F4F5F8"; verticalAlignment: Text.AlignVCenter }
                        background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 120; spacing: 4
                    Text { text: "Port"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                    TextField {
                        id: newSrvPort; Layout.fillWidth: true; implicitHeight: 36; text: "25565"; color: "#F4F5F8"; font.family: "Consolas"; leftPadding: 10
                        background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Server RAM"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                Text { text: Math.round(newSrvRam.value) + " MB"; color: "#FFA652"; font.family: "Consolas"; font.weight: Font.Bold }
            }
            Slider { id: newSrvRam; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096 }

            CheckBox {
                id: newSrvEula; checked: true; text: "I agree to the Minecraft EULA"
                contentItem: Text { text: newSrvEula.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: newSrvEula.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
            }

            RowLayout {
                Layout.fillWidth: true; Item { Layout.fillWidth: true }
                TactileButton { text: "Cancel"; variant: "ghost"; onClicked: createSrvModal.close() }
                TactileButton {
                    text: "Create Server"; variant: "emerald"; enabledButton: newSrvEula.checked; implicitWidth: 148
                    onClicked: {
                        blaze.createServer(newSrvName.text, createSrvModal.chosenPlat, newSrvVer.currentText, Math.round(newSrvRam.value), parseInt(newSrvPort.text) || 25565, newSrvEula.checked)
                        createSrvModal.close()
                    }
                }
            }
        }
    }
}
