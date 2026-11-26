import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 820
    height: 616
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal browseHubRequested(string projectType)

    // Sections: "general", "installation", "java", "window", "hooks"
    property string currentSection: "general"
    onCurrentSectionChanged: secScroll.contentY = 0
    onOpened: secScroll.contentY = 0
    property string editLoader: "Vanilla"
    property bool includeSavesInExport: false
    property bool confirmingDelete: false

    function openSection(sec) {
        if (sec === "commands") currentSection = "hooks"
        else if (sec === "export") currentSection = "general"
        else currentSection = sec || "general"
        loadFieldsFromBackend()
        secScroll.contentY = 0
        modal.open()
        secScroll.contentY = 0
    }

    function loadFieldsFromBackend() {
        confirmingDelete = false
        var c = blaze.selectedInstanceConfig
        instNameEdit.text = c.name || ""
        editLoader = c.loader || "Vanilla"
        var vIdx = blaze.versionOptions.indexOf(c.mcVersion || "")
        if (vIdx >= 0) instVerCombo.currentIndex = vIdx

        minRamSlider.value = c.minRamMb || 512
        maxRamSlider.value = c.ramMb || 4096
        javaPathEdit.text = c.javaPathOverride || ""
        jvmArgsEdit.text = c.extraJvmArgs || ""

        fullscreenCheck.checked = Boolean(c.fullscreen)
        customWinCheck.checked = Boolean(c.customWindowSize)
        winWidthEdit.text = String(c.windowWidth || 854)
        winHeightEdit.text = String(c.windowHeight || 480)

        preCmdField.text = c.preLaunchCmd || ""
        wrapCmdField.text = c.wrapperCmd || ""
        postCmdField.text = c.postExitCmd || ""
        jdwpCheck.checked = Boolean(c.enableJdwpDebug)
        jdwpPortField.text = String(c.jdwpPort || 5005)
        verboseCheck.checked = Boolean(c.verboseLogging)

        if (c.isModpack) {
            blaze.fetchSelectedModpackVersions()
        }
    }

    function saveAllFields() {
        var cur = blaze.selectedInstanceConfig
        cur.name = instNameEdit.text
        cur.loader = modal.editLoader
        if (instVerCombo.currentText.length > 0) cur.mcVersion = instVerCombo.currentText
        cur.minRamMb = Math.round(minRamSlider.value)
        cur.ramMb = Math.round(maxRamSlider.value)
        cur.javaPathOverride = javaPathEdit.text
        cur.extraJvmArgs = jvmArgsEdit.text
        cur.fullscreen = fullscreenCheck.checked
        cur.customWindowSize = customWinCheck.checked
        cur.windowWidth = parseInt(winWidthEdit.text) || 854
        cur.windowHeight = parseInt(winHeightEdit.text) || 480
        cur.preLaunchCmd = preCmdField.text
        cur.wrapperCmd = wrapCmdField.text
        cur.postExitCmd = postCmdField.text
        cur.enableJdwpDebug = jdwpCheck.checked
        cur.jdwpPort = parseInt(jdwpPortField.text) || 5005
        cur.verboseLogging = verboseCheck.checked
        blaze.saveInstanceSettings(cur)
    }

    FileDialog {
        id: pickIconDlg
        title: "Choose Instance Icon (.png, .jpg, .webp)"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.ico)", "All files (*)"]
        onAccepted: blaze.setInstanceIcon(selectedFile.toString())
    }

    FileDialog {
        id: pickBannerDlg
        title: "Choose Custom Hero Banner (.png, .jpg, .webp)"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)", "All files (*)"]
        onAccepted: blaze.setInstanceBanner(selectedFile.toString())
    }

    FileDialog {
        id: pickJavaExeDlg
        title: "Select Java Executable (java.exe / javaw.exe)"
        nameFilters: ["Java Executable (java.exe javaw.exe)", "All files (*)"]
        onAccepted: {
            var u = selectedFile.toString()
            if (u.indexOf("file:///") === 0) u = u.substring(8)
            javaPathEdit.text = decodeURIComponent(u)
        }
    }

    FileDialog {
        id: exportSaveDlg
        fileMode: FileDialog.SaveFile
        title: "Export Portable Instance (.zip)"
        nameFilters: ["Blaze Portable Instance (*.zip)"]
        onAccepted: blaze.exportInstanceToFile(selectedFile.toString(), modal.includeSavesInExport)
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

    component ModalSidebarBtn: Rectangle {
        id: msb
        property string secId: ""
        property string label: ""
        readonly property bool activeSec: modal.currentSection === secId

        Layout.fillWidth: true
        implicitHeight: 38
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: msb.activeSec ? "#261910" : (msbMouse.containsMouse ? "#1B202C" : "#12151E")
            border.width: 1
            border.color: msb.activeSec ? "#FF8A24" : "#252A3A"

            Rectangle {
                visible: msb.activeSec
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                color: "#FF8A24"
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 12
                text: msb.label
                color: msb.activeSec ? "#FFB36B" : (msbMouse.containsMouse ? "#FFFFFF" : "#A6AEBF")
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
                topPadding: 1
            }
        }

        MouseArea {
            id: msbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: modal.currentSection = msb.secId
        }
    }

    Overlay.modal: Rectangle { color: "#C8050608" }
    background: Rectangle {
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: "#161922"; border.color: "#343B50"; border.width: 1
        }
    }

    contentItem: ColumnLayout {
        spacing: 14

        // Modal Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                color: "#050608"
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "#1B1F2B"; border.color: "#343C52"; border.width: 1
                    Image {
                        anchors.centerIn: parent
                        width: 24; height: 24
                        source: blaze.selectedIconUrl
                        fillMode: Image.PreserveAspectFit
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: blaze.selectedName + " - Instance Settings"
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    text: blaze.selectedLoader + " " + blaze.selectedVersion + "  |  " + blaze.selectedPlayTime
                    color: "#8E96AA"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }

            TactileButton {
                text: "Close"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: modal.close()
            }
        }

        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#272C3D" }

        // Body: Left Section Nav | Right Section Content
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 18

            // Left Modrinth-Style Settings Sidebar
            ColumnLayout {
                Layout.preferredWidth: 184
                Layout.minimumWidth: 184
                Layout.maximumWidth: 184
                Layout.fillHeight: true
                spacing: 6

                ModalSidebarBtn { secId: "general";      label: "General" }
                ModalSidebarBtn { secId: "installation"; label: "Installation" }
                ModalSidebarBtn { secId: "java";         label: "Java & Memory" }
                ModalSidebarBtn { secId: "window";       label: "Window" }
                ModalSidebarBtn { secId: "hooks";        label: "Launch Hooks" }

                Item { Layout.fillHeight: true }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.minimumWidth: 1; Layout.maximumWidth: 1; Layout.fillHeight: true; color: "#272C3D" }

            // Right Settings Stage
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Flickable {
                    id: secScroll
                    anchors.fill: parent
                    clip: true
                    contentWidth: Math.max(100, width - 10)
                    contentHeight: secInnerCol.implicitHeight + 16
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: secInnerCol
                        x: 0
                        y: 0
                        width: secScroll.contentWidth
                        height: implicitHeight
                        spacing: 14

                        Item { Layout.fillWidth: true; Layout.preferredHeight: 2 }

                    // =========================================================
                    // TAB 1: GENERAL (Name, Icon, Banner, Duplicate, Shortcut, Export, Delete)
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "general"
                        Layout.fillWidth: true
                        spacing: 14

                        Text { text: "INSTANCE NAME"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: instNameEdit
                            Layout.fillWidth: true
                            implicitHeight: 38
                            color: "#F4F5F8"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 13
                            leftPadding: 12
                            background: OreFieldBg { focused: instNameEdit.activeFocus }
                        }

                        // Icon & Banner Row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14

                            // Instance Icon Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 116
                                color: "#050608"
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: "#12151E"; border.color: "#272C3D"; border.width: 1
                                }
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 14
                                    Rectangle {
                                        Layout.preferredWidth: 64; Layout.preferredHeight: 64
                                        color: "#050608"
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: 2
                                            color: "#1A1E2A"; border.color: "#343C52"; border.width: 1
                                            Image {
                                                anchors.centerIn: parent
                                                width: 48; height: 48
                                                source: blaze.selectedIconUrl
                                                fillMode: Image.PreserveAspectFit
                                            }
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "INSTANCE ICON"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                        RowLayout {
                                            spacing: 6
                                            TactileButton { text: "Choose..."; variant: "primary"; fontSize: 10; implicitHeight: 34; onClicked: pickIconDlg.open() }
                                            TactileButton {
                                                visible: Boolean(blaze.selectedInstanceConfig.hasCustomIcon)
                                                text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 34
                                                onClicked: blaze.setInstanceIcon("")
                                            }
                                        }
                                    }
                                }
                            }

                            // Instance Banner Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 116
                                color: "#050608"
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: "#12151E"; border.color: "#272C3D"; border.width: 1
                                }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    Text { text: "HERO BANNER IMAGE"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                    Text {
                                        text: Boolean(blaze.selectedInstanceConfig.hasCustomBanner) ? "Custom banner active" : "Default volcanic horizon"
                                        color: "#858D9F"; font.family: blaze.monoFontFamily; font.pixelSize: 11
                                        elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    RowLayout {
                                        spacing: 6
                                        TactileButton { text: "Choose Banner..."; variant: "ghost"; fontSize: 10; implicitHeight: 32; onClicked: pickBannerDlg.open() }
                                        TactileButton {
                                            visible: Boolean(blaze.selectedInstanceConfig.hasCustomBanner)
                                            text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                                            onClicked: blaze.setInstanceBanner("")
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#272C3D" }

                        Text { text: "INSTANCE MANAGEMENT & SHORTCUTS"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 8

                            TactileButton {
                                text: "Duplicate Instance"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 36
                                onClicked: {
                                    blaze.duplicateInstance(blaze.selectedId)
                                    modal.close()
                                }
                            }

                            TactileButton {
                                text: "Create Desktop Shortcut"
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 36
                                onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                            }

                            TactileButton {
                                text: "Export Portable .zip..."
                                variant: "ghost"
                                fontSize: 10
                                implicitHeight: 36
                                onClicked: exportSaveDlg.open()
                            }

                            TactileButton {
                                visible: blaze.instances.length > 1 && !modal.confirmingDelete
                                text: "Delete Instance"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 36
                                onClicked: modal.confirmingDelete = true
                            }

                            TactileButton {
                                visible: blaze.instances.length > 1 && modal.confirmingDelete
                                text: "Confirm Delete?"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 36
                                onClicked: {
                                    modal.confirmingDelete = false
                                    blaze.deleteInstance(blaze.selectedId)
                                    modal.close()
                                }
                            }
                        }

                        OreCheck {
                            id: incSavesChk
                            checked: modal.includeSavesInExport
                            text: "Include singleplayer worlds (saves/ folder) when exporting .zip"
                            onCheckedChanged: modal.includeSavesInExport = checked
                        }
                    }

                    // =========================================================
                    // TAB 2: INSTALLATION (Loader, MC Version, Modpack Version & Reinstall)
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "installation"
                        Layout.fillWidth: true
                        spacing: 14

                        Text { text: "MOD LOADER"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        RowLayout {
                            spacing: 8
                            Repeater {
                                model: ["Vanilla", "Fabric", "Quilt"]
                                delegate: TactileButton {
                                    text: modelData
                                    variant: modal.editLoader === modelData ? "primary" : "ghost"
                                    fontSize: 11
                                    implicitHeight: 38
                                    onClicked: modal.editLoader = modelData
                                }
                            }
                        }

                        OreComboBox {
                            id: instVerCombo
                            Layout.fillWidth: true
                            implicitHeight: 48
                            label: "MINECRAFT VERSION"
                            model: blaze.versionOptions
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#272C3D" }

                        Text { text: "MODPACK VERSION & REINSTALL"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

                        // Linked Online Modpack Controls
                        ColumnLayout {
                            visible: Boolean(blaze.selectedInstanceConfig.isModpack)
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: "Installed Modpack: " + (blaze.selectedInstanceConfig.modpackPlatform || "modrinth") +
                                      "  |  Current version: " + (blaze.selectedInstanceConfig.modpackVersionName || "Latest")
                                color: "#D0D6E5"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                            }

                            OreComboBox {
                                id: mpVerCombo
                                visible: blaze.modpackVersions.length > 0
                                Layout.fillWidth: true
                                implicitHeight: 48
                                label: "SELECT MODPACK VERSION"
                                model: blaze.modpackVersions
                                textRole: "label"
                            }

                            RowLayout {
                                spacing: 10
                                TactileButton {
                                    visible: blaze.modpackVersions.length > 0
                                    text: "Switch Modpack Version"
                                    variant: "primary"
                                    fontSize: 11
                                    enabledButton: !blaze.isBusy && !blaze.isRunning
                                    implicitHeight: 38
                                    onClicked: {
                                        var idx = mpVerCombo.currentIndex
                                        if (idx >= 0 && idx < blaze.modpackVersions.length) {
                                            blaze.reinstallOrSwitchModpack(blaze.modpackVersions[idx].versionId)
                                            modal.close()
                                        }
                                    }
                                }

                                TactileButton {
                                    text: "Reinstall Modpack"
                                    variant: "amber"
                                    fontSize: 11
                                    enabledButton: !blaze.isBusy && !blaze.isRunning
                                    implicitHeight: 38
                                    onClicked: {
                                        blaze.reinstallOrSwitchModpack("")
                                        modal.close()
                                    }
                                }
                            }
                        }

                        // Standalone Instance Repair Controls
                        ColumnLayout {
                            visible: !Boolean(blaze.selectedInstanceConfig.isModpack)
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: "This is a standalone custom instance (not linked to an online modpack)."
                                color: "#939AAC"
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                            }

                            TactileButton {
                                text: "Verify & Reinstall Game / Loader Files"
                                variant: "ghost"
                                fontSize: 11
                                enabledButton: !blaze.isBusy && !blaze.isRunning
                                implicitHeight: 38
                                onClicked: {
                                    blaze.prepareSelectedAgain()
                                    modal.close()
                                }
                            }
                        }
                    }

                    // =========================================================
                    // TAB 3: JAVA & MEMORY
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "java"
                        Layout.fillWidth: true
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "MAXIMUM MEMORY ALLOCATION (-Xmx)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(maxRamSlider.value) + " MB"; color: "#FFA652"; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                        }
                        Slider {
                            id: maxRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512
                            background: Rectangle {
                                x: maxRamSlider.leftPadding; y: maxRamSlider.topPadding + maxRamSlider.availableHeight / 2 - 5
                                width: maxRamSlider.availableWidth; height: 10; color: "#050608"
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2; color: "#0E1016"
                                    Rectangle { width: maxRamSlider.visualPosition * parent.width; height: parent.height; color: "#DF6214" }
                                }
                            }
                            handle: Rectangle {
                                x: maxRamSlider.leftPadding + maxRamSlider.visualPosition * (maxRamSlider.availableWidth - width)
                                y: maxRamSlider.topPadding + maxRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 14; implicitHeight: 22; color: "#050608"
                                Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#F4F5F8"; border.color: "#FF8A24"; border.width: 1 }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "INITIAL MEMORY (-Xms)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(minRamSlider.value) + " MB"; color: "#C4CCDE"; font.family: blaze.monoFontFamily }
                        }
                        Slider {
                            id: minRamSlider; Layout.fillWidth: true; from: 256; to: 8192; stepSize: 256
                            background: Rectangle {
                                x: minRamSlider.leftPadding; y: minRamSlider.topPadding + minRamSlider.availableHeight / 2 - 5
                                width: minRamSlider.availableWidth; height: 10; color: "#050608"
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2; color: "#0E1016"
                                    Rectangle { width: minRamSlider.visualPosition * parent.width; height: parent.height; color: "#3D465E" }
                                }
                            }
                            handle: Rectangle {
                                x: minRamSlider.leftPadding + minRamSlider.visualPosition * (minRamSlider.availableWidth - width)
                                y: minRamSlider.topPadding + minRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 14; implicitHeight: 22; color: "#050608"
                                Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#F4F5F8"; border.color: "#6E7791"; border.width: 1 }
                            }
                        }

                        Text { text: "JAVA INSTALLATION (BLANK = AUTO-MATCH PER MINECRAFT VERSION)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            TextField {
                                id: javaPathEdit
                                Layout.fillWidth: true; implicitHeight: 38
                                placeholderText: "Auto-detect compatible Java runtime"
                                placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                                background: OreFieldBg { focused: javaPathEdit.activeFocus }
                            }
                            TactileButton { text: "Browse..."; variant: "ghost"; fontSize: 10; implicitHeight: 38; onClicked: pickJavaExeDlg.open() }
                        }

                        Flow {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: blaze.javaRuntimes
                                delegate: TactileButton {
                                    text: modelData.label
                                    variant: javaPathEdit.text === modelData.path ? "primary" : "ghost"
                                    pixelFont: false
                                    fontSize: 11
                                    implicitHeight: 30
                                    onClicked: javaPathEdit.text = modelData.path
                                }
                            }
                        }

                        Text { text: "LAUNCH-TIME JVM ARGUMENTS"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: jvmArgsEdit
                            Layout.fillWidth: true; implicitHeight: 38
                            placeholderText: "-XX:+UnlockExperimentalVMOptions"
                            placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                            background: OreFieldBg { focused: jvmArgsEdit.activeFocus }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            OreCheck { id: jdwpCheck; text: "Enable JDWP Remote Java Debugger" }
                            Text { text: "PORT:"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: jdwpPortField; Layout.preferredWidth: 84; implicitHeight: 34; text: "5005"
                                color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 10
                                background: OreFieldBg { focused: jdwpPortField.activeFocus }
                            }
                        }

                        OreCheck { id: verboseCheck; text: "Enable verbose mod/Fabric debug logging (-Dfabric.log.level=debug)" }
                    }

                    // =========================================================
                    // TAB 4: WINDOW SETTINGS (Fullscreen, Custom Width & Height)
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "window"
                        Layout.fillWidth: true
                        spacing: 14

                        OreCheck {
                            id: fullscreenCheck
                            text: "Launch Minecraft in Fullscreen mode"
                        }

                        OreCheck {
                            id: customWinCheck
                            enabled: !fullscreenCheck.checked
                            text: "Use custom game window resolution"
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            opacity: (customWinCheck.checked && !fullscreenCheck.checked) ? 1.0 : 0.45

                            ColumnLayout {
                                Layout.preferredWidth: 160; spacing: 5
                                Text { text: "WINDOW WIDTH"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: winWidthEdit
                                    enabled: customWinCheck.checked && !fullscreenCheck.checked
                                    Layout.fillWidth: true; implicitHeight: 38; text: "854"
                                    color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 12
                                    background: OreFieldBg { focused: winWidthEdit.activeFocus }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 160; spacing: 5
                                Text { text: "WINDOW HEIGHT"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: winHeightEdit
                                    enabled: customWinCheck.checked && !fullscreenCheck.checked
                                    Layout.fillWidth: true; implicitHeight: 38; text: "480"
                                    color: "#F4F5F8"; font.family: blaze.monoFontFamily; leftPadding: 12
                                    background: OreFieldBg { focused: winHeightEdit.activeFocus }
                                }
                            }
                        }

                        RowLayout {
                            spacing: 8
                            TactileButton {
                                text: "854 x 480 (Default)"
                                variant: "ghost"; fontSize: 10; implicitHeight: 32
                                onClicked: { customWinCheck.checked = true; winWidthEdit.text = "854"; winHeightEdit.text = "480" }
                            }
                            TactileButton {
                                text: "1280 x 720 (HD)"
                                variant: "ghost"; fontSize: 10; implicitHeight: 32
                                onClicked: { customWinCheck.checked = true; winWidthEdit.text = "1280"; winHeightEdit.text = "720" }
                            }
                            TactileButton {
                                text: "1920 x 1080 (FHD)"
                                variant: "ghost"; fontSize: 10; implicitHeight: 32
                                onClicked: { customWinCheck.checked = true; winWidthEdit.text = "1920"; winHeightEdit.text = "1080" }
                            }
                        }
                    }

                    // =========================================================
                    // TAB 5: LAUNCH HOOKS
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "hooks"
                        Layout.fillWidth: true
                        spacing: 12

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
                    }
                }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#272C3D" }

        // Bottom Save Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Item { Layout.fillWidth: true }
            TactileButton {
                text: "Cancel"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 40
                onClicked: modal.close()
            }
            TactileButton {
                text: "Save Changes"
                variant: "primary"
                fontSize: 12
                implicitWidth: 168
                implicitHeight: 40
                onClicked: {
                    modal.saveAllFields()
                    modal.close()
                }
            }
        }
    }
}
