import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: root
    color: "#121317"

    property string activePlatform: "modrinth"
    property string activeType: "mod"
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
        title: "Import Modpack or Instance (.mrpack / .zip)"
        nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
        onAccepted: blaze.importModpackFile(selectedFile.toString())
    }

    component FilterChip: Rectangle {
        id: chip
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: chipTxt.implicitWidth + 24
        implicitHeight: 34
        radius: 8
        color: activeChip ? "#281B12" : (chipMouse.containsMouse ? "#1D202A" : "#161820")
        border.width: 1
        border.color: activeChip ? "#FF8A24" : "#262A36"
        Behavior on color { ColorAnimation { duration: 110 } }

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.label
            color: chip.activeChip ? "#FFA652" : "#A8AFBF"
            font.family: "Segoe UI"
            font.pixelSize: 12
            font.weight: chip.activeChip ? Font.Bold : Font.DemiBold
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
        anchors.margins: 24
        spacing: 14

        // Top Header + Instance Target Selector
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Discover Content"
                    color: "#F4F5F8"
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }
                Text {
                    text: root.activeType === "modpack"
                          ? "Install any Modrinth or CurseForge modpack directly as a ready-to-play instance."
                          : ("Installing into: " + blaze.selectedName + " (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")")
                    color: "#939AAC"
                    font.pixelSize: 13
                }
            }

            ComboBox {
                id: targetInstCombo
                visible: root.activeType !== "modpack"
                Layout.preferredWidth: 220
                implicitHeight: 36
                model: blaze.instances
                textRole: "name"
                currentIndex: {
                    for (var i = 0; i < blaze.instances.length; ++i)
                        if (blaze.instances[i].selected) return i
                    return 0
                }
                onActivated: function(idx) {
                    if (idx >= 0 && idx < blaze.instances.length) {
                        blaze.selectInstance(blaze.instances[idx].id)
                        root.triggerSearch()
                    }
                }
                contentItem: Text {
                    leftPadding: 12
                    rightPadding: 24
                    text: "Target: " + blaze.selectedName
                    color: "#F4F5F8"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: Rectangle {
                    radius: 8
                    color: "#161820"
                    border.color: "#292E3C"
                    border.width: 1
                }
            }

            TactileButton {
                text: "Import .mrpack / .zip"
                variant: "ghost"
                implicitHeight: 36
                onClicked: localPackDialog.open()
            }
        }

        // Platform + Content Type Chips
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            FilterChip {
                label: "Modrinth"
                activeChip: root.activePlatform === "modrinth"
                onPicked: { root.activePlatform = "modrinth"; root.triggerSearch() }
            }
            FilterChip {
                label: "CurseForge"
                activeChip: root.activePlatform === "curseforge"
                onPicked: { root.activePlatform = "curseforge"; root.triggerSearch() }
            }

            Rectangle { width: 1; height: 20; color: "#262A36"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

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
                text: "Filter for MC " + blaze.selectedVersion
                onCheckedChanged: {
                    root.filterToInstance = checked
                    root.triggerSearch()
                }
                indicator: Rectangle {
                    implicitWidth: 18
                    implicitHeight: 18
                    y: parent.height / 2 - height / 2
                    radius: 5
                    color: matchInstCheck.checked ? "#FF8A24" : "#161820"
                    border.color: matchInstCheck.checked ? "#FFA857" : "#34394A"
                    border.width: 1
                    Canvas {
                        visible: matchInstCheck.checked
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
                contentItem: Text {
                    text: matchInstCheck.text
                    color: "#C4CAD8"
                    font.pixelSize: 12
                    leftPadding: matchInstCheck.indicator.width + 8
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        // Search Input Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TextField {
                id: searchField
                Layout.fillWidth: true
                implicitHeight: 40
                placeholderText: "Search " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") +
                                 " (Sodium, Iris, Complementary, Cobblemon, JEI)..."
                placeholderTextColor: "#666D80"
                color: "#F4F5F8"
                font.pixelSize: 13
                leftPadding: 14
                onAccepted: root.triggerSearch()
                background: Rectangle {
                    radius: 10
                    color: "#161820"
                    border.color: searchField.activeFocus ? "#FF8A24" : "#272B38"
                    border.width: 1
                }
            }

            TactileButton {
                text: blaze.modsBusy ? "Searching..." : "Search"
                variant: "primary"
                enabledButton: !blaze.modsBusy
                implicitWidth: 118
                implicitHeight: 40
                cornerRadius: 10
                onClicked: root.triggerSearch()
            }
        }

        // Helpful Loader Notice if Target Instance is Vanilla
        Rectangle {
            visible: root.activeType === "mod" && blaze.selectedLoader === "Vanilla"
            Layout.fillWidth: true
            implicitHeight: 42
            radius: 10
            color: "#261B10"
            border.color: "#E08224"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 12
                spacing: 10
                Text {
                    text: "'" + blaze.selectedName + "' is currently set to Vanilla. Enable Fabric to load mods!"
                    color: "#FFD8B0"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "Switch to Fabric"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 28
                    onClicked: {
                        blaze.setInstanceLoader(blaze.selectedId, "Fabric", "")
                        root.triggerSearch()
                    }
                }
            }
        }

        // Results List
        ListView {
            id: resultsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            clip: true
            model: blaze.modSearchResults

            delegate: Rectangle {
                width: resultsList.width
                height: 84
                radius: 12
                color: rowHover.containsMouse ? "#1D202B" : "#161820"
                border.color: rowHover.containsMouse ? "#363C4E" : "#242834"
                border.width: 1
                Behavior on color { ColorAnimation { duration: 110 } }

                MouseArea { id: rowHover; anchors.fill: parent; hoverEnabled: true }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 54
                        Layout.preferredHeight: 54
                        radius: 10
                        color: "#202430"
                        border.color: "#2E3344"
                        border.width: 1
                        clip: true

                        Image {
                            id: modIconImg
                            anchors.fill: parent
                            source: modelData.iconUrl || ""
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }

                        Text {
                            visible: modIconImg.status !== Image.Ready
                            anchors.centerIn: parent
                            text: (modelData.title || "MC").substring(0, 2).toUpperCase()
                            color: "#FF9F4A"
                            font.pixelSize: 16
                            font.weight: Font.Bold
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            spacing: 8
                            Text {
                                text: modelData.title
                                color: "#F4F5F8"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }
                            Text {
                                visible: (modelData.author || "").length > 0
                                text: "by " + modelData.author
                                color: "#8890A4"
                                font.pixelSize: 12
                            }
                            Rectangle {
                                radius: 6
                                color: "#222633"
                                implicitWidth: dlTxt.implicitWidth + 12
                                implicitHeight: 20
                                Text {
                                    id: dlTxt
                                    anchors.centerIn: parent
                                    text: modelData.downloadsLabel
                                    color: "#AEB6C8"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Text {
                            text: modelData.summary
                            color: "#9AA1B4"
                            font.pixelSize: 12
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: modelData.projectType === "modpack" ? "Install Pack" : "Install"
                        variant: modelData.projectType === "modpack" ? "emerald" : "primary"
                        enabledButton: !blaze.modsBusy
                        implicitWidth: modelData.projectType === "modpack" ? 126 : 98
                        implicitHeight: 36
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

            ColumnLayout {
                visible: blaze.modSearchResults.length === 0
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 40)
                spacing: 6

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: blaze.modsBusy
                          ? "Loading projects..."
                          : (blaze.modsError.length > 0 ? "Configuration Notice" : "No matching projects")
                    color: "#F4F5F8"
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsError.length > 0
                          ? blaze.modsError
                          : "Try broadening your search or toggling off the version filter."
                    color: "#8E95A8"
                    font.pixelSize: 13
                }
            }
        }
    }
}
