import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: root
    color: "#111318"

    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)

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
        if (visible) {
            blaze.checkInstalledContentUpdates()
            if (blaze.modSearchResults.length === 0 && !blaze.modsBusy) {
                triggerSearch()
            }
        }
    }

    FileDialog {
        id: localPackDialog
        title: "Import Modpack or Instance (.mrpack / .zip)"
        nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
        onAccepted: blaze.importModpackFile(selectedFile.toString())
    }

    // Beveled OreUI Filter Chip
    component FilterChip: Rectangle {
        id: chip
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: chipTxt.implicitWidth + 28
        implicitHeight: 36
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: chip.activeChip ? "#271A11" : (chipMouse.containsMouse ? "#1E2330" : "#151822")
            border.width: 1
            border.color: chip.activeChip ? "#FF8A24" : (chipMouse.containsMouse ? "#384056" : "#272C3D")

            Rectangle {
                visible: chip.activeChip
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: "#FF8A24"
            }
        }

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.label
            color: chip.activeChip ? "#FFB067" : "#AEB5C6"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
            font.weight: Font.Normal
            font.hintingPreference: Font.PreferFullHinting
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

        // Top Header + Stacked OreComboBox Target Selector
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Discover Content"
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: root.activeType === "modpack"
                          ? "Install any Modrinth or CurseForge modpack directly as a ready-to-play instance."
                          : ("Installing into: " + blaze.selectedName + " (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")")
                    color: "#969EB2"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            OreComboBox {
                id: targetInstCombo
                visible: root.activeType !== "modpack"
                Layout.preferredWidth: 236
                implicitHeight: 46
                label: "TARGET INSTANCE"
                displayValue: blaze.selectedName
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
            }

            TactileButton {
                text: "Import .mrpack"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 46
                onClicked: localPackDialog.open()
            }
        }

        // Platform + Content Type Beveled Chips
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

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

            Rectangle { width: 2; height: 22; color: "#252A38"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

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
                text: "MC " + blaze.selectedVersion
                onCheckedChanged: {
                    root.filterToInstance = checked
                    root.triggerSearch()
                }
                indicator: Rectangle {
                    implicitWidth: 20
                    implicitHeight: 20
                    y: parent.height / 2 - height / 2
                    color: "#050608"
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: matchInstCheck.checked ? "#DF6214" : "#141720"
                        border.color: matchInstCheck.checked ? "#FFA45C" : "#343B4E"
                        border.width: 1
                        Canvas {
                            visible: matchInstCheck.checked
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
                    text: matchInstCheck.text
                    color: "#D0D6E5"
                    font.family: blaze.monoFontFamily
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
                implicitHeight: 42
                placeholderText: "Search " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") +
                                 " (Sodium, Iris, Complementary, Cobblemon, JEI)..."
                placeholderTextColor: "#666D80"
                color: "#F4F5F8"
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 14
                onAccepted: root.triggerSearch()
                background: Rectangle {
                    color: "#050608"
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#0E1016"
                        border.color: searchField.activeFocus ? "#FF8A24" : "#292F40"
                        border.width: 1
                    }
                }
            }

            TactileButton {
                text: blaze.modsBusy ? "Searching" : "Search"
                variant: "primary"
                fontSize: 12
                enabledButton: !blaze.modsBusy
                implicitWidth: 128
                implicitHeight: 42
                onClicked: root.triggerSearch()
            }
        }

        // Loader Notice if Target Instance is Vanilla
        Rectangle {
            visible: root.activeType === "mod" && blaze.selectedLoader === "Vanilla"
            Layout.fillWidth: true
            implicitHeight: 44
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#251A10"
                border.color: "#E08224"
                border.width: 1
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 14
                spacing: 10
                Text {
                    text: "'" + blaze.selectedName + "' is currently set to Vanilla. Enable Fabric to run mods."
                    color: "#FFD8B0"
                    font.family: "Segoe UI"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "Switch to Fabric"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 30
                    onClicked: {
                        blaze.setInstanceLoader(blaze.selectedId, "Fabric", "")
                        root.triggerSearch()
                    }
                }
            }
        }

        // Mod & Modpack Results List (with native WIC WebP + PNG/SVG ModIconProvider!)
        ListView {
            id: resultsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            model: blaze.modSearchResults

            delegate: Rectangle {
                width: resultsList.width
                height: 88
                color: "#050608"

                readonly property bool isModpackRow: modelData.projectType === "modpack"
                readonly property string itemState: isModpackRow ? "none" : (modelData.installState || "none")
                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyProjectId === modelData.projectId

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: rowHover.containsMouse ? "#1D212E" : "#161922"
                    border.color: itemState === "update"
                                  ? "#B87822"
                                  : (itemState === "installed"
                                     ? "#255939"
                                     : (rowHover.containsMouse ? "#3B435B" : "#272C3D"))
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }
                }

                MouseArea {
                    id: rowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestOpenProject(
                        modelData.platform || "modrinth",
                        modelData.projectId || "",
                        modelData.title || "",
                        modelData.iconKey || "",
                        modelData.projectType || "mod"
                    )
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    // Sharp Beveled Mod Icon Thumbnail (supports .webp, .png, .jpg, .svg!)
                    Rectangle {
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        color: "#050608"

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#1F2432"
                            border.color: "#32384C"
                            border.width: 1
                            clip: true

                            Image {
                                id: modIconImg
                                anchors.fill: parent
                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                asynchronous: true
                                smooth: true
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }

                            Text {
                                visible: modIconImg.status !== Image.Ready
                                anchors.centerIn: parent
                                text: (modelData.title || "MC").substring(0, 2).toUpperCase()
                                color: "#FF9F4A"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: modelData.title
                                color: "#F4F5F8"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                                font.hintingPreference: Font.PreferFullHinting
                                elide: Text.ElideRight
                                Layout.maximumWidth: resultsList.width * 0.42
                            }
                            Text {
                                visible: (modelData.author || "").length > 0
                                text: "by " + modelData.author
                                color: "#8890A4"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                color: "#0E1016"
                                border.color: "#2B3144"
                                border.width: 1
                                implicitWidth: dlTxt.implicitWidth + 12
                                implicitHeight: 20
                                Text {
                                    id: dlTxt
                                    anchors.centerIn: parent
                                    text: modelData.downloadsLabel
                                    color: "#B4BCD0"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            text: modelData.summary
                            color: "#9AA2B5"
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: {
                            if (parent.parent.isModpackRow) return "Install Pack"
                            if (parent.parent.isThisBusy) return parent.parent.itemState === "update" ? "Updating" : "Installing"
                            if (parent.parent.itemState === "installed") return "Installed"
                            if (parent.parent.itemState === "update") return "Update"
                            return "Install"
                        }
                        iconKind: (!parent.parent.isModpackRow && !parent.parent.isThisBusy && parent.parent.itemState === "installed") ? "check" : ""
                        variant: {
                            if (parent.parent.isModpackRow) return "emerald"
                            if (parent.parent.isThisBusy) return "ghost"
                            if (parent.parent.itemState === "installed") return "installed"
                            if (parent.parent.itemState === "update") return "amber"
                            return "primary"
                        }
                        fontSize: 11
                        enabledButton: !blaze.modsBusy && (parent.parent.isModpackRow || parent.parent.itemState !== "installed")
                        implicitWidth: parent.parent.isModpackRow ? 136 : 124
                        implicitHeight: 38
                        ToolTip.visible: isHovered && !parent.parent.isModpackRow &&
                                         (parent.parent.itemState === "update" || parent.parent.itemState === "installed")
                        ToolTip.delay: 200
                        ToolTip.text: parent.parent.itemState === "update"
                                      ? ("Update available: " + (modelData.installedVersion || "current") + " -> " + (modelData.latestVersion || "latest"))
                                      : ("Already installed in '" + blaze.selectedName + "' (" + (modelData.installedVersion || modelData.installedFileName || "latest") + ")")
                        onClicked: {
                            if (parent.parent.isModpackRow) {
                                blaze.installModpackFromHub(modelData.platform, modelData.projectId, "")
                            } else {
                                blaze.installOrUpdateProject(
                                    modelData.platform,
                                    modelData.projectId,
                                    modelData.projectType,
                                    modelData.title,
                                    modelData.slug || "",
                                    modelData.installedFileName || "",
                                    modelData.iconUrl || ""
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
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsError.length > 0
                          ? blaze.modsError
                          : "Try broadening your search or toggling off the version filter."
                    color: "#8E95A8"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                }
            }
        }
    }
}
