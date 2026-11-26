import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    color: "#121317"

    Component.onCompleted: {
        clientIdField.text = blaze.msClientId
        cfKeyField.text = blaze.cfApiKey
        defaultRamSlider.value = blaze.defaultRamMb
        javaPathField.text = blaze.customJavaPath
        snapshotsCheck.checked = blaze.showSnapshots
    }

    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(880, root.availableWidth - 48)
            x: 24
            y: 22
            spacing: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Launcher Settings"
                    color: "#F4F5F8"
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }
                Text {
                    text: "Configure global Java defaults, memory allocation, Microsoft OAuth client ID, and CurseForge API key."
                    color: "#939AAC"
                    font.pixelSize: 13
                }
            }

            Rectangle {
                visible: blaze.settingsNotice.length > 0
                Layout.fillWidth: true
                implicitHeight: 38
                radius: 10
                color: "#12291B"
                border.color: "#27B862"
                border.width: 1

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    text: blaze.settingsNotice
                    color: "#8FF5B6"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }

            // Java & Memory Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: memCol.implicitHeight + 32
                radius: 12
                color: "#161820"
                border.color: "#242834"
                border.width: 1

                ColumnLayout {
                    id: memCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    Text { text: "Java & Memory Defaults"; color: "#F4F5F8"; font.pixelSize: 15; font.weight: Font.Bold }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Default Maximum Memory (RAM)"; color: "#C4CAD8"; font.pixelSize: 13; Layout.fillWidth: true }
                        Text { text: Math.round(defaultRamSlider.value) + " MB"; color: "#FFA652"; font.family: "Consolas"; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    Slider {
                        id: defaultRamSlider
                        Layout.fillWidth: true
                        from: 1024; to: 16384; stepSize: 512; value: blaze.defaultRamMb
                        background: Rectangle {
                            x: defaultRamSlider.leftPadding
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - 3
                            width: defaultRamSlider.availableWidth
                            height: 6
                            radius: 3
                            color: "#0F1117"
                            border.color: "#262A38"
                            border.width: 1
                            Rectangle {
                                width: defaultRamSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 3
                                color: "#FF8A24"
                            }
                        }
                        handle: Rectangle {
                            x: defaultRamSlider.leftPadding + defaultRamSlider.visualPosition * (defaultRamSlider.availableWidth - width)
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - height / 2
                            implicitWidth: 18; implicitHeight: 18; radius: 9
                            color: "#F4F5F8"
                            border.color: "#FF8A24"
                            border.width: 2
                        }
                    }

                    Text { text: "Global Java Executable Override (leave blank for automatic matching)"; color: "#AEB5C6"; font.pixelSize: 12 }
                    TextField {
                        id: javaPathField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Auto-detect Java 8 / 17 / 21 / 25 per Minecraft version"
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                        background: Rectangle { radius: 8; color: "#101217"; border.color: javaPathField.activeFocus ? "#FF8A24" : "#282C3A"; border.width: 1 }
                    }

                    CheckBox {
                        id: snapshotsCheck
                        text: "Include Minecraft Snapshot builds in version dropdowns"
                        checked: blaze.showSnapshots
                        indicator: Rectangle {
                            implicitWidth: 18; implicitHeight: 18
                            y: parent.height / 2 - height / 2
                            radius: 5
                            color: snapshotsCheck.checked ? "#FF8A24" : "#101217"
                            border.color: snapshotsCheck.checked ? "#FFA857" : "#34394A"
                            border.width: 1
                            Canvas {
                                visible: snapshotsCheck.checked
                                anchors.centerIn: parent
                                width: 10; height: 10
                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.strokeStyle = "#110B05"
                                    ctx.lineWidth = 2
                                    ctx.beginPath()
                                    ctx.moveTo(1.5, 5.5); ctx.lineTo(4, 8); ctx.lineTo(8.5, 2.5)
                                    ctx.stroke()
                                }
                            }
                        }
                        contentItem: Text { text: snapshotsCheck.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: snapshotsCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
                    }
                }
            }

            // API Keys Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: apiCol.implicitHeight + 32
                radius: 12
                color: "#161820"
                border.color: "#242834"
                border.width: 1

                ColumnLayout {
                    id: apiCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    Text { text: "Authentication & Platform Keys"; color: "#F4F5F8"; font.pixelSize: 15; font.weight: Font.Bold }

                    Text { text: "Microsoft Azure Client ID (enable http://localhost redirect URI for PKCE)"; color: "#AEB5C6"; font.pixelSize: 12 }
                    TextField {
                        id: clientIdField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Azure Application (client) ID"
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                        background: Rectangle { radius: 8; color: "#101217"; border.color: clientIdField.activeFocus ? "#FF8A24" : "#282C3A"; border.width: 1 }
                    }

                    Text { text: "CurseForge Eternal API Key (Modrinth requires zero API key)"; color: "#AEB5C6"; font.pixelSize: 12 }
                    TextField {
                        id: cfKeyField
                        Layout.fillWidth: true; implicitHeight: 38
                        echoMode: TextInput.PasswordEchoOnEdit
                        placeholderText: "Paste CurseForge x-api-key..."
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                        background: Rectangle { radius: 8; color: "#101217"; border.color: cfKeyField.activeFocus ? "#FF8A24" : "#282C3A"; border.width: 1 }
                    }
                }
            }

            // Detected Java Runtimes Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: javaListCol.implicitHeight + 32
                radius: 12
                color: "#161820"
                border.color: "#242834"
                border.width: 1

                ColumnLayout {
                    id: javaListCol
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Detected Local Java Runtimes (" + blaze.javaRuntimes.length + ")"; color: "#F4F5F8"; font.pixelSize: 15; font.weight: Font.Bold; Layout.fillWidth: true }
                        TactileButton { text: "Rescan"; variant: "ghost"; implicitHeight: 30; onClicked: blaze.rescanJava() }
                    }

                    Repeater {
                        model: blaze.javaRuntimes
                        delegate: Rectangle {
                            Layout.fillWidth: true; implicitHeight: 46; radius: 8; color: "#101217"; border.color: "#232734"; border.width: 1
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { text: modelData.label; color: "#F4F5F8"; font.pixelSize: 12; font.weight: Font.Bold }
                                    Text { text: modelData.path; color: "#7E8598"; font.family: "Consolas"; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                }
                                TactileButton { text: "Use"; variant: "ghost"; implicitHeight: 28; onClicked: javaPathField.text = modelData.path }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                TactileButton { text: "Open Data Folder"; variant: "ghost"; implicitHeight: 38; onClicked: blaze.openDataDir() }
                TactileButton { text: "Refresh Mojang Versions"; variant: "ghost"; implicitHeight: 38; onClicked: blaze.refreshVersions() }
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Save Settings"
                    variant: "primary"
                    implicitWidth: 156
                    implicitHeight: 40
                    onClicked: blaze.saveSettings(clientIdField.text, cfKeyField.text, Math.round(defaultRamSlider.value), javaPathField.text, snapshotsCheck.checked)
                }
            }

            Item { implicitHeight: 20 }
        }
    }
}
