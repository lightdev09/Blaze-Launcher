import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 700
    height: 500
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

    component OreCheck: CheckBox {
        id: chk
        indicator: Rectangle {
            implicitWidth: 20; implicitHeight: 20
            y: parent.height / 2 - height / 2
            color: "#050608"
            Rectangle {
                anchors.fill: parent; anchors.margins: 2
                color: chk.checked ? "#DF6214" : "#141720"
                border.color: chk.checked ? "#FFA45C" : "#343B4E"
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
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                text: blaze.selectedName + " - Advanced"
                color: "#F4F5F8"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 15
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            TactileButton {
                text: "Hooks & Debug"
                variant: modal.currentSection === "commands" ? "primary" : "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: modal.currentSection = "commands"
            }
            TactileButton {
                text: "Export .zip"
                variant: modal.currentSection === "export" ? "primary" : "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: modal.currentSection = "export"
            }
            TactileButton { text: "Close"; variant: "ghost"; fontSize: 10; implicitHeight: 34; onClicked: modal.close() }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: "#272C3D" }

        // SECTION 1: COMMAND HOOKS & JDWP DEBUG
        ColumnLayout {
            visible: modal.currentSection === "commands"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Text { text: "PRE-LAUNCH COMMAND (RUNS IN .MINECRAFT BEFORE JVM)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: preCmdField; Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional shell command before game launch..."; placeholderTextColor: "#656C7E"
                background: OreFieldBg { focused: preCmdField.activeFocus }
            }

            Text { text: "WRAPPER COMMAND (PREPENDED BEFORE JAVA.EXE)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: wrapCmdField; Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional wrapper binary..."; placeholderTextColor: "#656C7E"
                background: OreFieldBg { focused: wrapCmdField.activeFocus }
            }

            Text { text: "POST-EXIT COMMAND (RUNS AFTER MINECRAFT CLOSES)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: postCmdField; Layout.fillWidth: true; implicitHeight: 38; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                placeholderText: "Optional post-exit backup or cleanup script..."; placeholderTextColor: "#656C7E"
                background: OreFieldBg { focused: postCmdField.activeFocus }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 12
                OreCheck { id: jdwpCheck; text: "Enable JDWP Remote Java Debugger" }
                Text { text: "PORT:"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                TextField {
                    id: jdwpPortField; Layout.preferredWidth: 86; implicitHeight: 34; text: "5005"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                    background: OreFieldBg { focused: jdwpPortField.activeFocus }
                }
            }

            OreCheck { id: verboseCheck; text: "Enable verbose mod/Fabric debug logging (-Dfabric.log.level=debug)" }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TactileButton { text: "crash-reports"; variant: "ghost"; fontSize: 10; implicitHeight: 36; onClicked: blaze.openInstanceSubfolder("crash-reports") }
                TactileButton { text: "logs Folder"; variant: "ghost"; fontSize: 10; implicitHeight: 36; onClicked: blaze.openInstanceSubfolder("logs") }
                TactileButton { text: "config Folder"; variant: "ghost"; fontSize: 10; implicitHeight: 36; onClicked: blaze.openInstanceSubfolder("config") }
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Save Advanced"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 172
                    implicitHeight: 40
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
                text: "Export Portable Instance (.zip)"
                color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 14
            }
            Text {
                text: "Packages blaze-instance.json metadata along with mods/, config/, resourcepacks/, shaderpacks/, and options.txt into a portable .zip archive that can be re-imported into Blaze Launcher in one click."
                color: "#9AA1B4"; font.family: "Segoe UI"; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true
            }

            OreCheck {
                id: incSavesChk
                checked: modal.includeSavesInExport
                text: "Include singleplayer worlds (saves/ folder) in export"
                onCheckedChanged: modal.includeSavesInExport = checked
            }

            RowLayout {
                spacing: 10
                TactileButton {
                    text: "Export (.zip)..."
                    variant: "emerald"
                    fontSize: 11
                    implicitWidth: 210
                    implicitHeight: 42
                    onClicked: exportSaveDlg.open()
                }
                TactileButton {
                    text: "Desktop Shortcut"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 42
                    onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
