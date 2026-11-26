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

    property string selectedLoaderOpt: "Vanilla"
    property string createMode: "custom"
    property string packPlatform: "modrinth"

    onOpened: {
        nameField.text = "New Adventure"
        selectedLoaderOpt = "Vanilla"
        createMode = "custom"
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
    }

    FileDialog {
        id: importPackFileDlg
        title: "Select Modpack or Export (.mrpack / .zip)"
        nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
        onAccepted: {
            blaze.importModpackFile(selectedFile.toString())
            modal.close()
        }
    }

    Overlay.modal: Rectangle { color: "#B807080B" }
    background: Rectangle { color: "#181A22"; radius: 14; border.color: "#2E3344"; border.width: 1 }

    component OptionBtn: Rectangle {
        id: opt
        property string label: ""
        property bool activeOpt: false
        signal chosen()
        Layout.fillWidth: true; implicitHeight: 36; radius: 8
        color: activeOpt ? "#281B12" : (optMouse.containsMouse ? "#1E222D" : "#111319")
        border.width: 1; border.color: activeOpt ? "#FF8A24" : "#272B38"
        Text {
            anchors.centerIn: parent; text: opt.label
            color: opt.activeOpt ? "#FFA652" : "#AEB5C6"
            font.pixelSize: 12; font.weight: opt.activeOpt ? Font.Bold : Font.DemiBold
        }
        MouseArea { id: optMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: opt.chosen() }
    }

    contentItem: ColumnLayout {
        spacing: 12; anchors.margins: 22

        RowLayout {
            Layout.fillWidth: true
            Text { text: "Create New Instance"; color: "#F4F5F8"; font.pixelSize: 18; font.weight: Font.Bold; Layout.fillWidth: true }
            TactileButton { text: "Close"; variant: "ghost"; implicitHeight: 30; onClicked: modal.close() }
        }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            OptionBtn { label: "Custom Instance"; activeOpt: modal.createMode === "custom"; onChosen: modal.createMode = "custom" }
            OptionBtn {
                label: "From Modpack (Modrinth / CF)"
                activeOpt: modal.createMode === "modpack"
                onChosen: {
                    modal.createMode = "modpack"
                    blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                }
            }
        }

        ColumnLayout {
            visible: modal.createMode === "custom"
            Layout.fillWidth: true; spacing: 10

            Text { text: "Instance Name"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            TextField {
                id: nameField; Layout.fillWidth: true; implicitHeight: 38; text: "New Adventure"
                color: "#F4F5F8"; font.pixelSize: 13; leftPadding: 12
                background: Rectangle { radius: 8; color: "#101217"; border.color: nameField.activeFocus ? "#FF8A24" : "#2A2E3D"; border.width: 1 }
            }

            Text { text: "Mod Loader"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                OptionBtn { label: "Vanilla"; activeOpt: modal.selectedLoaderOpt === "Vanilla"; onChosen: modal.selectedLoaderOpt = "Vanilla" }
                OptionBtn { label: "Fabric";  activeOpt: modal.selectedLoaderOpt === "Fabric";  onChosen: modal.selectedLoaderOpt = "Fabric" }
                OptionBtn { label: "Quilt";   activeOpt: modal.selectedLoaderOpt === "Quilt";   onChosen: modal.selectedLoaderOpt = "Quilt" }
            }

            Text { text: "Minecraft Version"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            ComboBox {
                id: versionCombo; Layout.fillWidth: true; implicitHeight: 38; model: blaze.versionOptions
                contentItem: Text { leftPadding: 12; text: versionCombo.displayText; color: "#F4F5F8"; font.pixelSize: 13; verticalAlignment: Text.AlignVCenter }
                background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Memory Allocation"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                Text { text: Math.round(ramSlider.value) + " MB"; color: "#FFA652"; font.family: "Consolas"; font.weight: Font.Bold }
            }
            Slider { id: ramSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096 }

            RowLayout {
                Layout.fillWidth: true; Item { Layout.fillWidth: true }
                TactileButton { text: "Cancel"; variant: "ghost"; onClicked: modal.close() }
                TactileButton {
                    text: "Create Instance"; variant: "emerald"; implicitWidth: 156
                    onClicked: {
                        blaze.createCustomInstance(nameField.text, versionCombo.currentText, modal.selectedLoaderOpt, Math.round(ramSlider.value))
                        modal.close()
                    }
                }
            }
        }

        ColumnLayout {
            visible: modal.createMode === "modpack"
            Layout.fillWidth: true; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 6
                OptionBtn {
                    label: "Modrinth"; activeOpt: modal.packPlatform === "modrinth"
                    onChosen: { modal.packPlatform = "modrinth"; blaze.searchMods("modrinth", packQueryField.text, "modpack", "", "") }
                }
                OptionBtn {
                    label: "CurseForge"; activeOpt: modal.packPlatform === "curseforge"
                    onChosen: { modal.packPlatform = "curseforge"; blaze.searchMods("curseforge", packQueryField.text, "modpack", "", "") }
                }
                TactileButton { text: "Import .mrpack / .zip"; variant: "ghost"; implicitHeight: 36; onClicked: importPackFileDlg.open() }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: packQueryField; Layout.fillWidth: true; implicitHeight: 36
                    placeholderText: "Search modpacks (Fabulously Optimized, Cobblemon)..."
                    placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.pixelSize: 12; leftPadding: 12
                    onAccepted: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                    background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
                }
                TactileButton { text: "Search"; variant: "primary"; implicitHeight: 36; onClicked: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "") }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 240; radius: 10
                color: "#101217"; border.color: "#252936"; border.width: 1

                ListView {
                    id: packList; anchors.fill: parent; anchors.margins: 8; spacing: 6; clip: true
                    model: blaze.modSearchResults
                    delegate: Rectangle {
                        width: packList.width; height: 58; radius: 8; color: "#181B24"; border.color: "#272B38"; border.width: 1
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: modelData.title; color: "#F4F5F8"; font.pixelSize: 13; font.weight: Font.Bold; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: modelData.summary; color: "#939AAC"; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            TactileButton {
                                text: "Install"; variant: "emerald"; fontSize: 11; enabledButton: !blaze.modsBusy; implicitHeight: 30
                                onClicked: { blaze.installModpackFromHub(modelData.platform, modelData.projectId, ""); modal.close() }
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }
            }
        }
    }
}
