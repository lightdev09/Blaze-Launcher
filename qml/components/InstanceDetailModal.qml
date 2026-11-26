import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 680
    height: 490
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal browseHubRequested(string projectType)

    property string currentSection: "commands"
    property bool includeSavesInExport: false

    function openSection(sec) {
        currentSection = sec
        loadFieldsFromBackend()
        modal.open()
    }

    function loadFieldsFromBackend() {
        var c = blaze.selectedInstanceConfig
        preCmdField.text = c.preLaunchCmd || ""
        wrapCmdField.text = c.wrapperCmd || ""
        postCmdField.text = c.postExitCmd || ""
        jdwpCheck.checked = Boolean(c.enableJdwpDebug)
        jdwpPortField.text = String(c.jdwpPort || 5005)
        verboseCheck.checked = Boolean(c.verboseLogging)
    }

    onOpened: loadFieldsFromBackend()

    FileDialog {
        id: exportSaveDlg
        fileMode: FileDialog.SaveFile
        title: "Export Portable Instance (.zip)"
        nameFilters: ["Blaze Portable Instance (*.zip)"]
        onAccepted: {
            blaze.exportInstanceToFile(selectedFile.toString(), modal.includeSavesInExport)
            modal.close()
        }
    }

    Overlay.modal: Rectangle { color: "#C007080B" }
    background: Rectangle { color: "#181A22"; radius: 14; border.color: "#2E3344"; border.width: 1 }

    contentItem: ColumnLayout {
        anchors.margins: 22
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Text {
                text: blaze.selectedName + " — Advanced Tools & Export"
                color: "#F4F5F8"
                font.pixelSize: 18
                font.weight: Font.Bold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            TactileButton {
                text: "Commands & Debug"
                variant: modal.currentSection === "commands" ? "primary" : "ghost"
                implicitHeight: 32
                onClicked: modal.currentSection = "commands"
            }
            TactileButton {
                text: "Export .zip"
                variant: modal.currentSection === "export" ? "primary" : "ghost"
                implicitHeight: 32
                onClicked: modal.currentSection = "export"
            }
            TactileButton { text: "Close"; variant: "ghost"; implicitHeight: 32; onClicked: modal.close() }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: "#262A38" }

        // SECTION 1: COMMAND HOOKS & JDWP DEBUG
        ColumnLayout {
            visible: modal.currentSection === "commands"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Text { text: "Pre-Launch Command (runs in .minecraft before JVM starts)"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            TextField {
                id: preCmdField; Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional shell command before game launch..."; placeholderTextColor: "#656C7E"
                background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
            }

            Text { text: "Wrapper Command (prepended before java.exe)"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            TextField {
                id: wrapCmdField; Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional wrapper binary..."; placeholderTextColor: "#656C7E"
                background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
            }

            Text { text: "Post-Exit Command (runs after Minecraft closes)"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
            TextField {
                id: postCmdField; Layout.fillWidth: true; implicitHeight: 36; color: "#F4F5F8"; font.family: "Consolas"; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional post-exit backup or cleanup script..."; placeholderTextColor: "#656C7E"
                background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 12
                CheckBox {
                    id: jdwpCheck; text: "Enable JDWP Remote Java Debugger"
                    contentItem: Text { text: jdwpCheck.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: jdwpCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
                }
                Text { text: "Port:"; color: "#AEB5C6"; font.pixelSize: 12 }
                TextField {
                    id: jdwpPortField; Layout.preferredWidth: 80; implicitHeight: 32; text: "5005"; color: "#F4F5F8"; font.family: "Consolas"; leftPadding: 10
                    background: Rectangle { radius: 8; color: "#101217"; border.color: "#2A2E3D"; border.width: 1 }
                }
            }

            CheckBox {
                id: verboseCheck; text: "Enable verbose mod/Fabric debug logging (-Dfabric.log.level=debug)"
                contentItem: Text { text: verboseCheck.text; color: "#D6DCE8"; font.pixelSize: 12; leftPadding: verboseCheck.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TactileButton { text: "crash-reports"; variant: "ghost"; implicitHeight: 34; onClicked: blaze.openInstanceSubfolder("crash-reports") }
                TactileButton { text: "logs Folder"; variant: "ghost"; implicitHeight: 34; onClicked: blaze.openInstanceSubfolder("logs") }
                TactileButton { text: "config Folder"; variant: "ghost"; implicitHeight: 34; onClicked: blaze.openInstanceSubfolder("config") }
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Save Advanced Settings"
                    variant: "primary"
                    implicitWidth: 184
                    implicitHeight: 38
                    onClicked: {
                        var cur = blaze.selectedInstanceConfig
                        cur.preLaunchCmd = preCmdField.text
                        cur.wrapperCmd = wrapCmdField.text
                        cur.postExitCmd = postCmdField.text
                        cur.enableJdwpDebug = jdwpCheck.checked
                        cur.jdwpPort = parseInt(jdwpPortField.text) || 5005
                        cur.verboseLogging = verboseCheck.checked
                        blaze.saveInstanceSettings(cur)
                        modal.close()
                    }
                }
            }
        }

        // SECTION 2: EXPORT INSTANCE
        ColumnLayout {
            visible: modal.currentSection === "export"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 14

            Text {
                text: "Export Portable Instance Archive (.zip)"
                color: "#F4F5F8"; font.pixelSize: 16; font.weight: Font.Bold
            }
            Text {
                text: "Packages blaze-instance.json metadata along with mods/, config/, resourcepacks/, shaderpacks/, and options.txt into a portable .zip archive that can be re-imported into Blaze Launcher in one click."
                color: "#9AA1B4"; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true
            }

            CheckBox {
                id: incSavesChk
                checked: modal.includeSavesInExport
                text: "Include singleplayer worlds (saves/ folder) in export"
                onCheckedChanged: modal.includeSavesInExport = checked
                contentItem: Text { text: incSavesChk.text; color: "#D6DCE8"; font.pixelSize: 13; leftPadding: incSavesChk.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
            }

            RowLayout {
                spacing: 10
                TactileButton {
                    text: "Choose Export Location (.zip)..."
                    variant: "emerald"
                    implicitWidth: 230
                    implicitHeight: 42
                    onClicked: exportSaveDlg.open()
                }
                TactileButton {
                    text: "Create Desktop Shortcut"
                    variant: "ghost"
                    implicitHeight: 42
                    onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
