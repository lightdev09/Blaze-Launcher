import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 600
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
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
        syncGroupCombo()
        blaze.fetchLoaderVersions("Vanilla", "")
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

    Overlay.modal: Rectangle { color: "#C0050608" }
    background: Rectangle {
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: "#161922"; border.color: "#343B50"; border.width: 1
        }
    }

    component OptionBtn: Rectangle {
        id: opt
        property string label: ""
        property bool activeOpt: false
        signal chosen()
        Layout.fillWidth: true
        implicitHeight: 38
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: opt.activeOpt ? "#281A10" : (optMouse.containsMouse ? "#1E2330" : "#12151E")
            border.width: opt.activeOpt ? 2 : 1
            border.color: opt.activeOpt ? blaze.accentBright : "#292F40"
        }
        Text {
            anchors.centerIn: parent
            text: opt.label
            color: opt.activeOpt ? "#FFB067" : "#AEB5C6"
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
            Text { text: "Create New Instance"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true }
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
            OptionBtn { label: "Custom Instance"; activeOpt: modal.createMode === "custom"; onChosen: modal.createMode = "custom" }
            OptionBtn {
                label: "From Modpack"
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

            Text { text: "INSTANCE NAME"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
            TextField {
                id: nameField; Layout.fillWidth: true; implicitHeight: 40; text: "New Adventure"
                color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 13; leftPadding: 12
                background: Rectangle {
                    color: "#050608"
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2
                        color: "#0E1016"; border.color: nameField.activeFocus ? blaze.accentBright : "#292F40"; border.width: 1
                    }
                }
            }

            Text { text: "MOD LOADER"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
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
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#0E1016"; border.color: "#292F40"; border.width: 1
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            BlazeSpinner { size: 18; running: blaze.loaderVersionsBusy }
                            Text {
                                text: "Loading " + modal.selectedLoaderOpt + " versions for MC " + (versionCombo.currentText || "") + "..."
                                color: "#9AA2B5"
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
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#261810"; border.color: "#B87822"; border.width: 1
                        }
                        Text {
                            id: ldrErrTxt
                            anchors.fill: parent
                            anchors.margins: 8
                            text: blaze.loaderVersionsError
                            color: "#FFD29E"
                            font.family: "Segoe UI"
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
                    placeholderTextColor: "#656D80"
                    color: "#F4F5F8"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    onAccepted: addInlineGroupBtn.clicked()
                    background: Rectangle {
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#0E1016"; border.color: inlineNewGroupField.activeFocus ? blaze.accentBright : "#292F40"; border.width: 1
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
                Text { text: "MEMORY ALLOCATION"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                Text { text: Math.round(ramSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.weight: Font.Bold }
            }
            Slider {
                id: ramSlider; Layout.fillWidth: true; from: 1024; to: 16384; stepSize: 512; value: 4096
                background: Rectangle {
                    x: ramSlider.leftPadding
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - 5
                    width: ramSlider.availableWidth; height: 10; color: "#050608"
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2; color: "#0E1016"
                        Rectangle { width: ramSlider.visualPosition * parent.width; height: parent.height; color: blaze.accentColor }
                    }
                }
                handle: Rectangle {
                    x: ramSlider.leftPadding + ramSlider.visualPosition * (ramSlider.availableWidth - width)
                    y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                    implicitWidth: 14; implicitHeight: 22; color: "#050608"
                    Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#F4F5F8"; border.color: blaze.accentBright; border.width: 1 }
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
                    placeholderTextColor: "#656C7E"; color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                    onAccepted: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "")
                    background: Rectangle {
                        color: "#050608"
                        Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#0E1016"; border.color: packQueryField.activeFocus ? blaze.accentBright : "#292F40"; border.width: 1 }
                    }
                }
                TactileButton { text: "Search"; variant: "primary"; fontSize: 11; implicitHeight: 38; onClicked: blaze.searchMods(modal.packPlatform, packQueryField.text, "modpack", "", "") }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 248; color: "#050608"
                Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#0E1016"; border.color: "#262B3A"; border.width: 1 }

                ListView {
                    id: packList; anchors.fill: parent; anchors.margins: 8; spacing: 6; clip: true
                    model: blaze.modSearchResults
                    delegate: Rectangle {
                        width: packList.width; height: 62; color: "#050608"
                        Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#181C26"; border.color: "#2B3144"; border.width: 1 }
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            Rectangle {
                                Layout.preferredWidth: 40; Layout.preferredHeight: 40; color: "#050608"; clip: true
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
                                Text { text: modelData.title; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: modelData.summary; color: "#939AAC"; font.family: "Segoe UI"; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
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
    }
}
