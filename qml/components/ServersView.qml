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

    component OreFieldBg: Rectangle {
        property bool focused: false
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: "#0E1016"
            border.color: parent.focused ? blaze.accentBright : "#292F40"
            border.width: 1
        }
    }

    component OreCheck: CheckBox {
        id: chk
        indicator: Rectangle {
            implicitWidth: 20; implicitHeight: 20
            y: parent.height / 2 - height / 2
            color: "#050608"
            Rectangle {
                anchors.fill: parent; anchors.margins: 2
                color: chk.checked ? blaze.accentColor : "#141720"
                border.color: chk.checked ? blaze.accentSoft : "#343B4E"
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
            color: "#D6DCE8"
            font.family: "Segoe UI"
            font.pixelSize: 12
            leftPadding: chk.indicator.width + 8
            verticalAlignment: Text.AlignVCenter
        }
    }

    // Left Server List Sidebar
    Rectangle {
        Layout.preferredWidth: 256
        Layout.fillHeight: true
        color: "#0D0F15"

        Rectangle { anchors.right: parent.right; height: parent.height; width: 2; color: "#050608" }
        Rectangle { anchors.right: parent.right; anchors.rightMargin: 2; height: parent.height; width: 1; color: "#1E2330" }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "LOCAL SERVERS"
                    color: "#9AA2B5"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "+ New"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 30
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
                    height: 60
                    color: "#050608"
                    readonly property bool isSel: Boolean(modelData.selected)
                    readonly property bool isRun: Boolean(modelData.running)

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: parent.isSel ? blaze.accentTint : (srvMouse.containsMouse ? "#1B202C" : "#141720")
                        border.width: parent.isSel ? 2 : 1
                        border.color: parent.isRun ? "#2AE86E" : (parent.isSel ? blaze.accentBright : "#262B3A")
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: isRun ? "#122B1B" : "#261A10"
                                border.color: isRun ? "#29D66B" : blaze.accentBorderMuted
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: (modelData.platform || "SV").substring(0, 2).toUpperCase()
                                    color: isRun ? "#6AF29D" : "#FFB067"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: modelData.name
                                color: "#F4F5F8"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: isRun
                                      ? ("ONLINE  |  :" + modelData.port)
                                      : (modelData.platform + " " + modelData.mcVersion + "  |  :" + modelData.port)
                                color: isRun ? "#2AE86E" : "#8A92A6"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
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
        color: "#111318"

        ColumnLayout {
            visible: blaze.servers.length === 0
            anchors.centerIn: parent
            width: 480
            spacing: 12

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Create & Host a Server"
                color: "#F4F5F8"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 18
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Pick Vanilla, Fabric, Paper, or Purpur. Blaze downloads the server JAR, writes eula.txt & server.properties, and gives you a live interactive console."
                color: "#939AAC"
                font.family: "Segoe UI"
                font.pixelSize: 13
            }
            TactileButton {
                Layout.alignment: Qt.AlignHCenter
                text: "+ Create New Server"
                variant: "emerald"
                fontSize: 12
                implicitWidth: 220
                implicitHeight: 44
                onClicked: createSrvModal.open()
            }
        }

        ColumnLayout {
            visible: blaze.servers.length > 0
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            // Top Server Header Beveled Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 88
                color: "#050608"

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#161922"
                    border.color: blaze.serverRunning ? "#2AE86E" : "#282E3E"
                    border.width: 1
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        RowLayout {
                            spacing: 10
                            Text {
                                text: blaze.selectedServerConfig.name || "Server"
                                color: "#F4F5F8"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 16
                            }
                            Rectangle {
                                color: "#050608"
                                implicitWidth: srvStatusRow.implicitWidth + 16
                                implicitHeight: 26
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: blaze.serverRunning ? "#11291A" : (blaze.serverBusy ? blaze.accentTint : "#222634")
                                    border.color: blaze.serverRunning ? "#29D66B" : (blaze.serverBusy ? blaze.accentBright : "#32384C")
                                    border.width: 1
                                    RowLayout {
                                        id: srvStatusRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        BlazeSpinner {
                                            visible: blaze.serverBusy
                                            size: 16
                                            running: blaze.serverBusy
                                        }
                                        Text {
                                            text: blaze.serverRunning ? "ONLINE" : (blaze.serverBusy ? "PREPARING" : "OFFLINE")
                                            color: blaze.serverRunning ? "#6BF2A0" : (blaze.serverBusy ? blaze.accentSoft : "#AEB5C6")
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            spacing: 10
                            Text {
                                text: (blaze.selectedServerConfig.platform || "Vanilla") + " " +
                                      (blaze.selectedServerConfig.mcVersion || "") + "  |  " +
                                      (blaze.selectedServerConfig.ramMb || 4096) + " MB  |  Address:"
                                color: "#939AAC"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                            Rectangle {
                                color: "#050608"
                                implicitWidth: ipTxt.implicitWidth + 16
                                implicitHeight: 24
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: "#0E1016"
                                    border.color: "#2E3547"
                                    border.width: 1
                                    Text {
                                        id: ipTxt
                                        anchors.centerIn: parent
                                        text: "localhost:" + (blaze.selectedServerConfig.port || 25565)
                                        color: "#FFA857"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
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
                        fontSize: 12
                        showPlayTriangle: true
                        implicitWidth: 168
                        implicitHeight: 44
                        onClicked: blaze.startSelectedServer()
                    }

                    TactileButton {
                        visible: blaze.serverRunning
                        text: "Stop & Save"
                        variant: "amber"
                        fontSize: 11
                        implicitWidth: 140
                        implicitHeight: 44
                        onClicked: blaze.stopServerGracefully()
                    }

                    TactileButton {
                        visible: blaze.serverRunning || blaze.serverBusy
                        text: blaze.serverRunning ? "Kill" : "Cancel"
                        variant: "danger"
                        fontSize: 11
                        implicitWidth: 84
                        implicitHeight: 44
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
                    fontSize: 11
                    implicitHeight: 36
                    onClicked: root.activePane = "console"
                }
                TactileButton {
                    text: "server.properties"
                    variant: root.activePane === "properties" ? "primary" : "ghost"
                    fontSize: 11
                    implicitHeight: 36
                    onClicked: { root.syncServerProps(); root.activePane = "properties" }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Fabric"
                    text: "Mods Folder"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 34
                    onClicked: blaze.openServerSubfolder("mods")
                }
                TactileButton {
                    visible: blaze.selectedServerConfig.platform === "Paper" || blaze.selectedServerConfig.platform === "Purpur"
                    text: "Plugins Folder"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 34
                    onClicked: blaze.openServerSubfolder("plugins")
                }
                TactileButton {
                    text: "Server Folder"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 34
                    onClicked: blaze.openServerSubfolder("")
                }
                TactileButton {
                    visible: !root.confirmingDelete && !blaze.serverRunning
                    text: "Delete"
                    variant: "danger"
                    fontSize: 11
                    implicitHeight: 34
                    onClicked: root.confirmingDelete = true
                }
                TactileButton {
                    visible: root.confirmingDelete && !blaze.serverRunning
                    text: "Confirm?"
                    variant: "danger"
                    fontSize: 11
                    implicitHeight: 34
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
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#090B0F"
                        border.color: "#252A3A"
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
                        implicitWidth: 98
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

            // Properties Pane
            ScrollView {
                visible: root.activePane === "properties"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                Rectangle {
                    width: Math.min(800, parent.width)
                    implicitHeight: propsCol.implicitHeight + 40
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#161922"
                        border.color: "#282E3E"
                        border.width: 1
                    }

                    ColumnLayout {
                        id: propsCol
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.preferredWidth: 140
                                spacing: 5
                                Text { text: "PORT"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvPortField
                                    Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: OreFieldBg { focused: srvPortField.activeFocus }
                                }
                            }
                            ColumnLayout {
                                Layout.preferredWidth: 140
                                spacing: 5
                                Text { text: "MAX PLAYERS"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvMaxPlayersField
                                    Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: OreFieldBg { focused: srvMaxPlayersField.activeFocus }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Text { text: "MOTD"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: srvMotdField
                                    Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                                    background: OreFieldBg { focused: srvMotdField.activeFocus }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 18
                            ColumnLayout {
                                spacing: 5
                                Text { text: "GAMEMODE"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["survival", "creative", "adventure"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvGamemode === modelData ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: root.srvGamemode = modelData
                                        }
                                    }
                                }
                            }
                            ColumnLayout {
                                spacing: 5
                                Text { text: "DIFFICULTY"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["peaceful", "easy", "normal", "hard"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: root.srvDifficulty === modelData ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: root.srvDifficulty = modelData
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "SERVER MEMORY"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(srvRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                        }
                        Slider {
                            id: srvRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512
                            background: Rectangle {
                                x: srvRamSlider.leftPadding
                                y: srvRamSlider.topPadding + srvRamSlider.availableHeight / 2 - 5
                                width: srvRamSlider.availableWidth; height: 10; color: "#050608"
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2; color: "#0E1016"
                                    Rectangle { width: srvRamSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                                }
                            }
                            handle: Rectangle {
                                x: srvRamSlider.leftPadding + srvRamSlider.visualPosition * (srvRamSlider.availableWidth - width)
                                y: srvRamSlider.topPadding + srvRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 14; implicitHeight: 22; color: "#050608"
                                Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#F4F5F8"; border.color: blaze.accentBright; border.width: 1 }
                            }
                        }

                        OreCheck { id: srvOnlineCheck; text: "online-mode=true (Verify player accounts with Mojang)" }
                        OreCheck { id: srvEulaCheck; text: "Accept Minecraft EULA (eula=true)" }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            TactileButton {
                                text: "Save Properties"
                                variant: "primary"
                                fontSize: 11
                                implicitWidth: 176
                                implicitHeight: 40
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

    // Create Server Modal (OreUI Beveled + OreComboBox)
    Popup {
        id: createSrvModal
        anchors.centerIn: Overlay.overlay
        width: 500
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
            color: "#050608"
            Rectangle {
                anchors.fill: parent; anchors.margins: 2
                color: "#161922"; border.color: "#343B50"; border.width: 1
            }
        }

        contentItem: ColumnLayout {
            anchors.margins: 22
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Create Local Server"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    ToolTip.visible: isHovered
                    ToolTip.delay: 300
                    ToolTip.text: "Close"
                    onClicked: createSrvModal.close()
                }
            }

            Text { text: "SERVER NAME"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: newSrvName; Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 12
                background: OreFieldBg { focused: newSrvName.activeFocus }
            }

            Text { text: "PLATFORM"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                Repeater {
                    model: ["Vanilla", "Fabric", "Paper", "Purpur"]
                    delegate: TactileButton {
                        Layout.fillWidth: true
                        text: modelData
                        variant: createSrvModal.chosenPlat === modelData ? "primary" : "ghost"
                        fontSize: 11
                        implicitHeight: 36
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
                    Text { text: "PORT"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: newSrvPort; Layout.fillWidth: true; implicitHeight: 34; text: "25565"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                        background: OreFieldBg { focused: newSrvPort.activeFocus }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "SERVER RAM"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                Text { text: Math.round(newSrvRam.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
            }
            Slider {
                id: newSrvRam; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096
                background: Rectangle {
                    x: newSrvRam.leftPadding
                    y: newSrvRam.topPadding + newSrvRam.availableHeight / 2 - 5
                    width: newSrvRam.availableWidth; height: 10; color: "#050608"
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2; color: "#0E1016"
                        Rectangle { width: newSrvRam.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                    }
                }
                handle: Rectangle {
                    x: newSrvRam.leftPadding + newSrvRam.visualPosition * (newSrvRam.availableWidth - width)
                    y: newSrvRam.topPadding + newSrvRam.availableHeight / 2 - height / 2
                    implicitWidth: 14; implicitHeight: 22; color: "#050608"
                    Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#F4F5F8"; border.color: blaze.accentBright; border.width: 1 }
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
