import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 640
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

    property string selectedLoaderOpt: "Vanilla"
    property string selectedLoaderVersionOpt: ""
    property string selectedGroupOpt: "Vanilla"
    property bool userChangedGroup: false
    property bool creatingGroupInline: false
    property string createMode: "custom"
    property string packPlatform: "modrinth"
    property string selectedExternalLauncherId: ""
    property bool importCopySaves: true
    property bool importCopyScreenshots: true
    property bool ghUseFullManifest: true
    property bool ghAutoSync: true

    function syncGroupCombo() {
        var idx = blaze.instanceGroupNames.indexOf(selectedGroupOpt)
        if (idx >= 0) groupCombo.currentIndex = idx
    }

    function refreshLoaderVersions() {
        if (!modal.opened || modal.createMode !== "custom") return
        selectedLoaderVersionOpt = ""
        if (selectedLoaderOpt === "Vanilla") {
            blaze.fetchLoaderVersions("Vanilla", "")
            return
        }
        var mcVer = versionCombo.currentText || ""
        if (mcVer.length > 0) {
            blaze.fetchLoaderVersions(selectedLoaderOpt, mcVer)
        }
    }

    Connections {
        target: blaze
        function onLoaderVersionsChanged() {
            if (!modal.opened) return
            var list = blaze.availableLoaderVersions
            if (list && list.length > 0) {
                modal.selectedLoaderVersionOpt = list[0]
                loaderVerCombo.currentIndex = 0
            } else {
                modal.selectedLoaderVersionOpt = ""
            }
        }
        function onExternalImportChanged() {
            if (!modal.opened) return
            if (modal.selectedExternalLauncherId.length === 0 && blaze.detectedLaunchers.length > 0) {
                modal.selectedExternalLauncherId = blaze.detectedLaunchers[0].id
            }
        }
        function onGithubSyncChanged() {
            if (!modal.opened) return
            var pv = blaze.githubImportPreview || ({})
            if (pv.originUrl && pv.originUrl.length > 0) {
                ghImportNameField.text = pv.instanceName || "Shared Instance"
                modal.ghUseFullManifest = Boolean(pv.hasFullManifest)
            }
        }
    }

    onSelectedLoaderOptChanged: {
        if (!userChangedGroup) {
            selectedGroupOpt = (selectedLoaderOpt === "Vanilla") ? "Vanilla" : "Ungrouped"
            syncGroupCombo()
        }
        refreshLoaderVersions()
    }

    onOpened: {
        nameField.text = "New Adventure"
        selectedLoaderOpt = "Vanilla"
        selectedLoaderVersionOpt = ""
        selectedGroupOpt = "Vanilla"
        userChangedGroup = false
        creatingGroupInline = false
        inlineNewGroupField.text = ""
        createMode = "custom"
        selectedExternalLauncherId = ""
        importCopySaves = true
        importCopyScreenshots = true
        ghUseFullManifest = true
        ghAutoSync = true
        ghImportUrlField.text = ""
        ghImportNameField.text = ""
        blaze.clearGithubImportPreview()
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
        syncGroupCombo()
        blaze.fetchLoaderVersions("Vanilla", "")
    }

    Loader {
        id: importPackFileDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerImpPackDlg
                FileDialog {
                    id: innerImpPackDlg
                    title: "Select Modpack or Export (.mrpack / .zip)"
                    nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
                    onAccepted: {
                        blaze.importModpackFile(selectedFile.toString())
                        Qt.callLater(function() { importPackFileDlg.active = false })
                        modal.close()
                    }
                    onRejected: Qt.callLater(function() { importPackFileDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: browseLauncherFolderDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerBrowseDirDlg
                FolderDialog {
                    id: innerBrowseDirDlg
                    title: "Select External Launcher or Instance Folder"
                    onAccepted: {
                        modal.selectedExternalLauncherId = "custom"
                        blaze.scanExternalLauncherFolder("custom", selectedFolder.toString())
                        Qt.callLater(function() { browseLauncherFolderDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { browseLauncherFolderDlg.active = false })
                }
            }
        }
    }

    Overlay.modal: Rectangle { color: "#C0050608" }
    background: Rectangle {
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
        }
    }

    component OptionBtn: Rectangle {
        id: opt
        property string label: ""
        property bool activeOpt: false
        signal chosen()
        Layout.fillWidth: true
        implicitHeight: 38
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: opt.activeOpt ? "#281A10" : (optMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
            border.width: opt.activeOpt ? 2 : 1
            border.color: opt.activeOpt ? blaze.accentBright : blaze.themeBorder
        }
        Text {
            anchors.centerIn: parent
            text: opt.label
            color: opt.activeOpt ? blaze.accentSoft : "#AEB5C6"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
            font.hintingPreference: Font.PreferFullHinting
        }
        MouseArea { id: optMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: opt.chosen() }
    }

    contentItem: ColumnLayout {
        spacing: 12; anchors.margins: 22

        RowLayout {
            Layout.fillWidth: true
            Text { text: "Create New Instance"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true }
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

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            OptionBtn { label: "Custom"; activeOpt: modal.createMode === "custom"; onChosen: modal.createMode = "custom" }
            OptionBtn {
                label: "From Modpack"
                activeOpt: modal.createMode === "modpack"
                onChosen: {
                    modal.createMode = "modpack"
                    blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                }
            }
            OptionBtn {
                label: "From GitHub"
                activeOpt: modal.createMode === "github"
                onChosen: {
                    modal.createMode = "github"
                    ghImportUrlField.forceActiveFocus()
                }
            }
            OptionBtn {
                label: "Import Launcher"
                activeOpt: modal.createMode === "launcher"
                onChosen: {
                    modal.createMode = "launcher"
                    modal.selectedExternalLauncherId = ""
                    blaze.scanDetectedLaunchers()
                }
            }
        }

        ColumnLayout {
            visible: modal.createMode === "custom"
            Layout.fillWidth: true; spacing: 10

            Text { text: "INSTANCE NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: nameField; Layout.fillWidth: true; implicitHeight: 40; text: "New Adventure"
                color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 13; leftPadding: 12
                background: Rectangle {
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput; border.color: nameField.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1
                    }
                }
            }

            Text { text: "MOD LOADER"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                OptionBtn { label: "Vanilla";  activeOpt: modal.selectedLoaderOpt === "Vanilla";  onChosen: modal.selectedLoaderOpt = "Vanilla" }
                OptionBtn { label: "Fabric";   activeOpt: modal.selectedLoaderOpt === "Fabric";   onChosen: modal.selectedLoaderOpt = "Fabric" }
                OptionBtn { label: "Quilt";    activeOpt: modal.selectedLoaderOpt === "Quilt";    onChosen: modal.selectedLoaderOpt = "Quilt" }
                OptionBtn { label: "Forge";    activeOpt: modal.selectedLoaderOpt === "Forge";    onChosen: modal.selectedLoaderOpt = "Forge" }
                OptionBtn { label: "NeoForge"; activeOpt: modal.selectedLoaderOpt === "NeoForge"; onChosen: modal.selectedLoaderOpt = "NeoForge" }
            }

            OreComboBox {
                id: versionCombo
                Layout.fillWidth: true
                implicitHeight: 46
                label: "MINECRAFT VERSION"
                model: blaze.versionOptions
                onActivated: modal.refreshLoaderVersions()
            }

            // Live Loader Version Picker (Fabric / Quilt / Forge / NeoForge)
            Item {
                visible: modal.selectedLoaderOpt !== "Vanilla"
                Layout.fillWidth: true
                implicitHeight: loaderVerCol.implicitHeight

                ColumnLayout {
                    id: loaderVerCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 6

                    Rectangle {
                        visible: blaze.loaderVersionsBusy
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            BlazeSpinner { size: 18; running: blaze.loaderVersionsBusy }
                            Text {
                                text: "Loading " + modal.selectedLoaderOpt + " versions for MC " + (versionCombo.currentText || "") + "..."
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    OreComboBox {
                        id: loaderVerCombo
                        visible: !blaze.loaderVersionsBusy && blaze.availableLoaderVersions.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 46
                        label: modal.selectedLoaderOpt.toUpperCase() + " LOADER VERSION"
                        model: blaze.availableLoaderVersions
                        displayValue: modal.selectedLoaderVersionOpt.length > 0
                                      ? modal.selectedLoaderVersionOpt
                                      : (blaze.availableLoaderVersions.length > 0 ? blaze.availableLoaderVersions[0] : "Latest (Auto)")
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < blaze.availableLoaderVersions.length) {
                                modal.selectedLoaderVersionOpt = blaze.availableLoaderVersions[idx]
                            }
                        }
                    }

                    Rectangle {
                        visible: !blaze.loaderVersionsBusy && blaze.loaderVersionsError.length > 0
                        Layout.fillWidth: true
                        implicitHeight: ldrErrTxt.implicitHeight + 16
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: "#261810"; border.color: "#B87822"; border.width: 1
                        }
                        Text {
                            id: ldrErrTxt
                            anchors.fill: parent
                            anchors.margins: 8
                            text: blaze.loaderVersionsError
                            color: "#FFD29E"
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                OreComboBox {
                    id: groupCombo
                    Layout.fillWidth: true
                    implicitHeight: 46
                    label: "INSTANCE GROUP"
                    displayValue: modal.selectedGroupOpt
                    model: blaze.instanceGroupNames
                    onActivated: function(idx) {
                        if (idx >= 0 && idx < blaze.instanceGroupNames.length) {
                            modal.selectedGroupOpt = blaze.instanceGroupNames[idx]
                            modal.userChangedGroup = true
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
                    ToolTip.text: modal.creatingGroupInline ? "Cancel new group" : "Create a new group"
                    onClicked: {
                        modal.creatingGroupInline = !modal.creatingGroupInline
                        if (modal.creatingGroupInline) {
                            inlineNewGroupField.text = ""
                            inlineNewGroupField.forceActiveFocus()
                        }
                    }
                }
            }

            RowLayout {
                visible: modal.creatingGroupInline
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: inlineNewGroupField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "New custom group name..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    onAccepted: addInlineGroupBtn.clicked()
                    background: Rectangle {
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput; border.color: inlineNewGroupField.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1
                        }
                    }
                }

                TactileButton {
                    id: addInlineGroupBtn
                    text: "Add"
                    variant: "primary"
                    fontSize: 10
                    implicitWidth: 74
                    implicitHeight: 36
                    onClicked: {
                        var nm = inlineNewGroupField.text.trim()
                        if (nm.length > 0 && blaze.createInstanceGroup(nm)) {
                            modal.selectedGroupOpt = nm
                            modal.userChangedGroup = true
                            modal.syncGroupCombo()
                            modal.creatingGroupInline = false
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "MEMORY ALLOCATION"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                Text { text: Math.round(ramSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
            }
            Slider {
                id: ramSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096
                background: Rectangle {
                    x: ramSlider.leftPadding
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - 5
                    width: ramSlider.availableWidth; height: 10; color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                        radius: blaze.themeRadiusCard
                        Rectangle { width: ramSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                    }
                }
                handle: Rectangle {
                    x: ramSlider.leftPadding + ramSlider.visualPosition * (ramSlider.availableWidth - width)
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                    implicitWidth: 14; implicitHeight: 22; color: blaze.themeBgFrame
                    Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeTextPrimary; border.color: blaze.accentBright; border.width: 1; radius: blaze.themeRadiusControl }
                }
            }

            RowLayout {
                Layout.fillWidth: true; Item { Layout.fillWidth: true }
                TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; onClicked: modal.close() }
                TactileButton {
                    text: "Create Instance"; variant: "emerald"; fontSize: 11; implicitWidth: 172
                    enabledButton: modal.selectedLoaderOpt === "Vanilla" || (!blaze.loaderVersionsBusy && blaze.loaderVersionsError.length === 0)
                    onClicked: {
                        blaze.createCustomInstance(
                            nameField.text,
                            versionCombo.currentText,
                            modal.selectedLoaderOpt,
                            Math.round(ramSlider.value),
                            modal.selectedGroupOpt,
                            modal.selectedLoaderOpt === "Vanilla" ? "" : modal.selectedLoaderVersionOpt
                        )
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
                TactileButton { text: "Import .mrpack"; variant: "ghost"; fontSize: 10; implicitHeight: 38; onClicked: importPackFileDlg.open() }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                TextField {
                    id: packQueryField; Layout.fillWidth: true; implicitHeight: 38
                    placeholderText: "Search modpacks (Fabulously Optimized, Cobblemon)..."
                    placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                    onAccepted: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                    background: Rectangle {
                        color: blaze.themeBgFrame
                        Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput; border.color: packQueryField.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1; radius: blaze.themeRadiusControl }
                    }
                }
                TactileButton { text: "Search"; variant: "primary"; fontSize: 11; implicitHeight: 38; onClicked: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "") }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 248; color: blaze.themeBgFrame
                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1; radius: blaze.themeRadiusControl }

                ListView {
                    id: packList; anchors.fill: parent; anchors.margins: 8; spacing: 6; clip: true
                    model: blaze.modSearchResults
                    delegate: Rectangle {
                        width: packList.width; height: 62; color: blaze.themeBgFrame
                        Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: "#181C26"; border.color: "#2B3144"; border.width: 1; radius: blaze.themeRadiusCard }
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            Rectangle {
                                Layout.preferredWidth: 40; Layout.preferredHeight: 40; color: blaze.themeBgFrame; clip: true
                                Image {
                                    id: pkIcon
                                    anchors.fill: parent; anchors.margins: 1
                                    source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                    asynchronous: true; smooth: true; fillMode: Image.PreserveAspectCrop
                                    visible: status === Image.Ready
                                }
                                Text {
                                    visible: pkIcon.status !== Image.Ready
                                    anchors.centerIn: parent
                                    text: (modelData.title || "MP").substring(0, 2).toUpperCase()
                                    color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 10
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: modelData.title; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: modelData.summary; color: blaze.themeTextMuted; font.family: blaze.uiFontFamily; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            TactileButton {
                                text: "Install"; variant: "emerald"; fontSize: 10; enabledButton: !blaze.modsBusy; implicitHeight: 32
                                onClicked: { blaze.installModpackFromHub(modelData.platform, modelData.projectId, ""); modal.close() }
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }
            }
        }

        ColumnLayout {
            visible: modal.createMode === "launcher"
            Layout.fillWidth: true
            spacing: 10

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Import existing Minecraft instances from Prism Launcher, MultiMC, Modrinth App, CurseForge App, ATLauncher, Official Launcher, or any custom folder."
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: blaze.detectedLaunchers
                        delegate: TactileButton {
                            text: modelData.name + " (" + modelData.instanceCount + ")"
                            variant: modal.selectedExternalLauncherId === modelData.id ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: {
                                modal.selectedExternalLauncherId = modelData.id
                                blaze.scanExternalLauncherFolder(modelData.id, modelData.rootDir)
                            }
                        }
                    }

                    TactileButton {
                        text: "Browse Folder..."
                        variant: modal.selectedExternalLauncherId === "custom" ? "primary" : "ghost"
                        fontSize: 10
                        implicitHeight: 32
                        onClicked: browseLauncherFolderDlg.open()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                CheckBox {
                    id: impSavesChk
                    checked: modal.importCopySaves
                    text: "Include worlds (saves/)"
                    onCheckedChanged: modal.importCopySaves = checked
                    indicator: Rectangle {
                        implicitWidth: 18; implicitHeight: 18
                        y: parent.height / 2 - height / 2
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: impSavesChk.checked ? blaze.accentColor : blaze.themeBgPopup
                            border.color: impSavesChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                            border.width: 1
                        }
                    }
                    contentItem: Text { text: impSavesChk.text; color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 12; leftPadding: 24; verticalAlignment: Text.AlignVCenter }
                }

                CheckBox {
                    id: impShotsChk
                    checked: modal.importCopyScreenshots
                    text: "Include screenshots/"
                    onCheckedChanged: modal.importCopyScreenshots = checked
                    indicator: Rectangle {
                        implicitWidth: 18; implicitHeight: 18
                        y: parent.height / 2 - height / 2
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: impShotsChk.checked ? blaze.accentColor : blaze.themeBgPopup
                            border.color: impShotsChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                            border.width: 1
                        }
                    }
                    contentItem: Text { text: impShotsChk.text; color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 12; leftPadding: 24; verticalAlignment: Text.AlignVCenter }
                }

                Item { Layout.fillWidth: true }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 248
                color: blaze.themeBgFrame
                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1; radius: blaze.themeRadiusCard }

                RowLayout {
                    visible: blaze.externalImportBusy
                    anchors.centerIn: parent
                    spacing: 10
                    BlazeSpinner { size: 20; running: blaze.externalImportBusy }
                    Text {
                        text: blaze.externalImportStatus || "Scanning..."
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }

                ListView {
                    id: extInstList
                    visible: !blaze.externalImportBusy && blaze.externalInstances.length > 0
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6
                    clip: true
                    model: blaze.externalInstances

                    delegate: Rectangle {
                        width: extInstList.width
                        height: 62
                        color: blaze.themeBgFrame
                        Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: "#181C26"; border.color: "#2B3144"; border.width: 1; radius: blaze.themeRadiusCard }
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgFrame
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    source: modelData.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: modelData.name || "Instance"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.loader || "Vanilla") + " " + (modelData.mcVersion || "") +
                                          "  |  " + modelData.modCount + (modelData.modCount === 1 ? " mod" : " mods") +
                                          "  |  " + modelData.worldCount + (modelData.worldCount === 1 ? " world" : " worlds")
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            TactileButton {
                                text: "Import"
                                variant: "emerald"
                                fontSize: 10
                                enabledButton: !blaze.modsBusy
                                implicitHeight: 32
                                onClicked: {
                                    blaze.importExternalInstanceById(modelData.id, modal.importCopySaves, modal.importCopyScreenshots)
                                    modal.close()
                                }
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                ColumnLayout {
                    visible: !blaze.externalImportBusy && blaze.externalInstances.length === 0
                    anchors.centerIn: parent
                    width: parent.width - 48
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: blaze.externalImportStatus.length > 0
                              ? blaze.externalImportStatus
                              : "Select a detected launcher above or click 'Browse Folder...' to import an instance."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }
                }
            }
        }

        // FROM GITHUB ORIGIN TAB (Full Instance Share + Ongoing Safe Server Sync)
        ColumnLayout {
            visible: modal.createMode === "github"
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: "Paste a friend's Blaze GitHub repository link to install their shared instance in one click. Future updates automatically sync only server-required mods & gameplay configs without touching your personal settings."
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text { text: "GITHUB REPOSITORY URL OR OWNER/REPO"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: ghImportUrlField
                        Layout.fillWidth: true
                        implicitHeight: 38
                        placeholderText: "https://github.com/username/my-adventure-sync"
                        placeholderTextColor: blaze.themeTextDim
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        onAccepted: blaze.previewGithubOriginForImport(text)
                        background: Rectangle {
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgInput
                                border.color: ghImportUrlField.activeFocus ? blaze.accentBright : blaze.themeBorder
                                border.width: 1
                            }
                        }
                    }

                    TactileButton {
                        text: blaze.githubImportPreviewBusy ? "Checking..." : "Fetch"
                        variant: "primary"
                        fontSize: 10
                        implicitWidth: 96
                        implicitHeight: 38
                        enabledButton: !blaze.githubImportPreviewBusy && ghImportUrlField.text.trim().length > 0
                        onClicked: blaze.previewGithubOriginForImport(ghImportUrlField.text)
                    }
                }
            }

            Rectangle {
                visible: blaze.githubImportPreviewBusy
                Layout.fillWidth: true
                implicitHeight: 54
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard; color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    BlazeSpinner { size: 20; running: blaze.githubImportPreviewBusy }
                    Text { text: "Reading manifest from GitHub..."; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
                }
            }

            Rectangle {
                visible: !blaze.githubImportPreviewBusy && blaze.githubImportPreviewError.length > 0
                Layout.fillWidth: true
                implicitHeight: ghPrevErrTxt.implicitHeight + 18
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard; color: "#2A1418"; border.color: "#C62D39"; border.width: 1
                }
                Text {
                    id: ghPrevErrTxt
                    anchors.fill: parent; anchors.margins: 9
                    text: blaze.githubImportPreviewError
                    color: "#FF9AA2"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }

            // Preview & Install Options Card
            Rectangle {
                visible: !blaze.githubImportPreviewBusy && Boolean(blaze.githubImportPreview.originUrl)
                Layout.fillWidth: true
                implicitHeight: ghPreviewCol.implicitHeight + 28
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard; color: blaze.themeBgCardAlt; border.color: blaze.themeBorderStrong; border.width: 1
                }

                ColumnLayout {
                    id: ghPreviewCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: (blaze.githubImportPreview.loader || "Vanilla") + " " + (blaze.githubImportPreview.mcVersion || "")
                            color: blaze.accentSoft
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 11
                        }
                        Rectangle {
                            implicitWidth: ghBadgeTxt.implicitWidth + 10; implicitHeight: 18; radius: 3
                            color: Boolean(blaze.githubImportPreview.hasFullManifest) ? "#14291E" : "#182236"
                            border.color: Boolean(blaze.githubImportPreview.hasFullManifest) ? "#2D8053" : "#3E63A8"
                            border.width: 1
                            Text {
                                id: ghBadgeTxt; anchors.centerIn: parent
                                text: Boolean(blaze.githubImportPreview.hasFullManifest) ? "FULL SHARE + SYNC" : "SERVER SYNC ONLY"
                                color: Boolean(blaze.githubImportPreview.hasFullManifest) ? "#6CF5A8" : "#89B4FF"
                                font.family: blaze.pixelFontFamily; font.pixelSize: 8
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    Text {
                        visible: Boolean(blaze.githubImportPreview.message)
                        text: "\"" + (blaze.githubImportPreview.message || "") + "\""
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: Boolean(blaze.githubImportPreview.hasFullManifest)
                              ? ("Full Share: " + blaze.githubImportPreview.fullModCount + " mods, " +
                                 blaze.githubImportPreview.resourcepackCount + " resource packs, " +
                                 blaze.githubImportPreview.shaderpackCount + " shaders, " +
                                 blaze.githubImportPreview.fullConfigCount + " configs\n" +
                                 "Ongoing Sync: " + blaze.githubImportPreview.syncModCount + " server mods, " +
                                 blaze.githubImportPreview.syncConfigCount + " gameplay configs")
                              : ("Server Sync: " + blaze.githubImportPreview.syncModCount + " server mods, " +
                                 blaze.githubImportPreview.syncConfigCount + " gameplay configs")
                        color: blaze.themeTextSecondary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text { text: "LOCAL INSTANCE NAME"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
                        TextField {
                            id: ghImportNameField
                            Layout.fillWidth: true
                            implicitHeight: 36
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            leftPadding: 10
                            background: Rectangle {
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusControl
                                    color: blaze.themeBgInput
                                    border.color: ghImportNameField.activeFocus ? blaze.accentBright : blaze.themeBorder
                                    border.width: 1
                                }
                            }
                        }
                    }

                    CheckBox {
                        id: ghFullChk
                        Layout.fillWidth: true
                        visible: Boolean(blaze.githubImportPreview.hasFullManifest)
                        checked: modal.ghUseFullManifest
                        onToggled: modal.ghUseFullManifest = checked
                        text: "Install full shared instance (all mods, resource packs, shaders & initial configs)"
                        indicator: Rectangle {
                            implicitWidth: 18; implicitHeight: 18
                            y: parent.height / 2 - height / 2
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusSmall
                                color: ghFullChk.checked ? blaze.accentColor : blaze.themeBgPopup
                                border.color: ghFullChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                                border.width: 1
                                Text { anchors.centerIn: parent; visible: ghFullChk.checked; text: "\u2713"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                        }
                        contentItem: Text {
                            text: ghFullChk.text; color: blaze.themeTextPrimary
                            font.family: blaze.uiFontFamily; font.pixelSize: 11
                            leftPadding: 26; verticalAlignment: Text.AlignVCenter
                            wrapMode: Text.WordWrap
                        }
                    }

                    CheckBox {
                        id: ghAutoChk
                        Layout.fillWidth: true
                        checked: modal.ghAutoSync
                        onToggled: modal.ghAutoSync = checked
                        text: "Auto-Sync future server updates (only updates server-required mods & gameplay configs)"
                        indicator: Rectangle {
                            implicitWidth: 18; implicitHeight: 18
                            y: parent.height / 2 - height / 2
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusSmall
                                color: ghAutoChk.checked ? blaze.accentColor : blaze.themeBgPopup
                                border.color: ghAutoChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                                border.width: 1
                                Text { anchors.centerIn: parent; visible: ghAutoChk.checked; text: "\u2713"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                        }
                        contentItem: Text {
                            text: ghAutoChk.text; color: blaze.themeTextPrimary
                            font.family: blaze.uiFontFamily; font.pixelSize: 11
                            leftPadding: 26; verticalAlignment: Text.AlignVCenter
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: modal.close()
                }
                TactileButton {
                    text: "Create & Download Instance"
                    variant: "emerald"
                    fontSize: 11
                    implicitWidth: 224
                    implicitHeight: 38
                    enabledButton: !blaze.githubImportPreviewBusy && !blaze.syncBusy && !blaze.modsBusy &&
                                   Boolean(blaze.githubImportPreview.originUrl) &&
                                   ghImportNameField.text.trim().length > 0
                    onClicked: {
                        var pv = blaze.githubImportPreview
                        blaze.createInstanceFromGithubOrigin(
                            pv.originUrl || ghImportUrlField.text,
                            pv.branch || "main",
                            ghImportNameField.text,
                            pv.mcVersion || "1.21.4",
                            pv.loader || "Vanilla",
                            pv.loaderVersion || "",
                            blaze.defaultRamMb,
                            "",
                            modal.ghUseFullManifest && Boolean(pv.hasFullManifest),
                            modal.ghAutoSync
                        )
                        modal.close()
                    }
                }
            }
        }
    }
}
