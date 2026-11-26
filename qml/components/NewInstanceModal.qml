import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 540
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal openModpacksTab()

    property string selectedLoaderOpt: "Vanilla"
    property string createMode: "custom" // "custom" or "modpack"
    property string packPlatform: "modrinth"

    onOpened: {
        nameField.text = "New Instance"
        selectedLoaderOpt = "Vanilla"
        createMode = "custom"
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
    }

    FileDialog {
        id: importPackFileDlg
        title: "Select Modpack or Exported Instance (.mrpack or .zip)"
        nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
        onAccepted: {
            blaze.importModpackFile(selectedFile.toString())
            modal.close()
        }
    }

    Overlay.modal: Rectangle {
        color: "#B806060A"
    }

    background: Rectangle {
        color: "#12121C"
        radius: 2
        border.color: "#32324E"
        border.width: 1
    }

    component OptionBtn: Rectangle {
        id: opt
        property string label: ""
        property bool activeOpt: false
        signal chosen()

        Layout.fillWidth: true
        implicitHeight: 34
        radius: 2
        color: activeOpt ? "#201B3F" : (optMouse.containsMouse ? "#171726" : "#0B0B12")
        border.width: 1
        border.color: activeOpt ? "#7C5CFF" : "#27273C"

        Text {
            anchors.centerIn: parent
            text: opt.label
            color: opt.activeOpt ? "#FFFFFF" : "#A6A6C2"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
        }

        MouseArea {
            id: optMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: opt.chosen()
        }
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 20

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Create New Instance"
                color: "#F4F4FC"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 16
                Layout.fillWidth: true
            }
            TactileButton {
                text: "Close"
                variant: "ghost"
                implicitHeight: 28
                onClicked: modal.close()
            }
        }

        // Mode Tabs: [Custom Instance] | [From Modpack (Modrinth / CurseForge)]
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            OptionBtn {
                label: "Custom Instance"
                activeOpt: modal.createMode === "custom"
                onChosen: modal.createMode = "custom"
            }

            OptionBtn {
                label: "Modpack (Modrinth / CF)"
                activeOpt: modal.createMode === "modpack"
                onChosen: {
                    modal.createMode = "modpack"
                    blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                }
            }
        }

        // =====================================================================
        // MODE 1: CUSTOM VANILLA / FABRIC / QUILT INSTANCE
        // =====================================================================
        ColumnLayout {
            visible: modal.createMode === "custom"
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: "INSTANCE NAME"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.9
            }

            TextField {
                id: nameField
                Layout.fillWidth: true
                implicitHeight: 36
                text: "New Instance"
                color: "#F4F4FC"
                font.pixelSize: 13
                leftPadding: 10
                background: Rectangle {
                    radius: 2
                    color: "#090910"
                    border.color: nameField.activeFocus ? "#7857FF" : "#27273C"
                    border.width: 1
                }
            }

            Text {
                text: "MOD LOADER"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.9
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                OptionBtn {
                    label: "Vanilla"
                    activeOpt: modal.selectedLoaderOpt === "Vanilla"
                    onChosen: modal.selectedLoaderOpt = "Vanilla"
                }
                OptionBtn {
                    label: "Fabric"
                    activeOpt: modal.selectedLoaderOpt === "Fabric"
                    onChosen: modal.selectedLoaderOpt = "Fabric"
                }
                OptionBtn {
                    label: "Quilt"
                    activeOpt: modal.selectedLoaderOpt === "Quilt"
                    onChosen: modal.selectedLoaderOpt = "Quilt"
                }
            }

            Text {
                text: "MINECRAFT VERSION"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.9
            }

            ComboBox {
                id: versionCombo
                Layout.fillWidth: true
                implicitHeight: 36
                model: blaze.versionOptions

                contentItem: Text {
                    leftPadding: 10
                    text: versionCombo.displayText
                    color: "#F4F4FC"
                    font.family: "Consolas"
                    font.pixelSize: 13
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    radius: 2
                    color: "#090910"
                    border.color: versionCombo.activeFocus ? "#7857FF" : "#27273C"
                    border.width: 1
                }

                delegate: ItemDelegate {
                    width: versionCombo.width
                    height: 30
                    contentItem: Text {
                        text: modelData
                        color: "#F4F4FC"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: highlighted ? "#28224A" : "#12121C"
                    }
                }

                popup: Popup {
                    y: versionCombo.height + 2
                    width: versionCombo.width
                    implicitHeight: Math.min(240, contentItem.implicitHeight + 4)
                    padding: 2
                    contentItem: ListView {
                        clip: true
                        implicitHeight: contentHeight
                        model: versionCombo.popup.visible ? versionCombo.delegateModel : null
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    }
                    background: Rectangle {
                        color: "#12121C"
                        border.color: "#3C356E"
                        border.width: 1
                        radius: 2
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "ALLOCATED MEMORY"
                    color: "#9A9AB8"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.9
                    Layout.fillWidth: true
                }
                Text {
                    text: Math.round(ramSlider.value) + " MB"
                    color: "#B4A3FF"
                    font.family: "Consolas"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                }
            }

            Slider {
                id: ramSlider
                Layout.fillWidth: true
                from: 1024
                to: 16384
                stepSize: 512
                value: 4096

                background: Rectangle {
                    x: ramSlider.leftPadding
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - 3
                    width: ramSlider.availableWidth
                    height: 6
                    radius: 0
                    color: "#090910"
                    border.color: "#27273C"
                    border.width: 1
                    Rectangle {
                        width: ramSlider.visualPosition * parent.width
                        height: parent.height
                        color: "#6945FF"
                    }
                }

                handle: Rectangle {
                    x: ramSlider.leftPadding + ramSlider.visualPosition * (ramSlider.availableWidth - width)
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                    implicitWidth: 14
                    implicitHeight: 18
                    radius: 1
                    color: "#F4F4FC"
                    border.color: "#6945FF"
                    border.width: 2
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
                    onClicked: modal.close()
                }

                TactileButton {
                    text: "Create Instance"
                    variant: "primary"
                    pixelFont: true
                    implicitWidth: 168
                    implicitHeight: 36
                    onClicked: {
                        blaze.createCustomInstance(
                            nameField.text,
                            versionCombo.currentText,
                            modal.selectedLoaderOpt,
                            Math.round(ramSlider.value)
                        )
                        modal.close()
                    }
                }
            }
        }

        // =====================================================================
        // MODE 2: INSTALL MODPACK FROM MODRINTH / CURSEFORGE OR LOCAL FILE
        // =====================================================================
        ColumnLayout {
            visible: modal.createMode === "modpack"
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                OptionBtn {
                    label: "Modrinth"
                    activeOpt: modal.packPlatform === "modrinth"
                    onChosen: {
                        modal.packPlatform = "modrinth"
                        blaze.searchMods("modrinth", packQueryField.text, "modpack", "", "")
                    }
                }
                OptionBtn {
                    label: "CurseForge"
                    activeOpt: modal.packPlatform === "curseforge"
                    onChosen: {
                        modal.packPlatform = "curseforge"
                        blaze.searchMods("curseforge", packQueryField.text, "modpack", "", "")
                    }
                }
                TactileButton {
                    text: "Import .mrpack / .zip..."
                    variant: "ghost"
                    implicitHeight: 34
                    onClicked: importPackFileDlg.open()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                TextField {
                    id: packQueryField
                    Layout.fillWidth: true
                    implicitHeight: 34
                    placeholderText: "Search modpacks (e.g. Fabulously Optimized, Cobblemon)..."
                    placeholderTextColor: "#62627E"
                    color: "#F4F4FC"
                    font.pixelSize: 12
                    leftPadding: 10
                    onAccepted: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                    background: Rectangle {
                        radius: 2
                        color: "#090910"
                        border.color: packQueryField.activeFocus ? "#7857FF" : "#27273C"
                        border.width: 1
                    }
                }

                TactileButton {
                    text: "Search"
                    variant: "primary"
                    implicitHeight: 34
                    onClicked: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 240
                radius: 2
                color: "#090910"
                border.color: "#232336"
                border.width: 1

                ListView {
                    id: packList
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 5
                    clip: true
                    model: blaze.modSearchResults

                    delegate: Rectangle {
                        width: packList.width
                        height: 56
                        radius: 2
                        color: "#12121D"
                        border.color: "#242438"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: modelData.title
                                    color: "#F4F4FC"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: modelData.summary
                                    color: "#8E8EAA"
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            TactileButton {
                                text: "Install"
                                variant: "emerald"
                                pixelFont: true
                                fontSize: 10
                                enabledButton: !blaze.modsBusy
                                implicitHeight: 28
                                onClicked: {
                                    blaze.installModpackFromHub(modelData.platform, modelData.projectId, "")
                                    modal.close()
                                }
                            }
                        }
                    }

                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                Text {
                    visible: blaze.modSearchResults.length === 0
                    anchors.centerIn: parent
                    width: parent.width - 32
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsBusy
                          ? "Searching modpacks..."
                          : (blaze.modsError.length > 0 ? blaze.modsError : "No modpacks found.")
                    color: "#9494B2"
                    font.pixelSize: 12
                }
            }
        }
    }
}
