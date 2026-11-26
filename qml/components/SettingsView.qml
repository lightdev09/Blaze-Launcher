import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    clip: true
    contentWidth: availableWidth

    Component.onCompleted: {
        clientIdField.text = blaze.msClientId
        cfKeyField.text = blaze.cfApiKey
        defaultRamSlider.value = blaze.defaultRamMb
        javaPathField.text = blaze.customJavaPath
        snapshotsCheck.checked = blaze.showSnapshots
    }

    ColumnLayout {
        width: Math.min(880, root.availableWidth - 48)
        x: 24
        y: 22
        spacing: 14

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Text {
                text: "Launcher Settings"
                color: "#F4F4FA"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 18
            }
            Text {
                text: "Global Java runtime discovery, default memory allocation, Microsoft OAuth client ID, and launcher directories."
                color: "#8D8DA8"
                font.family: "Segoe UI"
                font.pixelSize: 12
            }
        }

        Rectangle {
            visible: blaze.settingsNotice.length > 0
            Layout.fillWidth: true
            implicitHeight: 36
            radius: 2
            color: "#11291D"
            border.color: "#27B862"
            border.width: 1

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 12
                text: blaze.settingsNotice
                color: "#8FF5B6"
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }

        // Memory & Versions Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: memCol.implicitHeight + 28
            radius: 2
            color: "#12121C"
            border.color: "#252538"
            border.width: 1

            ColumnLayout {
                id: memCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Text {
                    text: "Java & Memory Defaults"
                    color: "#F2F2FA"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Default Maximum Memory (RAM)"
                        color: "#C4C4DC"
                        font.pixelSize: 12
                        Layout.fillWidth: true
                    }
                    Text {
                        text: Math.round(defaultRamSlider.value) + " MB"
                        color: "#A996FF"
                        font.family: "Consolas"
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                }

                Slider {
                    id: defaultRamSlider
                    Layout.fillWidth: true
                    from: 1024
                    to: 16384
                    stepSize: 512
                    value: blaze.defaultRamMb

                    background: Rectangle {
                        x: defaultRamSlider.leftPadding
                        y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - 3
                        width: defaultRamSlider.availableWidth
                        height: 6
                        radius: 0
                        color: "#0A0A10"
                        border.color: "#27273B"
                        border.width: 1
                        Rectangle {
                            width: defaultRamSlider.visualPosition * parent.width
                            height: parent.height
                            color: "#6945FF"
                        }
                    }

                    handle: Rectangle {
                        x: defaultRamSlider.leftPadding + defaultRamSlider.visualPosition * (defaultRamSlider.availableWidth - width)
                        y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - height / 2
                        implicitWidth: 14
                        implicitHeight: 18
                        radius: 1
                        color: "#F2F2FA"
                        border.color: "#6945FF"
                        border.width: 2
                    }
                }

                Text {
                    text: "Global Java Executable Override (leave blank for automatic per-MC-version matching)"
                    color: "#9C9CB8"
                    font.pixelSize: 12
                }

                TextField {
                    id: javaPathField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "Auto-detect (Java 8 / 17 / 21 / 25 selected automatically per Minecraft version)"
                    placeholderTextColor: "#62627A"
                    color: "#F2F2FA"
                    font.family: "Consolas"
                    font.pixelSize: 12
                    leftPadding: 10
                    background: Rectangle {
                        radius: 2
                        color: "#0B0B12"
                        border.color: javaPathField.activeFocus ? "#7857FF" : "#28283C"
                        border.width: 1
                    }
                }

                CheckBox {
                    id: snapshotsCheck
                    text: "Include Minecraft Snapshot builds in version lists"
                    checked: blaze.showSnapshots
                    contentItem: Text {
                        text: snapshotsCheck.text
                        color: "#D0D0E6"
                        font.pixelSize: 12
                        leftPadding: snapshotsCheck.indicator.width + 8
                        verticalAlignment: Text.AlignVCenter
                    }
                    indicator: Rectangle {
                        implicitWidth: 16
                        implicitHeight: 16
                        y: parent.height / 2 - height / 2
                        radius: 1
                        color: snapshotsCheck.checked ? "#6945FF" : "#0B0B12"
                        border.color: snapshotsCheck.checked ? "#9B82FF" : "#34344E"
                        border.width: 1
                    }
                }
            }
        }

        // Microsoft OAuth Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: oauthCol.implicitHeight + 28
            radius: 2
            color: "#12121C"
            border.color: "#252538"
            border.width: 1

            ColumnLayout {
                id: oauthCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                Text {
                    text: "Microsoft OAuth Client ID"
                    color: "#F2F2FA"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                }

                Text {
                    text: "Optional custom Azure Entra Application (client) ID approved for Xbox Live / Minecraft Services."
                    color: "#8D8DA8"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                TextField {
                    id: clientIdField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "Azure App Client ID (enable http://localhost redirect URI for PKCE)"
                    placeholderTextColor: "#62627A"
                    color: "#F2F2FA"
                    font.family: "Consolas"
                    font.pixelSize: 12
                    leftPadding: 10
                    background: Rectangle {
                        radius: 2
                        color: "#0B0B12"
                        border.color: clientIdField.activeFocus ? "#7857FF" : "#28283C"
                        border.width: 1
                    }
                }

                Text {
                    text: "CurseForge Eternal API Key (Modrinth works with zero key)"
                    color: "#F2F2FA"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                    Layout.topMargin: 6
                }

                Text {
                    text: "Required only when searching or installing mods/modpacks from CurseForge Core API v1."
                    color: "#8D8DA8"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                TextField {
                    id: cfKeyField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    echoMode: TextInput.PasswordEchoOnEdit
                    placeholderText: "Paste $2a$10$... CurseForge Eternal API key"
                    placeholderTextColor: "#62627A"
                    color: "#F2F2FA"
                    font.family: "Consolas"
                    font.pixelSize: 12
                    leftPadding: 10
                    background: Rectangle {
                        radius: 2
                        color: "#0B0B12"
                        border.color: cfKeyField.activeFocus ? "#7857FF" : "#28283C"
                        border.width: 1
                    }
                }
            }
        }

        // Detected Java Runtimes Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: javaListCol.implicitHeight + 28
            radius: 2
            color: "#12121C"
            border.color: "#252538"
            border.width: 1

            ColumnLayout {
                id: javaListCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Detected Java Runtimes (" + blaze.javaRuntimes.length + ")"
                        color: "#F2F2FA"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 13
                        Layout.fillWidth: true
                    }
                    TactileButton {
                        text: "Rescan Java"
                        variant: "ghost"
                        implicitHeight: 30
                        onClicked: blaze.rescanJava()
                    }
                }

                Repeater {
                    model: blaze.javaRuntimes
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        radius: 2
                        color: "#0B0B12"
                        border.color: "#222234"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: modelData.label
                                    color: "#E8E8F6"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }
                                Text {
                                    text: modelData.path
                                    color: "#7E7E9A"
                                    font.family: "Consolas"
                                    font.pixelSize: 11
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            TactileButton {
                                text: "Use"
                                variant: "ghost"
                                implicitHeight: 26
                                onClicked: javaPathField.text = modelData.path
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TactileButton {
                text: "Open Launcher Data Folder"
                variant: "ghost"
                implicitHeight: 36
                onClicked: blaze.openDataDir()
            }

            TactileButton {
                text: "Refresh Mojang Manifest"
                variant: "ghost"
                implicitHeight: 36
                onClicked: blaze.refreshVersions()
            }

            Item { Layout.fillWidth: true }

            TactileButton {
                text: "Save Settings"
                variant: "primary"
                pixelFont: true
                implicitWidth: 156
                implicitHeight: 38
                onClicked: blaze.saveSettings(
                    clientIdField.text,
                    cfKeyField.text,
                    Math.round(defaultRamSlider.value),
                    javaPathField.text,
                    snapshotsCheck.checked
                )
            }
        }

        Item { implicitHeight: 20 }
    }
}
