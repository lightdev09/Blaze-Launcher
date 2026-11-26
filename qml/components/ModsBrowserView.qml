import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: root
    color: "#0C0C12"

    property string activePlatform: "modrinth"   // "modrinth" or "curseforge"
    property string activeType: "mod"            // "mod", "modpack", "resourcepack", "shader"
    property bool filterToInstance: true

    function openWithType(pt) {
        activeType = pt
        triggerSearch()
    }

    function triggerSearch() {
        var ver = (root.filterToInstance && root.activeType !== "modpack") ? blaze.selectedVersion : ""
        var ldr = (root.filterToInstance && root.activeType === "mod") ? blaze.selectedLoader : ""
        blaze.searchMods(root.activePlatform, searchField.text, root.activeType, ver, ldr)
    }

    onVisibleChanged: {
        if (visible && blaze.modSearchResults.length === 0 && !blaze.modsBusy) {
            triggerSearch()
        }
    }

    FileDialog {
        id: localPackDialog
        title: "Import Modpack (.mrpack or CurseForge .zip)"
        nameFilters: ["Modpacks (*.mrpack *.zip)", "All files (*)"]
        onAccepted: blaze.importModpackFile(selectedFile.toString())
    }

    // Sharp Platform / Category Tab Pill
    component FilterChip: Rectangle {
        id: chip
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: chipTxt.implicitWidth + 22
        implicitHeight: 32
        radius: 2
        color: activeChip ? "#201B3F" : (chipMouse.containsMouse ? "#171726" : "#11111B")
        border.width: 1
        border.color: activeChip ? "#7C5CFF" : "#252538"

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.label
            color: chip.activeChip ? "#FFFFFF" : "#A6A6C2"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.picked()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        // Header + Target Instance Selector + Import Modpack Archive
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Modrinth & CurseForge Hub"
                    color: "#F4F4FC"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                }
                Text {
                    text: root.activeType === "modpack"
                          ? "Installing a modpack creates a ready-to-play instance with its loader, mods, and configs."
                          : ("Target instance: " + blaze.selectedName + " (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")")
                    color: "#8E8EAA"
                    font.pixelSize: 12
                }
            }

            // Instance Switcher right inside Mods Hub
            ComboBox {
                id: targetInstCombo
                visible: root.activeType !== "modpack"
                Layout.preferredWidth: 210
                implicitHeight: 34
                model: blaze.instances
                textRole: "name"

                currentIndex: {
                    for (var i = 0; i < blaze.instances.length; ++i) {
                        if (blaze.instances[i].selected) return i
                    }
                    return 0
                }

                onActivated: function(idx) {
                    if (idx >= 0 && idx < blaze.instances.length) {
                        blaze.selectInstance(blaze.instances[idx].id)
                        root.triggerSearch()
                    }
                }

                contentItem: Text {
                    leftPadding: 10
                    text: "Target: " + blaze.selectedName
                    color: "#F4F4FC"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }

                background: Rectangle {
                    radius: 2
                    color: "#12121C"
                    border.color: "#2C2C44"
                    border.width: 1
                }

                delegate: ItemDelegate {
                    width: targetInstCombo.width
                    height: 30
                    contentItem: Text {
                        text: modelData.name + " (" + modelData.loader + " " + modelData.mcVersion + ")"
                        color: "#F4F4FC"
                        font.pixelSize: 12
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: highlighted ? "#28224A" : "#12121C"
                    }
                }
            }

            TactileButton {
                text: "Import .mrpack / .zip"
                variant: "ghost"
                implicitHeight: 34
                onClicked: localPackDialog.open()
            }
        }

        // Platform Switcher + Content Type Tabs + Version Match Toggle
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            FilterChip {
                label: "Modrinth"
                activeChip: root.activePlatform === "modrinth"
                onPicked: {
                    root.activePlatform = "modrinth"
                    root.triggerSearch()
                }
            }
            FilterChip {
                label: "CurseForge"
                activeChip: root.activePlatform === "curseforge"
                onPicked: {
                    root.activePlatform = "curseforge"
                    root.triggerSearch()
                }
            }

            Rectangle { width: 1; height: 22; color: "#26263A"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

            FilterChip {
                label: "Mods"
                activeChip: root.activeType === "mod"
                onPicked: { root.activeType = "mod"; root.triggerSearch() }
            }
            FilterChip {
                label: "Modpacks"
                activeChip: root.activeType === "modpack"
                onPicked: { root.activeType = "modpack"; root.triggerSearch() }
            }
            FilterChip {
                label: "Resource Packs"
                activeChip: root.activeType === "resourcepack"
                onPicked: { root.activeType = "resourcepack"; root.triggerSearch() }
            }
            FilterChip {
                label: "Shaders"
                activeChip: root.activeType === "shader"
                onPicked: { root.activeType = "shader"; root.triggerSearch() }
            }

            Item { Layout.fillWidth: true }

            CheckBox {
                id: matchInstCheck
                visible: root.activeType !== "modpack"
                checked: root.filterToInstance
                text: "Match " + blaze.selectedVersion
                onCheckedChanged: {
                    root.filterToInstance = checked
                    root.triggerSearch()
                }
                contentItem: Text {
                    text: matchInstCheck.text
                    color: "#C4C4DC"
                    font.pixelSize: 12
                    leftPadding: matchInstCheck.indicator.width + 6
                    verticalAlignment: Text.AlignVCenter
                }
                indicator: Rectangle {
                    implicitWidth: 15
                    implicitHeight: 15
                    y: parent.height / 2 - height / 2
                    radius: 1
                    color: matchInstCheck.checked ? "#6945FF" : "#11111B"
                    border.color: matchInstCheck.checked ? "#9B82FF" : "#34344E"
                    border.width: 1
                }
            }
        }

        // Search Bar Row
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: searchField
                Layout.fillWidth: true
                implicitHeight: 38
                placeholderText: "Search " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") +
                                 " (e.g. Sodium, Iris, Complementary, Cobblemon)..."
                placeholderTextColor: "#62627E"
                color: "#F4F4FC"
                font.pixelSize: 13
                leftPadding: 12
                onAccepted: root.triggerSearch()
                background: Rectangle {
                    radius: 2
                    color: "#11111B"
                    border.color: searchField.activeFocus ? "#7C5CFF" : "#27273C"
                    border.width: 1
                }
            }

            TactileButton {
                text: blaze.modsBusy ? "Working..." : "Search"
                variant: "primary"
                pixelFont: true
                enabledButton: !blaze.modsBusy
                implicitWidth: 118
                implicitHeight: 38
                onClicked: root.triggerSearch()
            }
        }

        // Warning when installing Mods into a Vanilla instance
        Rectangle {
            visible: root.activeType === "mod" && blaze.selectedLoader === "Vanilla"
            Layout.fillWidth: true
            implicitHeight: 34
            radius: 2
            color: "#291E0E"
            border.color: "#D98A2B"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                Text {
                    text: "Selected instance '" + blaze.selectedName + "' uses Vanilla. Switch it to Fabric or Quilt to load .jar mods!"
                    color: "#FFD59E"
                    font.pixelSize: 12
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                TactileButton {
                    text: "Switch to Fabric"
                    variant: "amber"
                    fontSize: 11
                    implicitHeight: 24
                    onClicked: {
                        blaze.setInstanceLoader(blaze.selectedId, "Fabric", "")
                        root.triggerSearch()
                    }
                }
            }
        }

        // Status / Progress line when downloading mods or modpacks
        Rectangle {
            visible: blaze.modsStatus.length > 0
            Layout.fillWidth: true
            implicitHeight: 32
            radius: 2
            color: "#131126"
            border.color: "#3D3373"
            border.width: 1

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 12
                text: blaze.modsStatus
                color: "#CEC2FF"
                font.pixelSize: 12
            }
        }

        // Search Results List
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 2
            color: "#0E0E16"
            border.color: "#212133"
            border.width: 1

            ListView {
                id: resultsList
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6
                clip: true
                model: blaze.modSearchResults

                delegate: Rectangle {
                    width: resultsList.width
                    height: 76
                    radius: 2
                    color: rowHover.containsMouse ? "#171726" : "#12121D"
                    border.color: rowHover.containsMouse ? "#383263" : "#222234"
                    border.width: 1

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 14
                        spacing: 12

                        // Project Icon
                        Rectangle {
                            Layout.preferredWidth: 48
                            Layout.preferredHeight: 48
                            radius: 2
                            color: "#1B1930"
                            border.color: "#2E2B4F"
                            border.width: 1
                            clip: true

                            Image {
                                visible: (modelData.iconUrl || "").length > 0
                                anchors.fill: parent
                                source: modelData.iconUrl || ""
                                fillMode: Image.PreserveAspectCrop
                            }

                            Text {
                                visible: (modelData.iconUrl || "").length === 0
                                anchors.centerIn: parent
                                text: (modelData.title || "M").substring(0, 2).toUpperCase()
                                color: "#B5A3FF"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 14
                            }
                        }

                        // Title, Author, Summary
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            RowLayout {
                                spacing: 8
                                Text {
                                    text: modelData.title
                                    color: "#F4F4FC"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: (modelData.author || "").length > 0
                                    text: "by " + modelData.author
                                    color: "#8888A6"
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    radius: 2
                                    color: "#1B1833"
                                    border.color: "#3A3366"
                                    border.width: 1
                                    implicitWidth: dlTxt.implicitWidth + 10
                                    implicitHeight: 18
                                    Text {
                                        id: dlTxt
                                        anchors.centerIn: parent
                                        text: modelData.downloadsLabel
                                        color: "#B9ABFF"
                                        font.family: "Consolas"
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Text {
                                text: modelData.summary
                                color: "#9C9CB8"
                                font.pixelSize: 12
                                maximumLineCount: 2
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        TactileButton {
                            text: modelData.projectType === "modpack" ? "Create Instance" : "Install"
                            variant: modelData.projectType === "modpack" ? "emerald" : "primary"
                            pixelFont: true
                            fontSize: 11
                            enabledButton: !blaze.modsBusy
                            implicitWidth: modelData.projectType === "modpack" ? 148 : 104
                            implicitHeight: 34
                            onClicked: {
                                if (modelData.projectType === "modpack") {
                                    blaze.installModpackFromHub(modelData.platform, modelData.projectId, "")
                                } else {
                                    blaze.installProjectToSelected(
                                        modelData.platform,
                                        modelData.projectId,
                                        modelData.projectType,
                                        modelData.title
                                    )
                                }
                            }
                        }
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }

            // Empty / Error message inside list area
            ColumnLayout {
                visible: blaze.modSearchResults.length === 0
                anchors.centerIn: parent
                width: Math.min(520, parent.width - 40)
                spacing: 8

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: blaze.modsBusy
                          ? "Querying " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") + "..."
                          : (blaze.modsError.length > 0 ? "Platform Notice" : "No projects matched")
                    color: blaze.modsError.length > 0 ? "#FF949E" : "#E0E0F2"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsError.length > 0
                          ? blaze.modsError
                          : "Try clearing the search query or unchecking the version filter."
                    color: "#9494B2"
                    font.pixelSize: 12
                }
            }
        }
    }
}
