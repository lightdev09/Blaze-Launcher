import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 832
    height: 648
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 95; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.97; duration: 95; easing.type: Easing.InQuad }
        }
    }

    signal browseHubRequested(string projectType)

    // Sections: "general", "installation", "java", "window", "hooks", "profiles"
    property string currentSection: "general"
    onCurrentSectionChanged: {
        secScroll.contentY = 0
        secSwitchAnim.restart()
    }
    onOpened: secScroll.contentY = 0
    property string editLoader: "Vanilla"
    property string editGroup: "Vanilla"
    property string editSnapAutoMode: "inherit"
    property int editSnapMaxAutoOverride: 0
    property string editSnapBackupJarsMode: "inherit"
    property string editSnapIgnoreMode: "inherit"
    property string editSnapExtendPatterns: ""
    property string editSnapCustomPatterns: ""

    function switchSnapIgnoreMode(nextMode) {
        if (modal.editSnapIgnoreMode === nextMode) return
        if (modal.editSnapIgnoreMode === "extend") {
            modal.editSnapExtendPatterns = instSnapIgnoreEdit.text
        } else if (modal.editSnapIgnoreMode === "custom") {
            modal.editSnapCustomPatterns = instSnapIgnoreEdit.text
        }
        modal.editSnapIgnoreMode = nextMode
        if (nextMode === "extend") {
            instSnapIgnoreEdit.text = modal.editSnapExtendPatterns
        } else if (nextMode === "custom") {
            if (modal.editSnapCustomPatterns.trim().length === 0) {
                modal.editSnapCustomPatterns = blaze.snapshotIgnorePatterns
            }
            instSnapIgnoreEdit.text = modal.editSnapCustomPatterns
        }
    }
    property bool creatingGroupInline: false
    property bool includeSavesInExport: false
    property bool confirmingDelete: false
    property string confirmDeleteProfileId: ""
    property string editingProfileId: ""

    readonly property string savedLoader: (blaze.selectedInstanceConfig.loader && blaze.selectedInstanceConfig.loader.length > 0)
                                          ? blaze.selectedInstanceConfig.loader : "Vanilla"
    readonly property string savedVersion: blaze.selectedInstanceConfig.mcVersion || ""
    readonly property bool isCurrentlyModded: savedLoader !== "Vanilla"
    readonly property bool isModpackInst: Boolean(blaze.selectedInstanceConfig.isModpack)
    readonly property bool isModpackLocked: Boolean(blaze.selectedInstanceConfig.modpackLocked)
    readonly property bool revertingToVanilla: !isModpackLocked && isCurrentlyModded && editLoader === "Vanilla"
    readonly property bool changingModdedVersion: !isModpackLocked && isCurrentlyModded && editLoader !== "Vanilla" &&
                                                  instVerCombo.currentText.length > 0 &&
                                                  instVerCombo.currentText !== savedVersion

    function openSection(sec) {
        if (sec === "commands") currentSection = "hooks"
        else if (sec === "export" || sec === "mrpack") currentSection = "general"
        else currentSection = sec || "general"
        loadFieldsFromBackend()
        secScroll.contentY = 0
        modal.open()
        secScroll.contentY = 0
        if (sec === "mrpack") {
            openMrpackExportDialog()
        }
    }

    function openMrpackExportDialog() {
        mrpackNameEdit.text = blaze.selectedName || "Blaze Modpack"
        mrpackVersionEdit.text = "1.0.0"
        mrpackSummaryEdit.text = "Exported from Blaze Launcher (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")"
        mrpackConfigsChk.checked = true
        mrpackSavesChk.checked = modal.includeSavesInExport
        mrpackExportPopup.open()
    }

    function openCropPreview(mode, fileUrlOrPath) {
        imageCropModal.openFor(mode, fileUrlOrPath)
    }

    function loadFieldsFromBackend() {
        confirmingDelete = false
        confirmDeleteProfileId = ""
        editingProfileId = ""
        var c = blaze.selectedInstanceConfig
        instNameEdit.text = c.name || ""
        editLoader = c.loader || "Vanilla"
        editGroup = c.group || "Ungrouped"
        creatingGroupInline = false
        settingsNewGroupField.text = ""
        var gIdx = blaze.instanceGroupNames.indexOf(editGroup)
        if (gIdx >= 0) instGroupCombo.currentIndex = gIdx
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

        editSnapAutoMode = c.snapshotAutoMode || "inherit"
        editSnapMaxAutoOverride = c.snapshotMaxAutoOverride || 0
        editSnapBackupJarsMode = c.snapshotBackupJarsMode || "inherit"
        editSnapIgnoreMode = c.snapshotIgnoreMode || "inherit"
        var savedPat = c.snapshotIgnorePatterns || ""
        editSnapExtendPatterns = (editSnapIgnoreMode === "extend") ? savedPat : ""
        editSnapCustomPatterns = (editSnapIgnoreMode === "custom" && savedPat.trim().length > 0)
                                 ? savedPat : (blaze.snapshotIgnorePatterns || "")
        instSnapIgnoreEdit.text = (editSnapIgnoreMode === "custom") ? editSnapCustomPatterns : editSnapExtendPatterns
        syncOriginInput.text = c.syncOriginUrl || ""
        syncAutoCheck.checked = Boolean(c.syncAutoEnabled)
        snapshotsSyncTab.syncShowCreateRepo = false
        syncNewRepoNameField.text = (c.name || "my-server").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") + "-sync"
        blaze.refreshSelectedInstanceSyncStatus()
        blaze.refreshInstanceSnapshots()

        if (c.isModpack && blaze.modpackVersions.length === 0 && !blaze.modpackVersionsBusy) {
            blaze.fetchSelectedModpackVersions()
        }
    }

    function saveAllFields(confirmClearMods) {
        var cur = blaze.selectedInstanceConfig
        cur.name = instNameEdit.text
        cur.group = modal.editGroup
        cur.loader = modal.editLoader
        cur.confirmClearMods = Boolean(confirmClearMods)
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
        cur.snapshotAutoMode = modal.editSnapAutoMode
        cur.snapshotMaxAutoOverride = modal.editSnapMaxAutoOverride
        cur.snapshotBackupJarsMode = modal.editSnapBackupJarsMode
        cur.snapshotIgnoreMode = modal.editSnapIgnoreMode
        cur.snapshotIgnorePatterns = (modal.editSnapIgnoreMode === "inherit") ? "" : instSnapIgnoreEdit.text
        blaze.saveInstanceSettings(cur)
    }

    Loader {
        id: pickIconDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerIconDlg
                FileDialog {
                    id: innerIconDlg
                    title: "Choose Instance Icon (.png, .jpg, .webp)"
                    nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.ico)", "All files (*)"]
                    onAccepted: {
                        imageCropModal.openFor("icon", selectedFile.toString())
                        Qt.callLater(function() { pickIconDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { pickIconDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: pickBannerDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerBannerDlg
                FileDialog {
                    id: innerBannerDlg
                    title: "Choose Custom Hero Banner (.png, .jpg, .webp)"
                    nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)", "All files (*)"]
                    onAccepted: {
                        imageCropModal.openFor("banner", selectedFile.toString())
                        Qt.callLater(function() { pickBannerDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { pickBannerDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: imageCropModal
        objectName: "imageCropModal"
        active: false
        function openFor(mode, src) { active = true; if (item) item.popup.openFor(mode, src) }
        sourceComponent: Component {
            Item {
                property alias popup: innerCropModal
                ImageCropModal {
                    id: innerCropModal
                    parent: Overlay.overlay
                    onCropApplied: function(mode, sourcePath, nx, ny, nw, nh) {
                        if (mode === "icon") {
                            blaze.setInstanceIconCropped(sourcePath, nx, ny, nw, nh)
                        } else {
                            blaze.setInstanceBannerCropped(sourcePath, nx, ny, nw, nh)
                        }
                    }
                    onClosed: Qt.callLater(function() { if (!opened) imageCropModal.active = false })
                }
            }
        }
    }

    Popup {
        id: revertConfirmPopup
        anchors.centerIn: Overlay.overlay
        width: 500
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: "#C62D39"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: "Revert to Vanilla & Delete Mods?"
                    color: blaze.themeDangerFg
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    ToolTip.visible: isHovered
                    ToolTip.delay: 300
                    ToolTip.text: "Close"
                    onClicked: revertConfirmPopup.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: warnBodyCol.implicitHeight + 24
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeDangerBg
                    border.color: blaze.themeDangerBorder
                    border.width: 1
                }
                ColumnLayout {
                    id: warnBodyCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Switching '" + blaze.selectedName + "' from " + modal.savedLoader +
                              " back to Vanilla will permanently delete all " + blaze.instanceMods.length +
                              (blaze.instanceMods.length === 1 ? " installed mod" : " installed mods") +
                              " in this instance's .minecraft/mods/ folder."
                        color: "#FFD8DC"
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Any singleplayer worlds that depend on those mods may break, lose modded items/blocks, or fail to load."
                        color: "#F0A8AE"
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: revertConfirmPopup.close()
                }
                TactileButton {
                    text: "Delete Mods & Revert"
                    variant: "danger"
                    fontSize: 11
                    implicitWidth: 196
                    implicitHeight: 38
                    onClicked: {
                        revertConfirmPopup.close()
                        modal.saveAllFields(true)
                        modal.close()
                    }
                }
            }
        }
    }

    Loader {
        id: pickJavaExeDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerJavaDlg
                FileDialog {
                    id: innerJavaDlg
                    title: "Select Java Executable (java.exe / javaw.exe)"
                    nameFilters: ["Java Executable (java.exe javaw.exe)", "All files (*)"]
                    onAccepted: {
                        var u = selectedFile.toString()
                        if (u.indexOf("file:///") === 0) u = u.substring(8)
                        javaPathEdit.text = decodeURIComponent(u)
                        Qt.callLater(function() { pickJavaExeDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { pickJavaExeDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: exportSaveDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerExportDlg
                FileDialog {
                    id: innerExportDlg
                    fileMode: FileDialog.SaveFile
                    title: "Export Portable Instance (.zip)"
                    nameFilters: ["Blaze Portable Instance (*.zip)"]
                    onAccepted: {
                        blaze.exportInstanceToFile(selectedFile.toString(), modal.includeSavesInExport)
                        Qt.callLater(function() { exportSaveDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { exportSaveDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: mrpackSaveDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerMrpackDlg
                FileDialog {
                    id: innerMrpackDlg
                    fileMode: FileDialog.SaveFile
                    title: "Export Standard Modrinth Modpack (.mrpack)"
                    nameFilters: ["Modrinth Modpack (*.mrpack)"]
                    onAccepted: {
                        mrpackExportPopup.close()
                        blaze.exportInstanceAsMrpack(
                            selectedFile.toString(),
                            mrpackNameEdit.text,
                            mrpackVersionEdit.text,
                            mrpackSummaryEdit.text,
                            mrpackConfigsChk.checked,
                            mrpackSavesChk.checked
                        )
                        Qt.callLater(function() { mrpackSaveDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { mrpackSaveDlg.active = false })
                }
            }
        }
    }

    Popup {
        id: mrpackExportPopup
        anchors.centerIn: Overlay.overlay
        width: 500
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.accentBright
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Export as Modrinth .mrpack"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: mrpackExportPopup.close()
                }
            }

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Creates a standard Modrinth Modpack (.mrpack) compatible with Modrinth App, Prism Launcher, ATLauncher, and Blaze Launcher. Enabled Modrinth mods are linked via CDN hashes; custom mods and configs are bundled in overrides/."
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "PACK NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: mrpackNameEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 10
                        background: OreFieldBg { focused: mrpackNameEdit.activeFocus }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 132
                    spacing: 4
                    Text { text: "PACK VERSION"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: mrpackVersionEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        text: "1.0.0"
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 10
                        background: OreFieldBg { focused: mrpackVersionEdit.activeFocus }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text { text: "SUMMARY (OPTIONAL)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                TextField {
                    id: mrpackSummaryEdit
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "Short description of this modpack..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    leftPadding: 10
                    background: OreFieldBg { focused: mrpackSummaryEdit.activeFocus }
                }
            }

            OreCheck {
                id: mrpackConfigsChk
                checked: true
                text: "Include config/, options.txt, and servers.dat in overrides/"
            }

            OreCheck {
                id: mrpackSavesChk
                checked: false
                text: "Include singleplayer worlds (saves/) in overrides/"
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; implicitHeight: 36; onClicked: mrpackExportPopup.close() }
                TactileButton {
                    text: "Export .mrpack..."
                    variant: "primary"
                    fontSize: 11
                    enabledButton: !blaze.modsBusy
                    implicitWidth: 162
                    implicitHeight: 36
                    onClicked: mrpackSaveDlg.open()
                }
            }
        }
    }

    component OreFieldBg: Rectangle {
        property bool focused: false
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: blaze.themeBgInput
            border.color: parent.focused ? blaze.accentBright : blaze.themeBorder
            border.width: 1
        }
    }

    component OreCheck: CheckBox {
        id: chk
        indicator: Rectangle {
            implicitWidth: 18; implicitHeight: 18
            y: parent.height / 2 - height / 2
            color: blaze.themeBgFrame
            radius: blaze.isModernTheme ? 5 : blaze.themeRadiusControl
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 5 : blaze.themeRadiusControl
                color: chk.checked ? blaze.accentColor : blaze.themeBgInput
                border.color: chk.checked ? blaze.accentColor : blaze.themeBorderStrong
                border.width: 1
                Canvas {
                    visible: chk.checked
                    anchors.centerIn: parent
                    width: 10; height: 8
                    property bool volcanic: blaze.isVolcanicTheme
                    onVolcanicChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        if (volcanic) {
                            ctx.fillStyle = "#FFFFFF"
                            ctx.fillRect(0, 4, 2, 2); ctx.fillRect(2, 6, 2, 2)
                            ctx.fillRect(4, 4, 2, 2); ctx.fillRect(6, 2, 2, 2); ctx.fillRect(8, 0, 2, 2)
                        } else {
                            ctx.strokeStyle = "#FFFFFF"
                            ctx.lineWidth = 1.8
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(1.2, 4.2); ctx.lineTo(3.8, 6.8); ctx.lineTo(8.8, 1.4)
                            ctx.stroke()
                        }
                    }
                }
            }
        }
        contentItem: Text {
            text: chk.text
            color: blaze.themeTextSecondary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            leftPadding: chk.indicator.width + 8
            verticalAlignment: Text.AlignVCenter
        }
    }

    component ModalMenuRow: Rectangle {
        id: mmr
        property string label: ""
        property bool dangerItem: false
        signal triggered()
        Layout.fillWidth: true
        implicitHeight: 32
        color: mmrArea.containsMouse ? (dangerItem ? blaze.themeDangerBg : blaze.themeBgCardHover) : "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 10
            text: mmr.label
            color: mmr.dangerItem ? blaze.themeDangerFg : (mmrArea.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            font.weight: mmr.dangerItem ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
        }

        MouseArea {
            id: mmrArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mmr.triggered()
        }
    }

    component ModalSidebarBtn: Rectangle {
        id: msb
        property string secId: ""
        property string label: ""
        readonly property bool activeSec: modal.currentSection === secId

        Layout.fillWidth: true
        implicitHeight: 38
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? 10 : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? 10 : blaze.themeRadiusControl
            color: msb.activeSec ? blaze.accentTint : (msbMouse.containsMouse ? blaze.themeBgCardHover : (blaze.isModernTheme ? "transparent" : blaze.themeBgCardAlt))
            border.width: blaze.isModernTheme ? (msb.activeSec ? 1 : 0) : 1
            border.color: msb.activeSec
                          ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright)
                          : blaze.themeBorderSubtle
            Behavior on color { ColorAnimation { duration: 110 } }
            Behavior on border.color { ColorAnimation { duration: 110 } }

            Rectangle {
                visible: !blaze.isModernTheme
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: msb.activeSec ? parent.height : 0
                color: blaze.accentBright
                Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 12
                text: msb.label
                color: msb.activeSec ? blaze.accentSoft : (msbMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                Behavior on color { ColorAnimation { duration: 100 } }
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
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

    Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
    background: Rectangle {
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusModal
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusModal
            color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            spacing: 14

        // Modal Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCardAlt; border.color: blaze.themeBorderStrong; border.width: 1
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
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    text: blaze.selectedLoader + " " + blaze.selectedVersion +
                          (blaze.showPlaytime ? ("  |  " + blaze.selectedPlayTime) : "")
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                }
            }

            TactileButton {
                text: ""
                iconKind: "close"
                variant: "ghost"
                implicitWidth: 34
                implicitHeight: 34
                ToolTip.visible: isHovered
                ToolTip.delay: 300
                ToolTip.text: "Close"
                onClicked: modal.close()
            }
        }

        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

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
                ModalSidebarBtn { secId: "profiles";     label: "Profiles" }
                ModalSidebarBtn { secId: "snapshots";    label: "Snapshots & Sync" }

                Item { Layout.fillHeight: true }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.minimumWidth: 1; Layout.maximumWidth: 1; Layout.fillHeight: true; color: blaze.themeBorder }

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

                    ParallelAnimation {
                        id: secSwitchAnim
                        NumberAnimation { target: secInnerCol; property: "opacity"; from: 0.45; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
                        NumberAnimation { target: secInnerCol; property: "y"; from: 6; to: 0; duration: 140; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: secInnerCol
                        x: 0
                        y: 0
                        width: secScroll.contentWidth
                        height: implicitHeight
                        spacing: 14

                        Item { Layout.fillWidth: true; Layout.preferredHeight: 2 }

                    // =========================================================
                    // TAB 1: GENERAL (Name, Group, Icon, Banner, Duplicate, Shortcut, Export, Delete)
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "general"
                        Layout.fillWidth: true
                        spacing: 10

                        Text { text: "INSTANCE NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: instNameEdit
                            Layout.fillWidth: true
                            implicitHeight: 38
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 13
                            leftPadding: 12
                            background: OreFieldBg { focused: instNameEdit.activeFocus }
                        }

                        // Instance Group Selector + Inline Custom Group Creation
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            OreComboBox {
                                id: instGroupCombo
                                Layout.fillWidth: true
                                implicitHeight: 46
                                label: "INSTANCE GROUP"
                                displayValue: modal.editGroup
                                model: blaze.instanceGroupNames
                                onActivated: function(idx) {
                                    if (idx >= 0 && idx < blaze.instanceGroupNames.length) {
                                        modal.editGroup = blaze.instanceGroupNames[idx]
                                    }
                                }
                            }

                            TactileButton {
                                text: ""
                                iconKind: modal.creatingGroupInline ? "close" : "plus"
                                variant: "ghost"
                                implicitWidth: 46
                                implicitHeight: 46
                                ToolTip.visible: isHovered
                                ToolTip.delay: 250
                                ToolTip.text: modal.creatingGroupInline ? "Cancel new group" : "Create new custom group"
                                onClicked: {
                                    modal.creatingGroupInline = !modal.creatingGroupInline
                                    if (modal.creatingGroupInline) {
                                        settingsNewGroupField.text = ""
                                        settingsNewGroupField.forceActiveFocus()
                                    }
                                }
                            }
                        }

                        RowLayout {
                            visible: modal.creatingGroupInline
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: settingsNewGroupField
                                Layout.fillWidth: true
                                implicitHeight: 36
                                placeholderText: "New group name..."
                                placeholderTextColor: blaze.themeTextDim
                                color: blaze.themeTextPrimary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                leftPadding: 12
                                onAccepted: addSettingsGrpBtn.clicked()
                                background: OreFieldBg { focused: settingsNewGroupField.activeFocus }
                            }

                            TactileButton {
                                id: addSettingsGrpBtn
                                text: "Add"
                                variant: "primary"
                                fontSize: 10
                                implicitWidth: 74
                                implicitHeight: 36
                                onClicked: {
                                    var nm = settingsNewGroupField.text.trim()
                                    if (nm.length > 0 && blaze.createInstanceGroup(nm)) {
                                        modal.editGroup = nm
                                        var idx = blaze.instanceGroupNames.indexOf(nm)
                                        if (idx >= 0) instGroupCombo.currentIndex = idx
                                        modal.creatingGroupInline = false
                                    }
                                }
                            }
                        }

                        // Icon & Banner Visual Preview Row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14

                            // Instance Icon Card (1:1 preview + Choose/Crop + Reset)
                            Rectangle {
                                Layout.preferredWidth: 236
                                implicitHeight: 142
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCardAlt; border.color: blaze.themeBorder; border.width: 1
                                }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    Text { text: "INSTANCE ICON"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        Rectangle {
                                            Layout.preferredWidth: 62; Layout.preferredHeight: 62
                                            color: blaze.themeBgFrame
                                            Rectangle {
                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusCard
                                                color: "#1A1E2A"
                                                border.color: iconThumbHover.containsMouse ? blaze.accentBright : blaze.themeBorderStrong
                                                border.width: 1
                                                clip: true
                                                Image {
                                                    anchors.centerIn: parent
                                                    width: Boolean(blaze.selectedInstanceConfig.hasCustomIcon) ? parent.width - 2 : 46
                                                    height: Boolean(blaze.selectedInstanceConfig.hasCustomIcon) ? parent.height - 2 : 46
                                                    source: blaze.selectedIconUrl
                                                    fillMode: Boolean(blaze.selectedInstanceConfig.hasCustomIcon) ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                                    smooth: true
                                                    cache: false
                                                }
                                            }
                                            MouseArea {
                                                id: iconThumbHover
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (Boolean(blaze.selectedInstanceConfig.hasCustomIcon)) {
                                                        imageCropModal.openFor("icon", blaze.selectedIconUrl)
                                                    } else {
                                                        pickIconDlg.open()
                                                    }
                                                }
                                            }
                                            ToolTip.visible: iconThumbHover.containsMouse
                                            ToolTip.delay: 250
                                            ToolTip.text: Boolean(blaze.selectedInstanceConfig.hasCustomIcon) ? "Click to re-crop icon" : "Click to choose icon"
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 3
                                            Text {
                                                text: Boolean(blaze.selectedInstanceConfig.hasCustomIcon) ? "Custom icon" : "Default MC logo"
                                                color: blaze.themeTextSecondary; font.family: blaze.monoFontFamily; font.pixelSize: 11
                                                elide: Text.ElideRight; Layout.fillWidth: true
                                            }
                                            Text {
                                                text: "1:1 square crop"
                                                color: blaze.themeTextDim; font.family: blaze.uiFontFamily; font.pixelSize: 11
                                            }
                                        }
                                    }

                                    RowLayout {
                                        spacing: 6
                                        TactileButton { text: "Choose..."; variant: "primary"; fontSize: 10; implicitHeight: 32; onClicked: pickIconDlg.open() }
                                        TactileButton {
                                            visible: Boolean(blaze.selectedInstanceConfig.hasCustomIcon)
                                            text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                                            onClicked: blaze.setInstanceIcon("")
                                        }
                                    }
                                }
                            }

                            // Instance Banner Card (Live Visual Banner Thumbnail + Choose/Crop + Reset)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 142
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCardAlt; border.color: blaze.themeBorder; border.width: 1
                                }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: "HERO BANNER IMAGE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                        Text {
                                            text: Boolean(blaze.selectedInstanceConfig.hasCustomBanner) ? "Custom" : "Default"
                                            color: Boolean(blaze.selectedInstanceConfig.hasCustomBanner) ? blaze.accentSoft : blaze.themeTextDim
                                            font.family: blaze.monoFontFamily; font.pixelSize: 10
                                        }
                                    }

                                    // Live Visual Banner Thumbnail Preview
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 62
                                        color: blaze.themeBgFrame

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: blaze.themeBgCard
                                            border.color: bannerThumbHover.containsMouse ? blaze.accentBright : blaze.themeBorderStrong
                                            border.width: 1
                                            clip: true

                                            Image {
                                                visible: blaze.selectedBannerUrl.length > 0
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                source: blaze.selectedBannerUrl
                                                fillMode: Image.PreserveAspectCrop
                                                smooth: true
                                                cache: false
                                            }

                                            // Miniature Default Volcanic Horizon Preview when no custom banner is set
                                            Canvas {
                                                visible: blaze.selectedBannerUrl.length === 0
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                onWidthChanged: requestPaint()
                                                onHeightChanged: requestPaint()
                                                onPaint: {
                                                    var ctx = getContext("2d")
                                                    var w = width, h = height
                                                    ctx.clearRect(0, 0, w, h)
                                                    var grad = ctx.createRadialGradient(w * 0.78, h * 0.45, 4, w * 0.78, h * 0.45, w * 0.6)
                                                    grad.addColorStop(0.0, "rgba(255, 138, 36, 0.36)")
                                                    grad.addColorStop(0.55, "rgba(223, 98, 20, 0.14)")
                                                    grad.addColorStop(1.0, "rgba(21, 24, 33, 0.0)")
                                                    ctx.fillStyle = grad
                                                    ctx.fillRect(0, 0, w, h)
                                                    ctx.fillStyle = "rgba(255, 196, 102, 0.40)"
                                                    ctx.fillRect(w - 58, 12, 16, 16)
                                                    ctx.fillStyle = "#1D212E"
                                                    for (var x1 = Math.floor(w * 0.32); x1 < w; x1 += 6) {
                                                        var bh = Math.floor(10 + 8 * Math.sin(x1 * 0.09) + 5 * Math.cos(x1 * 0.15))
                                                        ctx.fillRect(x1, h - bh, 6, bh)
                                                    }
                                                    ctx.fillStyle = "#10131B"
                                                    for (var x2 = Math.floor(w * 0.46); x2 < w; x2 += 6) {
                                                        var bh2 = Math.floor(6 + 5 * Math.cos(x2 * 0.12))
                                                        ctx.fillRect(x2, h - bh2, 6, bh2)
                                                    }
                                                }
                                            }

                                            // Subtle hover overlay hint
                                            Rectangle {
                                                visible: bannerThumbHover.containsMouse
                                                anchors.fill: parent
                                                color: "#66050608"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: Boolean(blaze.selectedInstanceConfig.hasCustomBanner) ? "Click to re-crop banner" : "Click to choose banner"
                                                    color: "#FFFFFF"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: bannerThumbHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (Boolean(blaze.selectedInstanceConfig.hasCustomBanner)) {
                                                    imageCropModal.openFor("banner", blaze.selectedBannerUrl)
                                                } else {
                                                    pickBannerDlg.open()
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        spacing: 6
                                        TactileButton { text: "Choose Banner..."; variant: "primary"; fontSize: 10; implicitHeight: 32; onClicked: pickBannerDlg.open() }
                                        TactileButton {
                                            visible: Boolean(blaze.selectedInstanceConfig.hasCustomBanner)
                                            text: "Reset"; variant: "ghost"; fontSize: 10; implicitHeight: 32
                                            onClicked: blaze.setInstanceBanner("")
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

                        Text { text: "INSTANCE MANAGEMENT & SHORTCUTS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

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
                                text: "Export as .mrpack..."
                                variant: "primary"
                                fontSize: 10
                                enabledButton: !blaze.modsBusy
                                implicitHeight: 36
                                onClicked: modal.openMrpackExportDialog()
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

                        // Managed Modpack Unlock Toggle Card (Modrinth-style "Edit modpack as instance")
                        Rectangle {
                            visible: modal.isModpackInst
                            Layout.fillWidth: true
                            implicitHeight: mpUnlockRow.implicitHeight + 24
                            color: blaze.themeBgFrame

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.selectedModpackUnlocked ? "#16241B" : blaze.accentTint
                                border.color: blaze.selectedModpackUnlocked ? "#2F8A4D" : blaze.accentBorderMuted
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Behavior on border.color { ColorAnimation { duration: 150 } }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 3
                                    color: blaze.selectedModpackUnlocked ? "#3EE077" : blaze.accentBright
                                }
                            }

                            RowLayout {
                                id: mpUnlockRow
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                anchors.topMargin: 12
                                anchors.bottomMargin: 12
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: "EDIT MODPACK AS INSTANCE"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 11
                                        }
                                        Rectangle {
                                            color: blaze.selectedModpackUnlocked ? "#1C4228" : "#2A1F14"
                                            border.color: blaze.selectedModpackUnlocked ? "#3EE077" : blaze.accentBright
                                            border.width: 1
                                            implicitWidth: mpStateLbl.implicitWidth + 12
                                            implicitHeight: 18
                                            Text {
                                                id: mpStateLbl
                                                anchors.centerIn: parent
                                                text: blaze.selectedModpackUnlocked ? "UNLOCKED" : "MANAGED"
                                                color: blaze.selectedModpackUnlocked ? "#78F5A4" : blaze.accentSoft
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: blaze.selectedModpackUnlocked
                                              ? "All settings are unlocked. You can change mod loader, Minecraft version, and modify or remove bundled modpack content freely."
                                              : "Mod loader, Minecraft version, and bundled modpack content are locked. You can still add/remove your own mods or turn this on to unlock everything."
                                        color: blaze.themeBadgeFg
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                    }
                                }

                                // Theme-Adaptive Toggle Switch
                                Rectangle {
                                    id: unlockToggle
                                    Layout.preferredWidth: 50
                                    Layout.preferredHeight: 28
                                    Layout.alignment: Qt.AlignVCenter
                                    color: blaze.themeBgFrame
                                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                        color: blaze.selectedModpackUnlocked
                                               ? (unlockSwMouse.containsMouse ? "#25BA52" : (blaze.isModernTheme ? "#1BD96A" : "#1FA347"))
                                               : (unlockSwMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
                                        border.width: blaze.isModernTheme ? (blaze.selectedModpackUnlocked ? 0 : 1) : 1
                                        border.color: blaze.selectedModpackUnlocked ? "#5CE083" : blaze.themeBorder
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                        Behavior on border.color { ColorAnimation { duration: 150 } }
                                    }

                                    Rectangle {
                                        y: blaze.isModernTheme ? 3 : 4
                                        width: blaze.isModernTheme ? 22 : 20
                                        height: blaze.isModernTheme ? 22 : 20
                                        radius: blaze.isModernTheme ? 11 : (blaze.isClassicTheme ? 2 : 0)
                                        x: blaze.selectedModpackUnlocked ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
                                        color: "#FFFFFF"
                                        border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
                                        border.width: blaze.isVolcanicTheme ? 1 : 0
                                        Behavior on x { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                                    }

                                    MouseArea {
                                        id: unlockSwMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: blaze.setModpackUnlocked(!blaze.selectedModpackUnlocked)
                                    }
                                }
                            }
                        }

                        Text { text: "MOD LOADER"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: ["Vanilla", "Fabric", "Quilt", "Forge", "NeoForge"]
                                delegate: TactileButton {
                                    readonly property bool isCrossLoaderLocked: modal.isModpackLocked ||
                                        (modal.isCurrentlyModded && modelData !== "Vanilla" && modelData !== modal.savedLoader)
                                    text: modelData
                                    variant: modal.editLoader === modelData
                                             ? (modelData === "Vanilla" && modal.isCurrentlyModded ? "danger" : "primary")
                                             : "ghost"
                                    fontSize: 11
                                    implicitHeight: 38
                                    enabledButton: !isCrossLoaderLocked
                                    ToolTip.visible: isHovered && isCrossLoaderLocked
                                    ToolTip.delay: 200
                                    ToolTip.text: modal.isModpackLocked
                                                  ? "Locked by modpack. Enable 'Edit modpack as instance' above to unlock."
                                                  : ("Cannot switch directly from " + modal.savedLoader + " to " + modelData + ". Revert to Vanilla first.")
                                    onClicked: modal.editLoader = modelData
                                }
                            }
                        }

                        // Inline explanation when currently modded and not yet reverting
                        Text {
                            visible: modal.isCurrentlyModded && !modal.revertingToVanilla && !modal.isModpackLocked
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: "Switching directly from " + modal.savedLoader +
                                  " to another mod loader is disabled to prevent broken mods. To change loaders, revert to Vanilla first (this deletes installed mods)."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }

                        // Destructive Warning Box when reverting Modded -> Vanilla
                        Rectangle {
                            visible: modal.revertingToVanilla
                            Layout.fillWidth: true
                            implicitHeight: revertWarnCol.implicitHeight + 24
                            color: blaze.themeBgFrame

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: "#2A1216"
                                border.color: "#D93B47"
                                border.width: 1
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 3
                                    color: "#FF6673"
                                }
                            }

                            ColumnLayout {
                                id: revertWarnCol
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 14
                                anchors.topMargin: 12
                                anchors.bottomMargin: 12
                                spacing: 5

                                Text {
                                    text: "WARNING: ALL INSTALLED MODS WILL BE DELETED"
                                    color: blaze.themeDangerFg
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Reverting from " + modal.savedLoader + " back to Vanilla will permanently delete all " +
                                          blaze.instanceMods.length + (blaze.instanceMods.length === 1 ? " mod" : " mods") +
                                          " in this instance's mods/ folder. Worlds using those mods may break or fail to load."
                                    color: "#FFD8DC"
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }
                            }
                        }

                        OreComboBox {
                            id: instVerCombo
                            Layout.fillWidth: true
                            implicitHeight: 48
                            enabled: !modal.isModpackLocked
                            label: "MINECRAFT VERSION"
                            model: blaze.versionOptions
                        }

                        // Caution Box when changing MC Version on a Modded instance
                        Rectangle {
                            visible: modal.changingModdedVersion
                            Layout.fillWidth: true
                            implicitHeight: verWarnTxt.implicitHeight + 20
                            color: blaze.themeBgFrame

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: "#261A10"
                                border.color: blaze.accentBright
                                border.width: 1
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 3
                                    color: "#FF9E44"
                                }
                            }

                            Text {
                                id: verWarnTxt
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 14
                                anchors.topMargin: 10
                                anchors.bottomMargin: 10
                                wrapMode: Text.WordWrap
                                text: "Changing Minecraft version from " + modal.savedVersion + " to " + instVerCombo.currentText +
                                      " on a " + modal.savedLoader + " instance may break installed mods (" +
                                      blaze.instanceMods.length + ") until they are updated for the new version."
                                color: "#FFD8B0"
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

                        Text { text: "MODPACK VERSION & REINSTALL"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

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

                            Rectangle {
                                visible: Boolean(blaze.selectedInstanceConfig.hasModpackUpdate)
                                Layout.fillWidth: true
                                implicitHeight: mpUpdRow.implicitHeight + 18
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: "#291D0F"
                                    border.color: "#E0972E"
                                    border.width: 1
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 3
                                        color: "#FFB94D"
                                    }
                                }
                                RowLayout {
                                    id: mpUpdRow
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    anchors.topMargin: 9
                                    anchors.bottomMargin: 9
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: "MODPACK UPDATE AVAILABLE"
                                            color: "#FFD180"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 10
                                        }
                                        Text {
                                            text: "New release " + (blaze.selectedInstanceConfig.modpackLatestVersion || "latest") +
                                                  " is available. Worlds, settings, and added mods are preserved."
                                            color: "#E8D5BA"
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
                                    TactileButton {
                                        text: "Update Now"
                                        variant: "amber"
                                        fontSize: 10
                                        enabledButton: !blaze.isBusy && !blaze.isRunning && !blaze.modsBusy
                                        implicitHeight: 34
                                        onClicked: {
                                            blaze.reinstallOrSwitchModpack(blaze.selectedInstanceConfig.modpackLatestVersionId || "")
                                            modal.close()
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                visible: blaze.modpackVersionsBusy && blaze.modpackVersions.length === 0
                                spacing: 8
                                BlazeSpinner { size: 22; running: blaze.modpackVersionsBusy }
                                Text {
                                    text: "Loading available modpack versions..."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                            }

                            OreComboBox {
                                id: mpVerCombo
                                visible: blaze.modpackVersions.length > 0
                                Layout.fillWidth: true
                                implicitHeight: 48
                                label: "SELECT MODPACK VERSION"
                                model: blaze.modpackVersions
                                textRole: "label"
                                currentIndex: {
                                    var vid = blaze.selectedModpackVersionId
                                    var list = blaze.modpackVersions
                                    if (!list || list.length === 0) return 0
                                    for (var i = 0; i < list.length; ++i) {
                                        if (vid.length > 0 && list[i].versionId === vid) return i
                                    }
                                    return 0
                                }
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
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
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
                            Text { text: "MAXIMUM MEMORY ALLOCATION (-Xmx)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(maxRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
                        }
                        Slider {
                            id: maxRamSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512
                            background: Rectangle {
                                x: maxRamSlider.leftPadding; y: maxRamSlider.topPadding + maxRamSlider.availableHeight / 2 - 5
                                width: maxRamSlider.availableWidth; height: 10; color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                                    radius: blaze.themeRadiusCard
                                    Rectangle { width: maxRamSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                                }
                            }
                            handle: Rectangle {
                                x: maxRamSlider.leftPadding + maxRamSlider.visualPosition * (maxRamSlider.availableWidth - width)
                                y: maxRamSlider.topPadding + maxRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
                                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1; radius: blaze.themeRadiusControl }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "INITIAL MEMORY (-Xms)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                            Text { text: Math.round(minRamSlider.value) + " MB"; color: blaze.themeBadgeFg; font.family: blaze.monoFontFamily }
                        }
                        Slider {
                            id: minRamSlider; Layout.fillWidth: true; from: 256; to: 8192; stepSize: 256
                            background: Rectangle {
                                x: minRamSlider.leftPadding; y: minRamSlider.topPadding + minRamSlider.availableHeight / 2 - 5
                                width: minRamSlider.availableWidth; height: 10; color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                                    radius: blaze.themeRadiusCard
                                    Rectangle { width: minRamSlider.visualPosition * parent.width; height: parent.height; color: "#3D465E" }
                                }
                            }
                            handle: Rectangle {
                                x: minRamSlider.leftPadding + minRamSlider.visualPosition * (minRamSlider.availableWidth - width)
                                y: minRamSlider.topPadding + minRamSlider.availableHeight / 2 - height / 2
                                implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
                                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: "#6E7791"; border.width: 1; radius: blaze.themeRadiusControl }
                            }
                        }

                        Text { text: "JAVA INSTALLATION (BLANK = AUTO-MATCH PER MINECRAFT VERSION)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            TextField {
                                id: javaPathEdit
                                Layout.fillWidth: true; implicitHeight: 38
                                placeholderText: "Auto-detect compatible Java runtime"
                                placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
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

                        Text { text: "LAUNCH-TIME JVM ARGUMENTS"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: jvmArgsEdit
                            Layout.fillWidth: true; implicitHeight: 38
                            placeholderText: "-XX:+UnlockExperimentalVMOptions"
                            placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                            background: OreFieldBg { focused: jvmArgsEdit.activeFocus }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            OreCheck { id: jdwpCheck; text: "Enable JDWP Remote Java Debugger" }
                            Text { text: "PORT:"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            TextField {
                                id: jdwpPortField; Layout.preferredWidth: 84; implicitHeight: 34; text: "5005"
                                color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 10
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
                                Text { text: "WINDOW WIDTH"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: winWidthEdit
                                    enabled: customWinCheck.checked && !fullscreenCheck.checked
                                    Layout.fillWidth: true; implicitHeight: 38; text: "854"
                                    color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 12
                                    background: OreFieldBg { focused: winWidthEdit.activeFocus }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 160; spacing: 5
                                Text { text: "WINDOW HEIGHT"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                TextField {
                                    id: winHeightEdit
                                    enabled: customWinCheck.checked && !fullscreenCheck.checked
                                    Layout.fillWidth: true; implicitHeight: 38; text: "480"
                                    color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; leftPadding: 12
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

                        Text { text: "PRE-LAUNCH COMMAND (RUNS IN .MINECRAFT BEFORE JVM)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: preCmdField; Layout.fillWidth: true; implicitHeight: 38; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                            placeholderText: "Optional shell command before game launch..."; placeholderTextColor: "#656C7E"
                            background: OreFieldBg { focused: preCmdField.activeFocus }
                        }

                        Text { text: "WRAPPER COMMAND (PREPENDED BEFORE JAVA.EXE)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: wrapCmdField; Layout.fillWidth: true; implicitHeight: 38; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                            placeholderText: "Optional wrapper binary..."; placeholderTextColor: "#656C7E"
                            background: OreFieldBg { focused: wrapCmdField.activeFocus }
                        }

                        Text { text: "POST-EXIT COMMAND (RUNS AFTER MINECRAFT CLOSES)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                        TextField {
                            id: postCmdField; Layout.fillWidth: true; implicitHeight: 38; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                            placeholderText: "Optional post-exit backup or cleanup script..."; placeholderTextColor: "#656C7E"
                            background: OreFieldBg { focused: postCmdField.activeFocus }
                        }
                    }

                    // =========================================================
                    // TAB 6: INSTANCE SETTINGS PROFILES
                    // =========================================================
                    ColumnLayout {
                        visible: modal.currentSection === "profiles"
                        Layout.fillWidth: true
                        spacing: 14

                        // Card 1: Saved Settings Profiles (Instance-Specific Actions)
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: savedProfCol.implicitHeight + 28
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: savedProfCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 14
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "SAVED SETTINGS PROFILES (" + blaze.settingsProfiles.length + ")"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 11
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: "Auto-backup (.blaze-bak)"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                    }
                                }

                                Text {
                                    visible: blaze.settingsProfiles.length === 0
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "No saved profiles yet. Save this instance below to create reusable presets."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Repeater {
                                    model: blaze.settingsProfiles
                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: profItemCol.implicitHeight + 18
                                        color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: modelData.isDefault ? "#161C28" : blaze.themeBgInput
                                            border.color: modelData.isDefault ? blaze.accentBorderMuted : blaze.themeBorderSubtle
                                            border.width: 1
                                        }

                                        ColumnLayout {
                                            id: profItemCol
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                            anchors.margins: 10
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        Text {
                                                            text: modelData.name || "Profile"
                                                            color: blaze.themeTextPrimary
                                                            font.family: blaze.uiFontFamily
                                                            font.pixelSize: 13
                                                            font.weight: Font.Bold
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Rectangle {
                                                            visible: Boolean(modelData.isDefault)
                                                            color: blaze.accentTint
                                                            border.color: blaze.accentBorderMuted
                                                            border.width: 1
                                                            implicitWidth: modDefLbl.implicitWidth + 8
                                                            implicitHeight: 16
                                                            Text {
                                                                id: modDefLbl
                                                                anchors.centerIn: parent
                                                                text: "DEFAULT"
                                                                color: blaze.accentSoft
                                                                font.family: blaze.monoFontFamily
                                                                font.pixelSize: 9
                                                                font.weight: Font.Bold
                                                            }
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: ((modelData.tags && modelData.tags.length > 0) ? modelData.tags.join(" | ") : "Preset") +
                                                              (modelData.sourceInstanceName ? ("  --  " + modelData.sourceInstanceName) : "")
                                                        color: blaze.themeTextMuted
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                TactileButton {
                                                    text: "Apply Here"
                                                    variant: "primary"
                                                    fontSize: 10
                                                    implicitWidth: 104
                                                    implicitHeight: 32
                                                    enabledButton: !blaze.selectedRunning
                                                    onClicked: {
                                                        if (blaze.applySettingsProfileToInstance(modelData.id, blaze.selectedId)) {
                                                            modal.loadFieldsFromBackend()
                                                        }
                                                    }
                                                }

                                                Item {
                                                    implicitWidth: 32
                                                    implicitHeight: 32

                                                    TactileButton {
                                                        id: modProfDotsBtn
                                                        anchors.fill: parent
                                                        text: ""
                                                        iconKind: "dots"
                                                        variant: "ghost"
                                                        implicitHeight: 32
                                                        onClicked: {
                                                            modal.confirmDeleteProfileId = ""
                                                            modProfMenu.open()
                                                        }
                                                    }

                                                    Popup {
                                                        id: modProfMenu
                                                        x: modProfDotsBtn.width - width
                                                        y: modProfDotsBtn.height + 4
                                                        width: 186
                                                        padding: 6
                                                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                                        enter: Transition {
                                                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 100; easing.type: Easing.OutCubic }
                                                        }
                                                        exit: Transition {
                                                            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 75; easing.type: Easing.InQuad }
                                                        }

                                                        background: Rectangle {
                                                            color: blaze.themeBgFrame
                                                            Rectangle {
                                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                                radius: blaze.themeRadiusCard
                                                                color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                                            }
                                                        }

                                                        contentItem: ColumnLayout {
                                                            spacing: 2

                                                            ModalMenuRow {
                                                                label: "Update from Instance"
                                                                onTriggered: {
                                                                    modProfMenu.close()
                                                                    blaze.saveSettingsProfileFromInstance(
                                                                        blaze.selectedId,
                                                                        modelData.name,
                                                                        modelData.description || "",
                                                                        Boolean(modelData.keybinds),
                                                                        Boolean(modelData.controls),
                                                                        Boolean(modelData.video),
                                                                        Boolean(modelData.audio),
                                                                        Boolean(modelData.serversDat),
                                                                        Boolean(modelData.launcherSettings),
                                                                        modelData.id)
                                                                }
                                                            }

                                                            ModalMenuRow {
                                                                label: "Rename"
                                                                onTriggered: {
                                                                    modProfMenu.close()
                                                                    modal.confirmDeleteProfileId = ""
                                                                    modal.editingProfileId = modelData.id
                                                                }
                                                            }

                                                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }

                                                            ModalMenuRow {
                                                                visible: modal.confirmDeleteProfileId !== modelData.id
                                                                label: "Delete"
                                                                dangerItem: true
                                                                onTriggered: modal.confirmDeleteProfileId = modelData.id
                                                            }

                                                            ModalMenuRow {
                                                                visible: modal.confirmDeleteProfileId === modelData.id
                                                                label: "Confirm Delete?"
                                                                dangerItem: true
                                                                onTriggered: {
                                                                    modal.confirmDeleteProfileId = ""
                                                                    modProfMenu.close()
                                                                    blaze.deleteSettingsProfile(modelData.id)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Inline rename row when editing this profile
                                            RowLayout {
                                                visible: modal.editingProfileId === modelData.id
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    id: modRenameField
                                                    Layout.fillWidth: true
                                                    implicitHeight: 32
                                                    text: modelData.name || ""
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    leftPadding: 10
                                                    background: OreFieldBg { focused: modRenameField.activeFocus }
                                                    onAccepted: {
                                                        if (blaze.renameSettingsProfile(modelData.id, text)) {
                                                            modal.editingProfileId = ""
                                                        }
                                                    }
                                                }
                                                TactileButton {
                                                    text: "Save"
                                                    variant: "primary"
                                                    fontSize: 10
                                                    implicitHeight: 32
                                                    implicitWidth: 68
                                                    onClicked: {
                                                        if (blaze.renameSettingsProfile(modelData.id, modRenameField.text)) {
                                                            modal.editingProfileId = ""
                                                        }
                                                    }
                                                }
                                                TactileButton {
                                                    text: "Cancel"
                                                    variant: "ghost"
                                                    fontSize: 10
                                                    implicitHeight: 32
                                                    implicitWidth: 68
                                                    onClicked: modal.editingProfileId = ""
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Card 2: Save Current Instance as Profile
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: saveSyncCol.implicitHeight + 28
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: saveSyncCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 14
                                spacing: 10

                                Text {
                                    text: "SAVE '" + blaze.selectedName.toUpperCase() + "' AS PROFILE"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 11
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Choose which settings categories to include."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 16
                                    rowSpacing: 4

                                    OreCheck { id: modScopeKeybinds; text: "Keybinds (key_*)"; checked: true }
                                    OreCheck { id: modScopeControls; text: "Controls & Mouse Sensitivity"; checked: true }
                                    OreCheck { id: modScopeVideo; text: "Video, FOV & Graphics"; checked: true }
                                    OreCheck { id: modScopeAudio; text: "Audio & Subtitles"; checked: true }
                                    OreCheck { id: modScopeServers; text: "Multiplayer Servers (servers.dat)"; checked: true }
                                    OreCheck { id: modScopeLauncher; text: "RAM, JVM Args & Window Size"; checked: false }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorderSubtle }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TextField {
                                        id: modNewProfileName
                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        leftPadding: 12
                                        placeholderText: "Profile name (e.g. PvP, Ultra Shaders, Low-End FPS)..."
                                        placeholderTextColor: blaze.themeTextDim
                                        background: OreFieldBg { focused: modNewProfileName.activeFocus }
                                        onAccepted: {
                                            if (blaze.saveSettingsProfileFromInstance(
                                                    blaze.selectedId,
                                                    modNewProfileName.text,
                                                    "",
                                                    modScopeKeybinds.checked,
                                                    modScopeControls.checked,
                                                    modScopeVideo.checked,
                                                    modScopeAudio.checked,
                                                    modScopeServers.checked,
                                                    modScopeLauncher.checked)) {
                                                modNewProfileName.text = ""
                                            }
                                        }
                                    }

                                    TactileButton {
                                        text: "Save Profile"
                                        variant: "primary"
                                        fontSize: 11
                                        implicitWidth: 132
                                        implicitHeight: 38
                                        enabledButton: modNewProfileName.text.trim().length > 0
                                        onClicked: {
                                            if (blaze.saveSettingsProfileFromInstance(
                                                    blaze.selectedId,
                                                    modNewProfileName.text,
                                                    "",
                                                    modScopeKeybinds.checked,
                                                    modScopeControls.checked,
                                                    modScopeVideo.checked,
                                                    modScopeAudio.checked,
                                                    modScopeServers.checked,
                                                    modScopeLauncher.checked)) {
                                                modNewProfileName.text = ""
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // TAB 7: PER-INSTANCE SNAPSHOTS & REMOTE GITHUB SYNC
                    ColumnLayout {
                        id: snapshotsSyncTab
                        visible: modal.currentSection === "snapshots"
                        Layout.fillWidth: true
                        spacing: 14

                        property bool syncShowCreateRepo: false

                        Connections {
                            target: blaze
                            function onStateChanged() {
                                if (modal.opened) {
                                    var c = blaze.selectedInstanceConfig || {}
                                    if (!syncOriginInput.activeFocus) {
                                        syncOriginInput.text = c.syncOriginUrl || ""
                                    }
                                    syncAutoCheck.checked = Boolean(c.syncAutoEnabled)
                                }
                            }
                        }

                        Text {
                            text: "Remote Sync (GitHub Origin)"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                        }

                        Text {
                            text: "Sync required server mods and player gameplay configs across friends using a GitHub repository. Personal client mods (Iris, Sodium, shaders) and local settings are never shared or overwritten."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: remoteSyncCol.implicitHeight + 28
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt
                                border.color: Boolean(blaze.selectedInstanceConfig.hasSyncUpdate) ? "#D98314" : blaze.themeBorder
                                border.width: 1
                            }

                            ColumnLayout {
                                id: remoteSyncCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 14
                                spacing: 12

                                // GitHub Account Status / Sign In Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: "GITHUB ACCOUNT (REQUIRED TO UPLOAD OR USE PRIVATE REPOS)"
                                            color: blaze.themeTextMuted
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 9
                                        }
                                        Text {
                                            text: blaze.githubSignedIn
                                                  ? ("Signed in as @" + blaze.githubUsername)
                                                  : "Not signed in (players can still sync public origins without signing in)"
                                            color: blaze.githubSignedIn ? "#6CF5A8" : blaze.themeTextDim
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        visible: !blaze.githubSignedIn && !blaze.githubAuthBusy
                                        text: "Sign in with GitHub"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: blaze.startGithubDeviceLogin()
                                    }
                                    TactileButton {
                                        visible: blaze.githubAuthBusy
                                        text: "Cancel Login"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: blaze.cancelGithubDeviceLogin()
                                    }
                                    TactileButton {
                                        visible: blaze.githubSignedIn
                                        text: "Sign Out"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: blaze.signOutGithub()
                                    }
                                }

                                // Device Flow Code Box (shown while waiting for GitHub browser authorization)
                                Rectangle {
                                    visible: blaze.githubAuthBusy || blaze.githubAuthError.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: ghCodeCol.implicitHeight + 20
                                    radius: blaze.themeRadiusSmall
                                    color: blaze.githubAuthError.length > 0 ? "#2A1418" : blaze.themeBgInput
                                    border.color: blaze.githubAuthError.length > 0 ? "#C62D39" : blaze.accentBright
                                    border.width: 1

                                    ColumnLayout {
                                        id: ghCodeCol
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                        anchors.margins: 10
                                        spacing: 8

                                        Text {
                                            visible: blaze.githubAuthError.length > 0
                                            text: blaze.githubAuthError
                                            color: "#FF9AA2"
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }

                                        RowLayout {
                                            visible: blaze.githubAuthBusy
                                            Layout.fillWidth: true
                                            spacing: 10
                                            Text {
                                                text: blaze.githubUserCode.length > 0 ? blaze.githubUserCode : "Loading..."
                                                color: blaze.accentSoft
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 18
                                                font.weight: Font.Bold
                                                font.letterSpacing: 2
                                            }
                                            Item { Layout.fillWidth: true }
                                            TactileButton {
                                                visible: blaze.githubUserCode.length > 0
                                                text: "Copy Code"
                                                variant: "ghost"
                                                fontSize: 10
                                                implicitHeight: 30
                                                onClicked: blaze.copyToClipboard(blaze.githubUserCode)
                                            }
                                            TactileButton {
                                                visible: blaze.githubVerificationUrl.length > 0
                                                text: "Open GitHub"
                                                variant: "primary"
                                                fontSize: 10
                                                implicitHeight: 30
                                                onClicked: blaze.openUrl(blaze.githubVerificationUrl)
                                            }
                                        }

                                        Text {
                                            visible: blaze.githubAuthBusy && blaze.githubAuthStatus.length > 0
                                            text: blaze.githubAuthStatus
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                // Origin Repository URL Row
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "SYNC ORIGIN REPOSITORY (GITHUB URL OR OWNER/REPO)"
                                            color: blaze.themeTextMuted
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 9
                                            Layout.fillWidth: true
                                        }
                                        TactileButton {
                                            visible: blaze.githubSignedIn && !Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                            text: snapshotsSyncTab.syncShowCreateRepo ? "Hide New Repo" : "+ Create New Repo"
                                            variant: "link"
                                            fontSize: 10
                                            onClicked: snapshotsSyncTab.syncShowCreateRepo = !snapshotsSyncTab.syncShowCreateRepo
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TextField {
                                            id: syncOriginInput
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            readOnly: Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                            placeholderText: "https://github.com/username/my-smp-sync"
                                            placeholderTextColor: blaze.themeTextDim
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            leftPadding: 10
                                            background: OreFieldBg { focused: syncOriginInput.activeFocus && !syncOriginInput.readOnly }
                                        }

                                        TactileButton {
                                            visible: !Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                            text: "Set Origin"
                                            variant: "primary"
                                            fontSize: 10
                                            implicitHeight: 36
                                            enabledButton: !blaze.syncBusy && syncOriginInput.text.trim().length > 0
                                            onClicked: blaze.setSelectedInstanceSyncOrigin(syncOriginInput.text, syncAutoCheck.checked)
                                        }

                                        TactileButton {
                                            visible: Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                            text: "Disconnect"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 36
                                            enabledButton: !blaze.syncBusy
                                            onClicked: blaze.disconnectSelectedInstanceSyncOrigin()
                                        }
                                    }

                                    // Inline Create New Repository panel (Admin helper)
                                    Rectangle {
                                        visible: blaze.githubSignedIn && !Boolean(blaze.selectedInstanceConfig.syncOriginUrl) && snapshotsSyncTab.syncShowCreateRepo
                                        Layout.fillWidth: true
                                        implicitHeight: createRepoRow.implicitHeight + 16
                                        radius: blaze.themeRadiusSmall
                                        color: blaze.themeBgInput
                                        border.color: blaze.themeBorder
                                        border.width: 1

                                        RowLayout {
                                            id: createRepoRow
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: 8
                                            spacing: 8

                                            TextField {
                                                id: syncNewRepoNameField
                                                Layout.fillWidth: true
                                                implicitHeight: 32
                                                placeholderText: "new-repo-name"
                                                placeholderTextColor: blaze.themeTextDim
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                leftPadding: 10
                                                background: OreFieldBg { focused: syncNewRepoNameField.activeFocus }
                                            }

                                            OreCheck {
                                                id: syncNewRepoPrivateCheck
                                                text: "Private"
                                                checked: false
                                            }

                                            TactileButton {
                                                text: "Create & Set Origin"
                                                variant: "emerald"
                                                fontSize: 10
                                                implicitHeight: 32
                                                enabledButton: !blaze.syncBusy && syncNewRepoNameField.text.trim().length > 0
                                                onClicked: {
                                                    blaze.createGithubSyncRepoAndSetOrigin(syncNewRepoNameField.text, syncNewRepoPrivateCheck.checked)
                                                    snapshotsSyncTab.syncShowCreateRepo = false
                                                }
                                            }
                                        }
                                    }
                                }

                                // Auto-Sync Toggle
                                OreCheck {
                                    id: syncAutoCheck
                                    text: "Auto-Sync whenever a new update is available (" +
                                          (blaze.selectedInstanceConfig.syncMode === "full" ? "Full Instance" : "Server-Required Only") + ")"
                                    checked: Boolean(blaze.selectedInstanceConfig.syncAutoEnabled)
                                    onClicked: blaze.setSelectedInstanceSyncAuto(checked)
                                }

                                // Action Buttons when Origin is Connected (Upload hidden for imported / non-owner instances)
                                RowLayout {
                                    visible: Boolean(blaze.selectedInstanceConfig.syncOriginUrl)
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TactileButton {
                                        visible: blaze.selectedCanUploadToOrigin
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: "Upload to Origin..."
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 34
                                        enabledButton: !blaze.syncBusy && blaze.selectedCanUploadToOrigin && blaze.selectedHasLocalSyncChanges
                                        onClicked: publishSyncModal.openForSelected()
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: Boolean(blaze.selectedInstanceConfig.hasSyncUpdate)
                                              ? "Sync Update Now"
                                              : "Sync from Origin"
                                        variant: Boolean(blaze.selectedInstanceConfig.hasSyncUpdate) ? "emerald" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 34
                                        enabledButton: !blaze.syncBusy && !blaze.selectedRunning
                                        onClicked: pullSyncModal.openForSelected()
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        text: "Check Updates"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 34
                                        enabledButton: !blaze.syncBusy
                                        onClicked: blaze.checkAllSyncOriginUpdates()
                                    }
                                }

                                Text {
                                    visible: blaze.syncBusy && blaze.syncStatus.length > 0
                                    text: blaze.syncStatus
                                    color: blaze.accentSoft
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: blaze.syncError.length > 0
                                    text: blaze.syncError
                                    color: "#FF8A94"
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                        Text {
                            text: "Instance Snapshot Settings"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 13
                        }

                        Text {
                            text: "Override global snapshot rules for this instance. Currently storing " +
                                  blaze.instanceSnapshotsCount + " snapshot" + (blaze.instanceSnapshotsCount === 1 ? "" : "s") +
                                  (blaze.instanceSnapshotsStorageLabel.length > 0 ? (" (" + blaze.instanceSnapshotsStorageLabel + ")") : "") + "."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: instSnapCardCol.implicitHeight + 28
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt
                                border.color: blaze.themeBorder
                                border.width: 1
                            }

                            ColumnLayout {
                                id: instSnapCardCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 14
                                spacing: 14

                                // Auto-snapshot override
                                OreComboBox {
                                    id: snapAutoCombo
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    label: "AUTO-SNAPSHOT BEFORE UPDATES"
                                    readonly property var keys: ["inherit", "always", "never"]
                                    readonly property var labels: ["Inherit Global", "Always Enable", "Disable for Instance"]
                                    model: labels
                                    currentIndex: Math.max(0, keys.indexOf(modal.editSnapAutoMode))
                                    displayValue: labels[Math.max(0, keys.indexOf(modal.editSnapAutoMode))]
                                    onActivated: function(idx) {
                                        if (idx >= 0 && idx < keys.length) modal.editSnapAutoMode = keys[idx]
                                    }
                                }

                                // JAR Backup override
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    OreComboBox {
                                        id: snapJarsCombo
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        label: "BACKUP MOD JARS FOR FULL ROLLBACK"
                                        readonly property var keys: ["inherit", "always", "never"]
                                        readonly property var labels: ["Inherit Global", "Always Back Up JARs", "Configs Only"]
                                        model: labels
                                        currentIndex: Math.max(0, keys.indexOf(modal.editSnapBackupJarsMode))
                                        displayValue: labels[Math.max(0, keys.indexOf(modal.editSnapBackupJarsMode))]
                                        onActivated: function(idx) {
                                            if (idx >= 0 && idx < keys.length) modal.editSnapBackupJarsMode = keys[idx]
                                        }
                                    }
                                    Text {
                                        text: "Disabling saves disk space while still snapshotting all configs & scripts."
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                // Auto-snapshot retention override
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    OreComboBox {
                                        id: snapMaxAutoCombo
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        label: "MAX AUTO-SNAPSHOTS KEPT"
                                        readonly property var vals: [0, 5, 10, 15, 25, 50]
                                        readonly property var labels: ["Inherit Global", "5", "10", "15", "25", "50"]
                                        model: labels
                                        currentIndex: Math.max(0, vals.indexOf(modal.editSnapMaxAutoOverride))
                                        displayValue: labels[Math.max(0, vals.indexOf(modal.editSnapMaxAutoOverride))]
                                        onActivated: function(idx) {
                                            if (idx >= 0 && idx < vals.length) modal.editSnapMaxAutoOverride = vals[idx]
                                        }
                                    }
                                    Text {
                                        text: "Manual snapshots are never auto-deleted."
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                // Per-instance ignore rules
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        text: "SNAPSHOT IGNORE LIST"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }
                                    Text {
                                        text: "Exclude extra files/folders from this instance's snapshots or override the global ignore list."
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                    RowLayout {
                                        spacing: 8
                                        TactileButton {
                                            text: "Inherit Global"
                                            variant: modal.editSnapIgnoreMode === "inherit" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: modal.switchSnapIgnoreMode("inherit")
                                        }
                                        TactileButton {
                                            text: "Add to Global"
                                            variant: modal.editSnapIgnoreMode === "extend" ? "emerald" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: modal.switchSnapIgnoreMode("extend")
                                        }
                                        TactileButton {
                                            text: "Custom Override"
                                            variant: modal.editSnapIgnoreMode === "custom" ? "amber" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: modal.switchSnapIgnoreMode("custom")
                                        }
                                    }

                                    Rectangle {
                                        visible: modal.editSnapIgnoreMode !== "inherit"
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 140
                                        color: blaze.themeBgFrame
                                        radius: blaze.themeRadiusControl
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusControl
                                            color: blaze.themeBgInput
                                            border.color: instSnapIgnoreEdit.activeFocus ? blaze.accentBright : blaze.themeBorder
                                            border.width: 1
                                            clip: true

                                            Flickable {
                                                id: instIgnoreFlick
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                contentWidth: width
                                                contentHeight: instSnapIgnoreEdit.implicitHeight
                                                clip: true
                                                boundsBehavior: Flickable.StopAtBounds
                                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                                TextArea {
                                                    id: instSnapIgnoreEdit
                                                    width: instIgnoreFlick.width - 10
                                                    height: Math.max(instIgnoreFlick.height, implicitHeight)
                                                    placeholderText: "# One .gitignore pattern per line, e.g.\nconfig/my_local_mod/**\n!config/my_local_mod/keep.json"
                                                    placeholderTextColor: blaze.themeTextDim
                                                    color: blaze.themeTextPrimary
                                                    selectionColor: blaze.accentColor
                                                    selectedTextColor: "#FFFFFF"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    wrapMode: TextEdit.NoWrap
                                                    background: null
                                                    padding: 4
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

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
                text: modal.revertingToVanilla ? "Revert & Delete Mods" : "Save Changes"
                variant: modal.revertingToVanilla ? "danger" : "primary"
                fontSize: 12
                implicitWidth: modal.revertingToVanilla ? 216 : 168
                implicitHeight: 40
                onClicked: {
                    if (modal.revertingToVanilla) {
                        revertConfirmPopup.open()
                    } else {
                        modal.saveAllFields(false)
                        modal.close()
                    }
                }
            }
        }
        }
    }

    // =========================================================================
    // PUBLISH TO GITHUB ORIGIN REVIEW MODAL (Smart Mod & Gameplay Config Filter)
    // =========================================================================
    Popup {
        id: publishSyncModal
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: 720
        height: Math.min(680, Overlay.overlay ? Overlay.overlay.height - 50 : 660)
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string activeReviewTab: "mods" // "mods" | "configs"
        property var modCheckedMap: ({})
        property var cfgCheckedMap: ({})
        property int includedModCount: 0
        property int includedCfgCount: 0

        function rebuildSelectionMaps() {
            var mm = {}, mc = 0
            var mlist = blaze.syncModCandidates || []
            for (var i = 0; i < mlist.length; ++i) {
                var inc = Boolean(mlist[i].include)
                mm[mlist[i].fileName] = inc
                if (inc) mc++
            }
            modCheckedMap = mm
            includedModCount = mc

            var cm = {}, cc = 0
            var clist = blaze.syncConfigCandidates || []
            for (var j = 0; j < clist.length; ++j) {
                var cinc = Boolean(clist[j].include)
                cm[clist[j].relPath] = cinc
                if (cinc) cc++
            }
            cfgCheckedMap = cm
            includedCfgCount = cc
        }

        function toggleMod(fname) {
            var m = Object.assign({}, modCheckedMap)
            m[fname] = !Boolean(m[fname])
            modCheckedMap = m
            var mc = 0, mlist = blaze.syncModCandidates || []
            for (var i = 0; i < mlist.length; ++i) { if (Boolean(modCheckedMap[mlist[i].fileName])) mc++ }
            includedModCount = mc
        }

        function toggleCfg(relPath) {
            var m = Object.assign({}, cfgCheckedMap)
            m[relPath] = !Boolean(m[relPath])
            cfgCheckedMap = m
            var cc = 0, clist = blaze.syncConfigCandidates || []
            for (var i = 0; i < clist.length; ++i) { if (Boolean(cfgCheckedMap[clist[i].relPath])) cc++ }
            includedCfgCount = cc
        }

        function openForSelected() {
            activeReviewTab = "mods"
            syncCommitMsgField.text = ""
            modCheckedMap = ({})
            cfgCheckedMap = ({})
            includedModCount = 0
            includedCfgCount = 0
            blaze.analyzeSelectedInstanceForSync()
            open()
        }

        Connections {
            target: blaze
            function onGithubSyncChanged() {
                if (publishSyncModal.opened && !blaze.syncAnalyzeBusy) {
                    publishSyncModal.rebuildSelectionMaps()
                }
            }
        }

        Overlay.modal: Rectangle { color: "#CC050608" }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Upload Instance Update to GitHub"
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 15
                    }
                    Text {
                        text: "Pushes all selected mods, resource packs, shaders, and configs. Friends can choose Server-Required Only or Full Instance when syncing."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
                TactileButton { text: ""; iconKind: "close"; variant: "ghost"; implicitWidth: 34; implicitHeight: 34; onClicked: publishSyncModal.close() }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    text: "Mods (" + publishSyncModal.includedModCount + " / " + (blaze.syncModCandidates ? blaze.syncModCandidates.length : 0) + ")"
                    variant: publishSyncModal.activeReviewTab === "mods" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: publishSyncModal.activeReviewTab = "mods"
                }
                TactileButton {
                    text: "Configs (" + publishSyncModal.includedCfgCount + " / " + (blaze.syncConfigCandidates ? blaze.syncConfigCandidates.length : 0) + ")"
                    variant: publishSyncModal.activeReviewTab === "configs" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: publishSyncModal.activeReviewTab = "configs"
                }
                Item { Layout.fillWidth: true }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: "#0C0F16"
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                RowLayout {
                    visible: blaze.syncAnalyzeBusy
                    anchors.centerIn: parent
                    spacing: 10
                    BlazeSpinner { size: 24; running: blaze.syncAnalyzeBusy }
                    Text {
                        text: "Scanning mods & filtering gameplay configs..."
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }

                // Mods review list
                ListView {
                    visible: !blaze.syncAnalyzeBusy && publishSyncModal.activeReviewTab === "mods"
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 4
                    model: blaze.syncModCandidates
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: modCandRow
                        width: ListView.view ? ListView.view.width - 8 : 600
                        height: 44
                        radius: 4
                        readonly property bool isChk: Boolean(publishSyncModal.modCheckedMap[modelData.fileName])
                        readonly property bool canPick: Boolean(modelData.downloadable)
                        color: isChk ? "#131C1A" : "#12151E"
                        border.color: isChk ? "#245C40" : blaze.themeBorderSubtle
                        border.width: 1
                        opacity: canPick ? 1.0 : 0.6

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                            Rectangle {
                                width: 16; height: 16; radius: 3
                                color: modCandRow.isChk ? blaze.accentColor : blaze.themeBgInput
                                border.color: modCandRow.isChk ? blaze.accentBright : blaze.themeBorderStrong; border.width: 1
                                Text { anchors.centerIn: parent; visible: modCandRow.isChk; text: "\u2713"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: modelData.displayName || modelData.fileName; color: modCandRow.isChk ? blaze.themeTextPrimary : blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: modelData.reason || ""; color: blaze.themeTextDim; font.family: blaze.monoFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            Rectangle {
                                implicitWidth: mCatTxt.implicitWidth + 10; implicitHeight: 18; radius: 3
                                color: modelData.category === "gameplay" ? "#14291E" : (modelData.category === "client_only" ? "#302312" : "#182236")
                                border.color: modelData.category === "gameplay" ? "#2D8053" : (modelData.category === "client_only" ? "#B87A2A" : "#3E63A8")
                                border.width: 1
                                Text {
                                    id: mCatTxt; anchors.centerIn: parent
                                    text: modelData.category === "gameplay" ? "SERVER-REQUIRED" : (modelData.category === "client_only" ? "CLIENT-ONLY" : (modelData.category === "server_only" ? "SERVER-ONLY" : "LOCAL"))
                                    color: modelData.category === "gameplay" ? "#6CF5A8" : (modelData.category === "client_only" ? "#FFCA63" : "#89B4FF")
                                    font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: modCandRow.canPick
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: publishSyncModal.toggleMod(modelData.fileName)
                        }
                    }
                }

                // Configs review list
                ListView {
                    visible: !blaze.syncAnalyzeBusy && publishSyncModal.activeReviewTab === "configs"
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 4
                    model: blaze.syncConfigCandidates
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: cfgCandRow
                        width: ListView.view ? ListView.view.width - 8 : 600
                        height: 44
                        radius: 4
                        readonly property bool isChk: Boolean(publishSyncModal.cfgCheckedMap[modelData.relPath])
                        color: isChk ? "#131C1A" : "#12151E"
                        border.color: isChk ? "#245C40" : blaze.themeBorderSubtle
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                            Rectangle {
                                width: 16; height: 16; radius: 3
                                color: cfgCandRow.isChk ? blaze.accentColor : blaze.themeBgInput
                                border.color: cfgCandRow.isChk ? blaze.accentBright : blaze.themeBorderStrong; border.width: 1
                                Text { anchors.centerIn: parent; visible: cfgCandRow.isChk; text: "\u2713"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: modelData.relPath; color: cfgCandRow.isChk ? blaze.themeTextPrimary : blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: (modelData.reason || "") + (modelData.sizeLabel ? ("  |  " + modelData.sizeLabel) : ""); color: blaze.themeTextDim; font.family: blaze.monoFontFamily; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            Rectangle {
                                implicitWidth: cCatTxt.implicitWidth + 10; implicitHeight: 18; radius: 3
                                color: modelData.category === "gameplay" ? "#14291E" : (modelData.category === "client" ? "#182236" : "#302312")
                                border.color: modelData.category === "gameplay" ? "#2D8053" : (modelData.category === "client" ? "#3E63A8" : "#B87A2A")
                                border.width: 1
                                Text {
                                    id: cCatTxt; anchors.centerIn: parent
                                    text: modelData.category === "gameplay" ? "GAMEPLAY" : (modelData.category === "client" ? "CLIENT / VISUAL" : "WORLD-ONLY")
                                    color: modelData.category === "gameplay" ? "#6CF5A8" : (modelData.category === "client" ? "#89B4FF" : "#FFCA63")
                                    font.family: blaze.pixelFontFamily; font.pixelSize: 8
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: publishSyncModal.toggleCfg(modelData.relPath)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                TextField {
                    id: syncCommitMsgField
                    Layout.fillWidth: true
                    implicitHeight: 38
                    placeholderText: "Update message (e.g. Added Create & updated recipes)..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    leftPadding: 10
                    background: OreFieldBg { focused: syncCommitMsgField.activeFocus }
                }

                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: publishSyncModal.close()
                }

                TactileButton {
                    text: "Push Update to GitHub"
                    variant: "emerald"
                    fontSize: 11
                    implicitWidth: 204
                    implicitHeight: 38
                    enabledButton: !blaze.syncAnalyzeBusy && !blaze.syncBusy
                    onClicked: {
                        var modsOut = []
                        var mlist = blaze.syncModCandidates || []
                        for (var i = 0; i < mlist.length; ++i) {
                            if (Boolean(publishSyncModal.modCheckedMap[mlist[i].fileName])) {
                                modsOut.push(mlist[i].fileName)
                            }
                        }
                        var cfgsOut = []
                        var clist = blaze.syncConfigCandidates || []
                        for (var j = 0; j < clist.length; ++j) {
                            if (Boolean(publishSyncModal.cfgCheckedMap[clist[j].relPath])) {
                                cfgsOut.push(clist[j].relPath)
                            }
                        }
                        blaze.pushSelectedInstanceToOrigin(syncCommitMsgField.text, modsOut, cfgsOut, true)
                        publishSyncModal.close()
                    }
                }
            }
        }
        }
    }

    // =========================================================================
    // SYNC FROM ORIGIN REVIEW MODAL (Safe Mods/Packs + Selective Config Overrides)
    // =========================================================================
    Popup {
        id: pullSyncModal
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: 680
        height: Math.min(640, Overlay.overlay ? Overlay.overlay.height - 50 : 620)
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property string selectedSyncMode: "server" // "server" | "full"
        property var overrideCfgMap: ({})
        property int selectedOverrideCount: 0

        function resetSelection() {
            overrideCfgMap = ({})
            selectedOverrideCount = 0
        }

        function switchSyncMode(mode) {
            if (selectedSyncMode === mode && !blaze.syncPullPreviewBusy) return
            selectedSyncMode = mode
            resetSelection()
            blaze.previewSelectedInstancePull(mode)
        }

        function toggleOverride(relPath) {
            var m = Object.assign({}, overrideCfgMap)
            m[relPath] = !Boolean(m[relPath])
            overrideCfgMap = m
            var cnt = 0
            var list = (blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs) ? blaze.syncPullPreview.changedConfigs : []
            for (var i = 0; i < list.length; ++i) {
                if (Boolean(overrideCfgMap[list[i].relPath])) cnt++
            }
            selectedOverrideCount = cnt
        }

        function setAllOverrides(val) {
            var m = {}
            var cnt = 0
            var list = (blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs) ? blaze.syncPullPreview.changedConfigs : []
            for (var i = 0; i < list.length; ++i) {
                m[list[i].relPath] = val
                if (val) cnt++
            }
            overrideCfgMap = m
            selectedOverrideCount = cnt
        }

        function openForSelected() {
            selectedSyncMode = (blaze.selectedInstanceConfig && blaze.selectedInstanceConfig.syncMode === "full") ? "full" : "server"
            resetSelection()
            blaze.previewSelectedInstancePull(selectedSyncMode)
            open()
        }

        Overlay.modal: Rectangle { color: "#CC050608" }

        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            text: "SYNC UPDATE FROM GITHUB ORIGIN"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 14
                        }
                        Text {
                            text: "New mods, resource packs, and shaders sync automatically. Your local configs stay untouched unless you check them below."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                    TactileButton {
                        text: ""
                        iconKind: "close"
                        variant: "ghost"
                        implicitWidth: 34
                        implicitHeight: 34
                        onClicked: pullSyncModal.close()
                    }
                }

                // 2-Option Sync Mode Selector (Saved per instance for Auto-Sync too)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        id: serverModeCard
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 58
                        radius: 5
                        readonly property bool isActive: pullSyncModal.selectedSyncMode === "server"
                        color: isActive ? "#14291E" : "#12151E"
                        border.color: isActive ? "#2D8053" : blaze.themeBorder
                        border.width: isActive ? 2 : 1

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text {
                                text: "SERVER-REQUIRED ONLY"
                                color: serverModeCard.isActive ? "#6CF5A8" : blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }
                            Text {
                                text: "Only required server mods. Keeps your client mods, packs & configs."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !blaze.syncPullPreviewBusy
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pullSyncModal.switchSyncMode("server")
                        }
                    }

                    Rectangle {
                        id: fullModeCard
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 58
                        radius: 5
                        readonly property bool isActive: pullSyncModal.selectedSyncMode === "full"
                        color: isActive ? "#14291E" : "#12151E"
                        border.color: isActive ? "#2D8053" : blaze.themeBorder
                        border.width: isActive ? 2 : 1

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text {
                                text: "FULL INSTANCE"
                                color: fullModeCard.isActive ? "#6CF5A8" : blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }
                            Text {
                                text: "All mods, resource packs & shaders. Local configs stay safe unless checked."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !blaze.syncPullPreviewBusy
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pullSyncModal.switchSyncMode("full")
                        }
                    }
                }

                // Incoming changes summary box
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: pullSummaryCol.implicitHeight + 20
                    radius: 5
                    color: "#0C0F16"
                    border.color: blaze.themeBorder
                    border.width: 1

                    ColumnLayout {
                        id: pullSummaryCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        Text {
                            visible: blaze.syncPullPreviewBusy
                            text: "Checking GitHub origin for new mods, packs, and config changes..."
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                        }

                        Text {
                            visible: !blaze.syncPullPreviewBusy && blaze.syncPullPreviewError.length > 0
                            text: blaze.syncPullPreviewError
                            color: "#FF8A94"
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        ColumnLayout {
                            visible: !blaze.syncPullPreviewBusy && blaze.syncPullPreviewError.length === 0
                            Layout.fillWidth: true
                            spacing: 6

                            RowLayout {
                                id: pullCountsRow
                                Layout.fillWidth: true
                                spacing: 8
                                readonly property int mAdd: Number((blaze.syncPullPreview && blaze.syncPullPreview.modsToAdd) || 0)
                                readonly property int mRem: Number((blaze.syncPullPreview && blaze.syncPullPreview.modsToRemove) || 0)
                                readonly property int rpAdd: Number((blaze.syncPullPreview && blaze.syncPullPreview.resourcepacksToAdd) || 0)
                                readonly property int spAdd: Number((blaze.syncPullPreview && blaze.syncPullPreview.shaderpacksToAdd) || 0)

                                Rectangle {
                                    implicitWidth: mAddTxt.implicitWidth + 14; implicitHeight: 24; radius: 4
                                    color: pullCountsRow.mAdd > 0 ? "#14291E" : blaze.themeBgInput
                                    border.color: pullCountsRow.mAdd > 0 ? "#2D8053" : blaze.themeBorderSubtle; border.width: 1
                                    Text { id: mAddTxt; anchors.centerIn: parent; text: "+" + pullCountsRow.mAdd + " Mods"; color: pullCountsRow.mAdd > 0 ? "#6CF5A8" : blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                                }
                                Rectangle {
                                    visible: pullCountsRow.mRem > 0
                                    implicitWidth: mRemTxt.implicitWidth + 14; implicitHeight: 24; radius: 4
                                    color: "#2E1519"; border.color: "#8A333D"; border.width: 1
                                    Text { id: mRemTxt; anchors.centerIn: parent; text: "-" + pullCountsRow.mRem + " Removed"; color: "#FF8A94"; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                                }
                                Rectangle {
                                    visible: pullSyncModal.selectedSyncMode === "full"
                                    implicitWidth: rpAddTxt.implicitWidth + 14; implicitHeight: 24; radius: 4
                                    color: pullCountsRow.rpAdd > 0 ? "#14291E" : blaze.themeBgInput
                                    border.color: pullCountsRow.rpAdd > 0 ? "#2D8053" : blaze.themeBorderSubtle; border.width: 1
                                    Text { id: rpAddTxt; anchors.centerIn: parent; text: "+" + pullCountsRow.rpAdd + " Resource Packs"; color: pullCountsRow.rpAdd > 0 ? "#6CF5A8" : blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                                }
                                Rectangle {
                                    visible: pullSyncModal.selectedSyncMode === "full"
                                    implicitWidth: spAddTxt.implicitWidth + 14; implicitHeight: 24; radius: 4
                                    color: pullCountsRow.spAdd > 0 ? "#14291E" : blaze.themeBgInput
                                    border.color: pullCountsRow.spAdd > 0 ? "#2D8053" : blaze.themeBorderSubtle; border.width: 1
                                    Text { id: spAddTxt; anchors.centerIn: parent; text: "+" + pullCountsRow.spAdd + " Shaders"; color: pullCountsRow.spAdd > 0 ? "#6CF5A8" : blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                                }
                                Item { Layout.fillWidth: true }
                            }

                            Text {
                                visible: Boolean(blaze.syncPullPreview && blaze.syncPullPreview.commitMessage)
                                text: "Admin note: " + ((blaze.syncPullPreview && blaze.syncPullPreview.commitMessage) || "")
                                color: blaze.themeTextSecondary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // Selective Config Overrides Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    readonly property int totalCfgs: (blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs)
                                                         ? blaze.syncPullPreview.changedConfigs.length : 0

                    Text {
                        text: "OPTIONAL ADMIN CONFIG OVERRIDES (" + pullSyncModal.selectedOverrideCount + " / " + parent.totalCfgs + " SELECTED)"
                        color: blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                        Layout.fillWidth: true
                    }

                    TactileButton {
                        visible: parent.totalCfgs > 0
                        text: "Keep All Local"
                        variant: "ghost"
                        fontSize: 9
                        implicitHeight: 26
                        onClicked: pullSyncModal.setAllOverrides(false)
                    }

                    TactileButton {
                        visible: parent.totalCfgs > 0
                        text: "Select All"
                        variant: "ghost"
                        fontSize: 9
                        implicitHeight: 26
                        onClicked: pullSyncModal.setAllOverrides(true)
                    }
                }

                // Differing Configs List
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 5
                    color: "#0C0F16"
                    border.color: blaze.themeBorder
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        visible: !blaze.syncPullPreviewBusy && blaze.syncPullPreviewError.length === 0 &&
                                 (!blaze.syncPullPreview || !blaze.syncPullPreview.changedConfigs || blaze.syncPullPreview.changedConfigs.length === 0)
                        text: "All admin configs already match your local files."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }

                    ListView {
                        visible: !blaze.syncPullPreviewBusy && blaze.syncPullPreviewError.length === 0 &&
                                 Boolean(blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs && blaze.syncPullPreview.changedConfigs.length > 0)
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true
                        spacing: 4
                        model: (blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs) ? blaze.syncPullPreview.changedConfigs : []
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            id: pullCfgRow
                            width: ListView.view ? ListView.view.width - 8 : 580
                            height: 44
                            radius: 4
                            readonly property bool isSel: Boolean(pullSyncModal.overrideCfgMap[modelData.relPath])
                            readonly property bool exLoc: Boolean(modelData.existsLocally)
                            color: isSel ? "#261B12" : "#12151E"
                            border.color: isSel ? "#C97D2E" : blaze.themeBorderSubtle
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Rectangle {
                                    width: 16; height: 16; radius: 3
                                    color: pullCfgRow.isSel ? blaze.accentColor : blaze.themeBgInput
                                    border.color: pullCfgRow.isSel ? blaze.accentBright : blaze.themeBorderStrong
                                    border.width: 1
                                    Text { anchors.centerIn: parent; visible: pullCfgRow.isSel; text: "\u2713"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.Bold }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: modelData.relPath
                                        color: pullCfgRow.isSel ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: pullCfgRow.exLoc
                                              ? (pullCfgRow.isSel ? "Will replace your local config with admin's version" : "Existing local config — kept untouched unless checked")
                                              : (pullCfgRow.isSel ? "Will copy this new config from admin" : "New config from admin — skipped unless checked")
                                        color: pullCfgRow.isSel ? "#FFCA63" : blaze.themeTextDim
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Rectangle {
                                    implicitWidth: pullTagTxt.implicitWidth + 10
                                    implicitHeight: 18
                                    radius: 3
                                    color: pullCfgRow.isSel ? "#3A2210" : (pullCfgRow.exLoc ? "#14291E" : "#1B2233")
                                    border.color: pullCfgRow.isSel ? "#D98A36" : (pullCfgRow.exLoc ? "#2D8053" : "#3A496B")
                                    border.width: 1
                                    Text {
                                        id: pullTagTxt
                                        anchors.centerIn: parent
                                        text: pullCfgRow.isSel ? (pullCfgRow.exLoc ? "OVERRIDE" : "COPY") : (pullCfgRow.exLoc ? "KEEP LOCAL" : "SKIP")
                                        color: pullCfgRow.isSel ? "#FFCA63" : (pullCfgRow.exLoc ? "#6CF5A8" : "#9BB2E0")
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 8
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pullSyncModal.toggleOverride(modelData.relPath)
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Item { Layout.fillWidth: true }

                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: pullSyncModal.close()
                    }

                    TactileButton {
                        text: pullSyncModal.selectedOverrideCount > 0
                              ? ("Apply Update (" + pullSyncModal.selectedOverrideCount + " Configs)")
                              : "Apply Update (Keep Local Configs)"
                        variant: "emerald"
                        fontSize: 11
                        implicitHeight: 38
                        enabledButton: !blaze.syncPullPreviewBusy && !blaze.syncBusy && blaze.syncPullPreviewError.length === 0
                        onClicked: {
                            var overrides = []
                            var list = (blaze.syncPullPreview && blaze.syncPullPreview.changedConfigs) ? blaze.syncPullPreview.changedConfigs : []
                            for (var i = 0; i < list.length; ++i) {
                                if (Boolean(pullSyncModal.overrideCfgMap[list[i].relPath])) {
                                    overrides.push(list[i].relPath)
                                }
                            }
                            blaze.pullInstanceFromOriginWithConfigs(blaze.selectedId, overrides, pullSyncModal.selectedSyncMode)
                            pullSyncModal.close()
                        }
                    }
                }
            }
        }
    }
}
