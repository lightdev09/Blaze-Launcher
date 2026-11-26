import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: Math.min(860, Overlay.overlay ? Overlay.overlay.width - 60 : 860)
    height: Math.min(610, Overlay.overlay ? Overlay.overlay.height - 60 : 610)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal browseHubRequested(string projectType)

    property string currentSection: "mods" // "mods", "resourcepacks", "shaderpacks", "settings", "commands", "console", "export"

    function openSection(sec) {
        currentSection = sec
        blaze.refreshInstanceContent()
        loadFieldsFromBackend()
        modal.open()
    }

    function loadFieldsFromBackend() {
        var c = blaze.selectedInstanceConfig
        instNameField.text = c.name || ""
        loaderChoice = c.loader || "Vanilla"
        loaderVerField.text = c.loaderVersion || ""
        minRamSlider.value = c.minRamMb || 512
        maxRamSlider.value = c.ramMb || 4096
        javaOverrideField.text = c.javaPathOverride || ""
        jvmArgsField.text = c.extraJvmArgs || ""
        preCmdField.text = c.preLaunchCmd || ""
        wrapCmdField.text = c.wrapperCmd || ""
        postCmdField.text = c.postExitCmd || ""
        jdwpCheck.checked = Boolean(c.enableJdwpDebug)
        jdwpPortField.text = String(c.jdwpPort || 5005)
        verboseCheck.checked = Boolean(c.verboseLogging)

        var vIdx = blaze.versionOptions.indexOf(c.mcVersion || "")
        if (vIdx >= 0) mcVerCombo.currentIndex = vIdx
    }

    property string loaderChoice: "Vanilla"
    property bool includeSavesInExport: false

    onOpened: {
        blaze.refreshInstanceContent()
        loadFieldsFromBackend()
    }

    FileDialog {
        id: addLocalContentDlg
        property string targetCat: "mods"
        title: "Add Local File to Instance"
        nameFilters: targetCat === "mods" ? ["Minecraft Mods (*.jar)", "All files (*)"] : ["Packs (*.zip)", "All files (*)"]
        onAccepted: blaze.importLocalContentFile(targetCat, selectedFile.toString())
    }

    FileDialog {
        id: pickJavaDlg
        title: "Select Custom Java Executable (java.exe)"
        nameFilters: ["Java Executable (java.exe javaw.exe)", "All files (*)"]
        onAccepted: {
            var u = selectedFile.toString()
            if (u.indexOf("file:///") === 0) u = u.substring(8).replace(/\//g, "\\")
            javaOverrideField.text = u
        }
    }

    FileDialog {
        id: exportSaveDlg
        fileMode: FileDialog.SaveFile
        title: "Export Instance Archive (.zip)"
        nameFilters: ["Blaze Portable Instance (*.zip)"]
        onAccepted: {
            blaze.exportInstanceToFile(selectedFile.toString(), modal.includeSavesInExport)
            modal.close()
        }
    }

    Overlay.modal: Rectangle {
        color: "#C4050509"
    }

    background: Rectangle {
        color: "#10101A"
        radius: 2
        border.color: "#32324E"
        border.width: 1
    }

    component SideTabBtn: Rectangle {
        id: st
        property string secId: ""
        property string label: ""
        readonly property bool activeSec: modal.currentSection === secId

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        radius: 2
        color: activeSec ? "#201B3F" : (stMouse.containsMouse ? "#171726" : "transparent")
        border.width: activeSec ? 1 : 0
        border.color: "#7C5CFF"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            text: st.label
            color: st.activeSec ? "#FFFFFF" : "#A6A6C4"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
        }

        MouseArea {
            id: stMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: modal.currentSection = st.secId
        }
    }

    // Reusable Content List Panel (Mods / Resource Packs / Shader Packs)
    component ContentListPanel: ColumnLayout {
        id: cp
        property string category: "mods" // "mods", "resourcepacks", "shaderpacks"
        property string hubType: "mod"
        property string titleLabel: "Installed Mods"
        property var itemsModel: []
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: cp.titleLabel + " (" + cp.itemsModel.length + ")"
                color: "#F4F4FC"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 14
                Layout.fillWidth: true
            }

            TactileButton {
                text: "+ Browse Modrinth / CF"
                variant: "primary"
                pixelFont: true
                fontSize: 10
                implicitHeight: 30
                onClicked: {
                    modal.close()
                    modal.browseHubRequested(cp.hubType)
                }
            }

            TactileButton {
                text: cp.category === "mods" ? "+ Add .jar" : "+ Add .zip"
                variant: "ghost"
                implicitHeight: 30
                onClicked: {
                    addLocalContentDlg.targetCat = cp.category
                    addLocalContentDlg.open()
                }
            }

            TactileButton {
                text: "Open Folder"
                variant: "ghost"
                implicitHeight: 30
                onClicked: blaze.openInstanceSubfolder(cp.category)
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 2
            color: "#0A0A11"
            border.color: "#222234"
            border.width: 1

            ListView {
                id: clist
                anchors.fill: parent
                anchors.margins: 8
                spacing: 5
                clip: true
                model: cp.itemsModel

                delegate: Rectangle {
                    width: clist.width
                    height: 46
                    radius: 2
                    color: "#12121D"
                    border.color: modelData.enabled ? "#26263C" : "#1C1C2A"
                    border.width: 1
                    opacity: modelData.enabled ? 1.0 : 0.65

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10

                        // Crisp blocky Enable/Disable toggle switch
                        Rectangle {
                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 20
                            radius: 2
                            color: modelData.enabled ? "#22B85B" : "#252538"
                            border.color: modelData.enabled ? "#5CE892" : "#383852"
                            border.width: 1

                            Rectangle {
                                x: modelData.enabled ? parent.width - width - 2 : 2
                                y: 2
                                width: 14
                                height: 14
                                radius: 1
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 80 } }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: blaze.toggleContentItem(cp.category, modelData.fileName)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.displayName
                                color: "#F4F4FC"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: (modelData.enabled ? "Enabled" : "Disabled") + "  ·  " + modelData.sizeLabel
                                color: modelData.enabled ? "#68E096" : "#8888A4"
                                font.pixelSize: 10
                            }
                        }

                        TactileButton {
                            text: "Delete"
                            variant: "danger"
                            fontSize: 11
                            implicitHeight: 28
                            onClicked: blaze.deleteContentItem(cp.category, modelData.fileName)
                        }
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }

            Text {
                visible: cp.itemsModel.length === 0
                anchors.centerIn: parent
                text: "No files in " + cp.category + " yet. Click '+ Browse Modrinth / CF' or '+ Add' above."
                color: "#7E7E9A"
                font.pixelSize: 12
            }
        }
    }

    contentItem: ColumnLayout {
        anchors.margins: 16
        spacing: 12

        // Top Modal Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: blaze.selectedName + " — Instance Configuration"
                    color: "#F4F4FC"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    elide: Text.ElideRight
                }
                Text {
                    text: blaze.selectedLoader + " " + blaze.selectedVersion + "  ·  " + blaze.selectedGameDir
                    color: "#8888A4"
                    font.family: "Consolas"
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                text: "Save Changes"
                variant: "primary"
                pixelFont: true
                fontSize: 11
                implicitHeight: 32
                onClicked: {
                    blaze.saveInstanceSettings({
                        name: instNameField.text,
                        mcVersion: mcVerCombo.currentText,
                        loader: modal.loaderChoice,
                        loaderVersion: loaderVerField.text,
                        minRamMb: Math.round(minRamSlider.value),
                        ramMb: Math.round(maxRamSlider.value),
                        javaPathOverride: javaOverrideField.text,
                        extraJvmArgs: jvmArgsField.text,
                        preLaunchCmd: preCmdField.text,
                        wrapperCmd: wrapCmdField.text,
                        postExitCmd: postCmdField.text,
                        enableJdwpDebug: jdwpCheck.checked,
                        jdwpPort: parseInt(jdwpPortField.text) || 5005,
                        verboseLogging: verboseCheck.checked
                    })
                }
            }

            TactileButton {
                text: "Close"
                variant: "ghost"
                implicitHeight: 32
                onClicked: modal.close()
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: "#222236" }

        // Body: Left Section Nav + Right Panel
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 14

            // Left sidebar inside modal
            Rectangle {
                Layout.preferredWidth: 186
                Layout.fillHeight: true
                radius: 2
                color: "#0B0B12"
                border.color: "#202032"
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    SideTabBtn { secId: "mods";          label: "Mods" }
                    SideTabBtn { secId: "resourcepacks"; label: "Resource Packs" }
                    SideTabBtn { secId: "shaderpacks";   label: "Shader Packs" }
                    Rectangle { Layout.fillWidth: true; height: 1; color: "#1E1E30"; Layout.topMargin: 4; Layout.bottomMargin: 4 }
                    SideTabBtn { secId: "settings";      label: "Java & Memory" }
                    SideTabBtn { secId: "commands";      label: "Commands & Debug" }
                    SideTabBtn { secId: "console";       label: "Game Console" }
                    SideTabBtn { secId: "export";        label: "Export Instance" }

                    Item { Layout.fillHeight: true }
                }
            }

            // Right section content
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ContentListPanel {
                    anchors.fill: parent
                    visible: modal.currentSection === "mods"
                    category: "mods"
                    hubType: "mod"
                    titleLabel: "Installed Mods"
                    itemsModel: blaze.instanceMods
                }

                ContentListPanel {
                    anchors.fill: parent
                    visible: modal.currentSection === "resourcepacks"
                    category: "resourcepacks"
                    hubType: "resourcepack"
                    titleLabel: "Resource Packs"
                    itemsModel: blaze.instanceResourcePacks
                }

                ContentListPanel {
                    anchors.fill: parent
                    visible: modal.currentSection === "shaderpacks"
                    category: "shaderpacks"
                    hubType: "shader"
                    titleLabel: "Shader Packs"
                    itemsModel: blaze.instanceShaderPacks
                }

                // SECTION: JAVA, LOADER & MEMORY
                ScrollView {
                    anchors.fill: parent
                    visible: modal.currentSection === "settings"
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width - 12
                        spacing: 10

                        Text {
                            text: "Instance Name, Loader & Java Runtime"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: "INSTANCE NAME"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                TextField {
                                    id: instNameField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    color: "#F4F4FC"
                                    font.pixelSize: 12
                                    leftPadding: 10
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 180
                                spacing: 4
                                Text { text: "MINECRAFT VERSION"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                ComboBox {
                                    id: mcVerCombo
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    model: blaze.versionOptions
                                    contentItem: Text {
                                        leftPadding: 10
                                        text: mcVerCombo.displayText
                                        color: "#F4F4FC"
                                        font.family: "Consolas"
                                        font.pixelSize: 12
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: "MOD LOADER"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["Vanilla", "Fabric", "Quilt"]
                                        delegate: TactileButton {
                                            text: modelData
                                            variant: modal.loaderChoice === modelData ? "primary" : "ghost"
                                            implicitHeight: 30
                                            onClicked: modal.loaderChoice = modelData
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                visible: modal.loaderChoice !== "Vanilla"
                                Layout.preferredWidth: 200
                                spacing: 4
                                Text { text: "LOADER VERSION (BLANK = LATEST)"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                                TextField {
                                    id: loaderVerField
                                    Layout.fillWidth: true
                                    implicitHeight: 30
                                    placeholderText: "Latest stable"
                                    placeholderTextColor: "#5E5E78"
                                    color: "#F4F4FC"
                                    font.family: "Consolas"
                                    font.pixelSize: 12
                                    leftPadding: 8
                                    background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Minimum Memory (-Xms)"; color: "#C2C2DA"; font.pixelSize: 12; Layout.fillWidth: true }
                            Text { text: Math.round(minRamSlider.value) + " MB"; color: "#B4A3FF"; font.family: "Consolas"; font.pixelSize: 12; font.weight: Font.Bold }
                        }
                        Slider {
                            id: minRamSlider
                            Layout.fillWidth: true
                            from: 256; to: 8192; stepSize: 256
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Maximum Allocated Memory (-Xmx)"; color: "#C2C2DA"; font.pixelSize: 12; Layout.fillWidth: true }
                            Text { text: Math.round(maxRamSlider.value) + " MB"; color: "#B4A3FF"; font.family: "Consolas"; font.pixelSize: 12; font.weight: Font.Bold }
                        }
                        Slider {
                            id: maxRamSlider
                            Layout.fillWidth: true
                            from: 1024; to: 16384; stepSize: 512
                        }

                        Text { text: "PER-INSTANCE JAVA RUNTIME OVERRIDE"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            TextField {
                                id: javaOverrideField
                                Layout.fillWidth: true
                                implicitHeight: 34
                                placeholderText: "Auto-select compatible Java runtime (or pick below)"
                                placeholderTextColor: "#5E5E78"
                                color: "#F4F4FC"
                                font.family: "Consolas"
                                font.pixelSize: 11
                                leftPadding: 10
                                background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                            }
                            TactileButton {
                                text: "Browse..."
                                variant: "ghost"
                                implicitHeight: 34
                                onClicked: pickJavaDlg.open()
                            }
                            TactileButton {
                                text: "Auto"
                                variant: "ghost"
                                implicitHeight: 34
                                onClicked: javaOverrideField.text = ""
                            }
                        }

                        // Quick click to pick any detected local JDK/JRE
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: blaze.javaRuntimes
                                delegate: TactileButton {
                                    text: modelData.label
                                    variant: javaOverrideField.text === modelData.path ? "primary" : "ghost"
                                    fontSize: 10
                                    implicitHeight: 26
                                    onClicked: javaOverrideField.text = modelData.path
                                }
                            }
                        }

                        Text { text: "CUSTOM JVM ARGUMENTS"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                        TextField {
                            id: jvmArgsField
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: "-XX:+UnlockExperimentalVMOptions -Dfml.ignoreInvalidMinecraftCertificates=true"
                            placeholderTextColor: "#5E5E78"
                            color: "#F4F4FC"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            leftPadding: 10
                            background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                        }
                    }
                }

                // SECTION: CUSTOM CONSOLE COMMANDS & DEBUGGING
                ScrollView {
                    anchors.fill: parent
                    visible: modal.currentSection === "commands"
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width - 12
                        spacing: 10

                        Text {
                            text: "Custom Console Commands & Debugging"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                        }

                        Text { text: "PRE-LAUNCH COMMAND (RUNS IN .MINECRAFT BEFORE JVM STARTS)"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                        TextField {
                            id: preCmdField
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: "e.g. echo Preparing custom configs..."
                            placeholderTextColor: "#5E5E78"
                            color: "#F4F4FC"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            leftPadding: 10
                            background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                        }

                        Text { text: "WRAPPER COMMAND (WRAPS JAVA EXECUTABLE)"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                        TextField {
                            id: wrapCmdField
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: "Optional wrapper executable & flags prepended before java.exe"
                            placeholderTextColor: "#5E5E78"
                            color: "#F4F4FC"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            leftPadding: 10
                            background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                        }

                        Text { text: "POST-EXIT COMMAND (RUNS AFTER MINECRAFT CLOSES)"; color: "#9A9AB8"; font.pixelSize: 10; font.weight: Font.Bold }
                        TextField {
                            id: postCmdField
                            Layout.fillWidth: true
                            implicitHeight: 34
                            placeholderText: "e.g. backup_script.bat"
                            placeholderTextColor: "#5E5E78"
                            color: "#F4F4FC"
                            font.family: "Consolas"
                            font.pixelSize: 11
                            leftPadding: 10
                            background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: "#222236"; Layout.topMargin: 4; Layout.bottomMargin: 4 }

                        Text {
                            text: "JVM & Mod Debugging Support"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            CheckBox {
                                id: jdwpCheck
                                text: "Enable JDWP Remote Java Debugger"
                                contentItem: Text {
                                    text: jdwpCheck.text
                                    color: "#D8D8EC"
                                    font.pixelSize: 12
                                    leftPadding: jdwpCheck.indicator.width + 8
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            Text { text: "Port:"; color: "#9A9AB8"; font.pixelSize: 12 }
                            TextField {
                                id: jdwpPortField
                                Layout.preferredWidth: 78
                                implicitHeight: 30
                                text: "5005"
                                color: "#F4F4FC"
                                font.family: "Consolas"
                                font.pixelSize: 12
                                leftPadding: 8
                                background: Rectangle { radius: 2; color: "#090910"; border.color: "#28283E"; border.width: 1 }
                            }
                        }

                        CheckBox {
                            id: verboseCheck
                            text: "Enable verbose Fabric/Mod debug logging (-Dfabric.log.level=debug)"
                            contentItem: Text {
                                text: verboseCheck.text
                                color: "#D8D8EC"
                                font.pixelSize: 12
                                leftPadding: verboseCheck.indicator.width + 8
                                verticalAlignment: Text.AlignVCenter
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            TactileButton {
                                text: "Open crash-reports"
                                variant: "ghost"
                                implicitHeight: 32
                                onClicked: blaze.openInstanceSubfolder("crash-reports")
                            }
                            TactileButton {
                                text: "Open logs Folder"
                                variant: "ghost"
                                implicitHeight: 32
                                onClicked: blaze.openInstanceSubfolder("logs")
                            }
                            TactileButton {
                                text: "Open config Folder"
                                variant: "ghost"
                                implicitHeight: 32
                                onClicked: blaze.openInstanceSubfolder("config")
                            }
                        }
                    }
                }

                // SECTION: EMBEDDED INSTANCE GAME CONSOLE
                ColumnLayout {
                    anchors.fill: parent
                    visible: modal.currentSection === "console"
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "In-Built Instance Game Console"
                            color: "#F4F4FC"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                            Layout.fillWidth: true
                        }
                        TactileButton {
                            text: "Copy Logs"
                            variant: "ghost"
                            implicitHeight: 28
                            onClicked: blaze.copyToClipboard(blaze.logs.join("\n"))
                        }
                        TactileButton {
                            visible: blaze.isRunning
                            text: "Terminate Game"
                            variant: "danger"
                            implicitHeight: 28
                            onClicked: blaze.stopOrCancel()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 2
                        color: "#07070C"
                        border.color: "#222234"
                        border.width: 1

                        ListView {
                            id: modalLogList
                            anchors.fill: parent
                            anchors.margins: 8
                            clip: true
                            spacing: 2
                            model: blaze.logs
                            onCountChanged: if (count > 0) positionViewAtEnd()
                            delegate: Text {
                                width: modalLogList.width
                                text: modelData
                                font.family: "Consolas"
                                font.pixelSize: 11
                                wrapMode: Text.WrapAnywhere
                                color: modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0 ? "#FF707C" : "#C4C4DC"
                            }
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        }
                    }
                }

                // SECTION: EXPORT INSTANCE
                ColumnLayout {
                    anchors.fill: parent
                    visible: modal.currentSection === "export"
                    spacing: 12

                    Text {
                        text: "Export Portable Instance (.zip)"
                        color: "#F4F4FC"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                    }

                    Text {
                        text: "Packages blaze-instance.json metadata along with mods/, config/, resourcepacks/, shaderpacks/, and options.txt into a portable archive that can be re-imported into Blaze Launcher in one click."
                        color: "#9898B4"
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    CheckBox {
                        id: incSavesChk
                        checked: modal.includeSavesInExport
                        text: "Include singleplayer worlds (saves/ folder) in exported archive"
                        onCheckedChanged: modal.includeSavesInExport = checked
                        contentItem: Text {
                            text: incSavesChk.text
                            color: "#DCDCF0"
                            font.pixelSize: 12
                            leftPadding: incSavesChk.indicator.width + 8
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    RowLayout {
                        spacing: 10
                        TactileButton {
                            text: "Export Instance (.zip)..."
                            variant: "emerald"
                            pixelFont: true
                            implicitWidth: 210
                            implicitHeight: 38
                            onClicked: exportSaveDlg.open()
                        }
                        TactileButton {
                            text: "Create Desktop Shortcut"
                            variant: "ghost"
                            implicitHeight: 38
                            onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
