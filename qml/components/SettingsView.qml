import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    color: "#111318"

    readonly property var depPolicyKeys: ["ask", "always", "never"]
    readonly property var depPolicyLabels: [
        "Ask every time when missing dependencies are found",
        "Always install required dependencies automatically",
        "Never install dependencies automatically"
    ]
    property string selectedDepPolicy: blaze.dependencyInstallPolicy || "ask"

    function syncDepCombo() {
        var idx = depPolicyKeys.indexOf(selectedDepPolicy)
        depPolicyCombo.currentIndex = idx >= 0 ? idx : 0
    }

    Connections {
        target: blaze
        function onSettingsChanged() {
            selectedDepPolicy = blaze.dependencyInstallPolicy || "ask"
            syncDepCombo()
        }
    }

    Component.onCompleted: {
        clientIdField.text = blaze.msClientId
        cfKeyField.text = blaze.cfApiKey
        defaultRamSlider.value = blaze.defaultRamMb
        javaPathField.text = blaze.customJavaPath
        snapshotsCheck.checked = blaze.showSnapshots
        selectedDepPolicy = blaze.dependencyInstallPolicy || "ask"
        syncDepCombo()
    }

    component OreFieldBg: Rectangle {
        property bool focused: false
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: "#0E1016"
            border.color: parent.focused ? "#FF8A24" : "#292F40"
            border.width: 1
        }
    }

    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(900, root.availableWidth - 48)
            x: 24
            y: 22
            spacing: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Launcher Settings"
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: "Configure global Java defaults, memory allocation, Microsoft OAuth client ID, and CurseForge API key."
                    color: "#939AAC"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                }
            }

            Rectangle {
                visible: blaze.settingsNotice.length > 0
                Layout.fillWidth: true
                implicitHeight: 40
                color: "#050608"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "#11281A"; border.color: "#27B862"; border.width: 1
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    text: blaze.settingsNotice
                    color: "#8FF5B6"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                }
            }

            // Java & Memory Beveled Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: memCol.implicitHeight + 36
                color: "#050608"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "#161922"; border.color: "#282E3E"; border.width: 1
                }

                ColumnLayout {
                    id: memCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 10

                    Text { text: "Java & Memory Defaults"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 13 }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "DEFAULT MAXIMUM MEMORY (RAM)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                        Text { text: Math.round(defaultRamSlider.value) + " MB"; color: "#FFA652"; font.family: blaze.monoFontFamily; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    Slider {
                        id: defaultRamSlider
                        Layout.fillWidth: true
                        from: 1024; to: 16384; stepSize: 512; value: blaze.defaultRamMb
                        background: Rectangle {
                            x: defaultRamSlider.leftPadding
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - 5
                            width: defaultRamSlider.availableWidth
                            height: 10
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: "#0E1016"
                                Rectangle {
                                    width: defaultRamSlider.visualPosition * parent.width
                                    height: parent.height
                                    color: "#DF6214"
                                }
                            }
                        }
                        handle: Rectangle {
                            x: defaultRamSlider.leftPadding + defaultRamSlider.visualPosition * (defaultRamSlider.availableWidth - width)
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - height / 2
                            implicitWidth: 14; implicitHeight: 22
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: "#F4F5F8"; border.color: "#FF8A24"; border.width: 1
                            }
                        }
                    }

                    Text { text: "GLOBAL JAVA EXECUTABLE OVERRIDE (BLANK = AUTO MATCH)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: javaPathField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Auto-detect Java 8 / 17 / 21 / 25 per Minecraft version"
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: javaPathField.activeFocus }
                    }

                    CheckBox {
                        id: snapshotsCheck
                        text: "Include Minecraft Snapshot builds in version dropdowns"
                        checked: blaze.showSnapshots
                        indicator: Rectangle {
                            implicitWidth: 20; implicitHeight: 20
                            y: parent.height / 2 - height / 2
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: snapshotsCheck.checked ? "#DF6214" : "#141720"
                                border.color: snapshotsCheck.checked ? "#FFA45C" : "#343B4E"
                                border.width: 1
                                Canvas {
                                    visible: snapshotsCheck.checked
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
                        contentItem: Text { text: snapshotsCheck.text; color: "#D6DCE8"; font.family: "Segoe UI"; font.pixelSize: 12; leftPadding: snapshotsCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
                    }

                    OreComboBox {
                        id: depPolicyCombo
                        Layout.fillWidth: true
                        implicitHeight: 46
                        label: "REQUIRED MOD DEPENDENCIES"
                        model: depPolicyLabels
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < depPolicyKeys.length) {
                                selectedDepPolicy = depPolicyKeys[idx]
                            }
                        }
                    }
                }
            }

            // API Keys Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: apiCol.implicitHeight + 44
                color: "#050608"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "#161922"; border.color: "#282E3E"; border.width: 1
                }

                ColumnLayout {
                    id: apiCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 22
                    spacing: 12

                    Text { text: "Authentication & Platform Keys"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 13 }

                    Text { text: "MICROSOFT AZURE CLIENT ID (HTTP://LOCALHOST REDIRECT FOR PKCE)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: clientIdField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Azure Application (client) ID"
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: clientIdField.activeFocus }
                    }

                    Text { text: "CURSEFORGE ETERNAL API KEY (MODRINTH REQUIRES ZERO KEY)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: cfKeyField
                        Layout.fillWidth: true; implicitHeight: 38
                        echoMode: TextInput.PasswordEchoOnEdit
                        placeholderText: "Paste CurseForge x-api-key..."
                        placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: cfKeyField.activeFocus }
                    }
                }
            }

            // Detected Java Runtimes Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: javaListCol.implicitHeight + 36
                color: "#050608"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "#161922"; border.color: "#282E3E"; border.width: 1
                }

                ColumnLayout {
                    id: javaListCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Detected Local Java Runtimes (" + blaze.javaRuntimes.length + ")"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 13; Layout.fillWidth: true }
                        TactileButton { text: "Rescan"; variant: "ghost"; fontSize: 11; implicitHeight: 32; onClicked: blaze.rescanJava() }
                    }

                    Repeater {
                        model: blaze.javaRuntimes
                        delegate: Rectangle {
                            Layout.fillWidth: true; implicitHeight: 48; color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: "#0E1016"; border.color: "#262B3A"; border.width: 1
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: modelData.label; color: "#F4F5F8"; font.family: "Segoe UI"; font.pixelSize: 12; font.weight: Font.Bold }
                                    Text { text: modelData.path; color: "#7E869A"; font.family: blaze.monoFontFamily; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                }
                                TactileButton { text: "Use"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: javaPathField.text = modelData.path }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                TactileButton { text: "Data Folder"; variant: "ghost"; fontSize: 11; implicitHeight: 40; onClicked: blaze.openDataDir() }
                TactileButton { text: "Refresh Versions"; variant: "ghost"; fontSize: 11; implicitHeight: 40; onClicked: blaze.refreshVersions() }
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Save Settings"
                    variant: "primary"
                    fontSize: 12
                    implicitWidth: 168
                    implicitHeight: 42
                    onClicked: blaze.saveSettings(clientIdField.text, cfKeyField.text, Math.round(defaultRamSlider.value), javaPathField.text, snapshotsCheck.checked, selectedDepPolicy)
                }
            }

            Item { implicitHeight: 20 }
        }
    }
}
