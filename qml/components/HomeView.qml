import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: homeRoot
    color: "#121317"

    signal requestNewInstance()
    signal requestOpenTab(string tabId)
    signal requestBrowseHub(string projectType)
    signal requestAdvancedModal(string section)

    property string activeSubTab: "instances" // "instances", "mods", "resourcepacks", "shaderpacks", "settings"
    property bool confirmingDelete: false
    property string modSearchFilter: ""

    onVisibleChanged: {
        if (visible) blaze.refreshInstanceContent()
    }

    Connections {
        target: blaze
        function onStateChanged() {
            syncInlineSettings()
        }
    }

    property string inlineLoader: "Vanilla"
    function syncInlineSettings() {
        var c = blaze.selectedInstanceConfig
        if (!instNameEdit.activeFocus) instNameEdit.text = c.name || ""
        inlineLoader = c.loader || "Vanilla"
        if (!ramInlineSlider.pressed) ramInlineSlider.value = c.ramMb || 4096
        if (!javaInlineEdit.activeFocus) javaInlineEdit.text = c.javaPathOverride || ""
        if (!jvmInlineEdit.activeFocus) jvmInlineEdit.text = c.extraJvmArgs || ""
    }

    Component.onCompleted: syncInlineSettings()

    FileDialog {
        id: localDropFileDlg
        property string targetCategory: "mods"
        title: "Add File to Instance"
        nameFilters: targetCategory === "mods" ? ["Minecraft Mods (*.jar)", "All files (*)"] : ["Packs (*.zip)", "All files (*)"]
        onAccepted: blaze.importLocalContentFile(targetCategory, selectedFile.toString())
    }

    // Isometric Voxel Block Icon
    component VoxelIcon: Canvas {
        width: 38
        height: 38
        property string loaderName: "Vanilla"
        onLoaderNameChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var modded = (loaderName !== "Vanilla" && loaderName !== "")
            var topC  = modded ? "#FF9A3D" : "#56C242"
            var leftC = modded ? "#8F3914" : "#7A5234"
            var leftR = modded ? "#E6681E" : "#459E35"
            var rghtC = modded ? "#5E230B" : "#593B24"
            var rghtR = modded ? "#BA4F14" : "#357D28"

            ctx.fillStyle = topC
            ctx.beginPath()
            ctx.moveTo(19, 3); ctx.lineTo(34, 10.5); ctx.lineTo(19, 18); ctx.lineTo(4, 10.5)
            ctx.closePath(); ctx.fill()

            ctx.fillStyle = leftC
            ctx.beginPath()
            ctx.moveTo(4, 10.5); ctx.lineTo(19, 18); ctx.lineTo(19, 34); ctx.lineTo(4, 26.5)
            ctx.closePath(); ctx.fill()

            ctx.fillStyle = leftR
            ctx.beginPath()
            ctx.moveTo(4, 10.5); ctx.lineTo(19, 18); ctx.lineTo(19, 22); ctx.lineTo(4, 14.5)
            ctx.closePath(); ctx.fill()

            ctx.fillStyle = rghtC
            ctx.beginPath()
            ctx.moveTo(19, 18); ctx.lineTo(34, 10.5); ctx.lineTo(34, 26.5); ctx.lineTo(19, 34)
            ctx.closePath(); ctx.fill()

            ctx.fillStyle = rghtR
            ctx.beginPath()
            ctx.moveTo(19, 18); ctx.lineTo(34, 10.5); ctx.lineTo(34, 14.5); ctx.lineTo(19, 22)
            ctx.closePath(); ctx.fill()
        }
    }

    // Inline Sub-Tab Button
    component SubTabPill: Rectangle {
        id: stp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool activePill: homeRoot.activeSubTab === tabId

        implicitWidth: stpRow.implicitWidth + 24
        implicitHeight: 34
        radius: 8
        color: activePill ? "#261A12" : (stpMouse.containsMouse ? "#1B1E26" : "transparent")
        border.width: activePill ? 1 : 0
        border.color: "#77FF8A24"
        Behavior on color { ColorAnimation { duration: 110 } }

        RowLayout {
            id: stpRow
            anchors.centerIn: parent
            spacing: 7

            Text {
                text: stp.label
                color: stp.activePill ? "#FFA44F" : (stpMouse.containsMouse ? "#F4F5F8" : "#9AA1B2")
                font.family: "Segoe UI"
                font.pixelSize: 13
                font.weight: stp.activePill ? Font.Bold : Font.DemiBold
            }

            Rectangle {
                visible: stp.badgeCount >= 0
                radius: 9
                color: stp.activePill ? "#FF8A24" : "#232734"
                implicitWidth: Math.max(20, bTxt.implicitWidth + 10)
                implicitHeight: 18
                Text {
                    id: bTxt
                    anchors.centerIn: parent
                    text: String(stp.badgeCount)
                    color: stp.activePill ? "#120A04" : "#AEB5C6"
                    font.family: "Segoe UI"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }
            }
        }

        MouseArea {
            id: stpMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                blaze.refreshInstanceContent()
                homeRoot.activeSubTab = stp.tabId
            }
        }
    }

    // Reusable Inline Content Manager (Mods / Resource Packs / Shader Packs with Drag & Drop!)
    component InlinePackManager: ColumnLayout {
        id: ipm
        property string category: "mods"
        property string hubType: "mod"
        property string emptyHint: "No mods installed in this instance yet."
        property var itemsList: []
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TextField {
                id: localFilter
                Layout.fillWidth: true
                implicitHeight: 36
                placeholderText: "Filter installed " + ipm.category + "..."
                placeholderTextColor: "#666D7E"
                color: "#F4F5F8"
                font.pixelSize: 13
                leftPadding: 12
                background: Rectangle {
                    radius: 8
                    color: "#161820"
                    border.color: localFilter.activeFocus ? "#FF8A24" : "#262A36"
                    border.width: 1
                }
            }

            TactileButton {
                text: "+ Browse Modrinth & CurseForge"
                variant: "primary"
                implicitHeight: 36
                onClicked: homeRoot.requestBrowseHub(ipm.hubType)
            }

            TactileButton {
                text: ipm.category === "mods" ? "Add .jar" : "Add .zip"
                variant: "ghost"
                implicitHeight: 36
                onClicked: {
                    localDropFileDlg.targetCategory = ipm.category
                    localDropFileDlg.open()
                }
            }

            TactileButton {
                text: "Open Folder"
                variant: "ghost"
                implicitHeight: 36
                onClicked: blaze.openInstanceSubfolder(ipm.category)
            }
        }

        // Drop zone + items list
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(200, packRepeaterCol.implicitHeight + 24)
            radius: 12
            color: dropArea.containsDrag ? "#221912" : "#161820"
            border.width: 1
            border.color: dropArea.containsDrag ? "#FF8A24" : "#242834"

            DropArea {
                id: dropArea
                anchors.fill: parent
                onDropped: function(drop) {
                    if (drop.hasUrls) {
                        for (var i = 0; i < drop.urls.length; ++i) {
                            blaze.importLocalContentFile(ipm.category, drop.urls[i].toString())
                        }
                    }
                }
            }

            ColumnLayout {
                id: packRepeaterCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 6

                Repeater {
                    model: {
                        var q = localFilter.text.trim().toLowerCase()
                        if (q.length === 0) return ipm.itemsList
                        var out = []
                        for (var i = 0; i < ipm.itemsList.length; ++i) {
                            if ((ipm.itemsList[i].displayName || "").toLowerCase().indexOf(q) >= 0)
                                out.push(ipm.itemsList[i])
                        }
                        return out
                    }

                    delegate: Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 50
                        radius: 9
                        color: "#1B1E28"
                        border.color: modelData.enabled ? "#2B3040" : "#20232E"
                        border.width: 1
                        opacity: modelData.enabled ? 1.0 : 0.6

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            spacing: 12

                            // Smooth Pill Switch
                            Rectangle {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 22
                                radius: 11
                                color: modelData.enabled ? "#1CD760" : "#2B3040"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    x: modelData.enabled ? parent.width - width - 3 : 3
                                    y: 3
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: "#FFFFFF"
                                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.toggleContentItem(ipm.category, modelData.fileName)
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: modelData.displayName
                                    color: "#F4F5F8"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.enabled ? "Enabled" : "Disabled") + "  ·  " + modelData.sizeLabel
                                    color: modelData.enabled ? "#68E394" : "#8A91A4"
                                    font.pixelSize: 11
                                }
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 11
                                implicitHeight: 30
                                onClicked: blaze.deleteContentItem(ipm.category, modelData.fileName)
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: ipm.itemsList.length === 0
                anchors.centerIn: parent
                spacing: 8

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: ipm.emptyHint
                    color: "#9AA1B4"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Drag and drop files here, or browse Modrinth & CurseForge in one click."
                    color: "#6E7588"
                    font.pixelSize: 12
                }
            }
        }
    }

    ScrollView {
        id: pageScroll
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: pageScroll.availableWidth - 48
            x: 24
            y: 20
            spacing: 18

            // =================================================================
            // 1. SIGNATURE BLAZE HERO CARD (Volcanic Basalt + Molten Ember Art)
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 206
                radius: 14
                color: "#161820"
                border.color: "#282C3A"
                border.width: 1
                clip: true

                // Crisp Volcanic Ember Horizon Artwork on right half
                Canvas {
                    anchors.fill: parent
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        var w = width
                        var h = height
                        ctx.clearRect(0, 0, w, h)

                        // Warm radial Blaze ember glow on right side
                        var grad = ctx.createRadialGradient(w * 0.80, h * 0.45, 10, w * 0.80, h * 0.45, w * 0.48)
                        grad.addColorStop(0.0, "rgba(255, 138, 36, 0.28)")
                        grad.addColorStop(0.45, "rgba(230, 82, 20, 0.12)")
                        grad.addColorStop(1.0, "rgba(22, 24, 32, 0.0)")
                        ctx.fillStyle = grad
                        ctx.fillRect(0, 0, w, h)

                        // Crisp stepped voxel basalt silhouettes along right-bottom horizon
                        var px = 10
                        ctx.fillStyle = "rgba(255, 152, 56, 0.14)"
                        ctx.fillRect(w - 230, 36, 56, 56)
                        ctx.fillStyle = "rgba(255, 184, 92, 0.22)"
                        ctx.fillRect(w - 218, 48, 32, 32)

                        ctx.fillStyle = "#1D202B"
                        for (var x = Math.floor(w * 0.42); x < w; x += px) {
                            var idx = Math.floor(x / px)
                            var bh = Math.floor(2 + 2.2 * Math.sin(idx * 0.22) + 1.4 * Math.cos(idx * 0.45))
                            ctx.fillRect(x, h - bh * px, px, bh * px)
                        }

                        // Rising Blaze ember particles
                        ctx.fillStyle = "rgba(255, 166, 76, 0.45)"
                        var sparks = [[0.66, 0.30], [0.72, 0.58], [0.85, 0.24], [0.91, 0.52], [0.77, 0.18]]
                        for (var s = 0; s < sparks.length; ++s) {
                            ctx.fillRect(Math.floor(w * sparks[s][0]), Math.floor(h * sparks[s][1]), 5, 5)
                        }
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 26
                    anchors.rightMargin: 26
                    anchors.topMargin: 22
                    anchors.bottomMargin: 22
                    spacing: 10

                    // Top Well-Padded Status Pills (Zero overflow!)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            radius: 6
                            color: blaze.isRunning ? "#132E1E" : "#1F2330"
                            border.color: blaze.isRunning ? "#29D66B" : "#303647"
                            border.width: 1
                            implicitWidth: rdyRow.implicitWidth + 20
                            implicitHeight: 26

                            RowLayout {
                                id: rdyRow
                                anchors.centerIn: parent
                                spacing: 7
                                Rectangle {
                                    width: 7; height: 7; radius: 4
                                    color: blaze.isRunning ? "#2AE86E" : (blaze.isBusy ? "#FF9838" : "#2AE86E")
                                }
                                Text {
                                    text: blaze.isRunning ? "PLAYING NOW" : (blaze.isBusy ? "PREPARING" : "READY TO PLAY")
                                    color: "#EAECEF"
                                    font.family: "Segoe UI"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        Rectangle {
                            radius: 6
                            color: "#261A12"
                            border.color: "#66FF8A24"
                            border.width: 1
                            implicitWidth: ldrLbl.implicitWidth + 20
                            implicitHeight: 26
                            Text {
                                id: ldrLbl
                                anchors.centerIn: parent
                                text: blaze.selectedLoader + " " + blaze.selectedVersion
                                color: "#FFB36B"
                                font.family: "Segoe UI"
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                        }

                        Rectangle {
                            radius: 6
                            color: "#1C1F2A"
                            border.color: "#2C3142"
                            border.width: 1
                            implicitWidth: ramLbl.implicitWidth + 20
                            implicitHeight: 26
                            Text {
                                id: ramLbl
                                anchors.centerIn: parent
                                text: (blaze.selectedRamMb / 1024).toFixed(1) + " GB RAM"
                                color: "#B5BCCF"
                                font.family: "Segoe UI"
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Quick Utilities in Top-Right of Hero Card
                        TactileButton {
                            text: "Desktop Shortcut"
                            variant: "ghost"
                            fontSize: 12
                            implicitHeight: 30
                            onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                        }

                        TactileButton {
                            text: "Export .zip"
                            variant: "ghost"
                            fontSize: 12
                            implicitHeight: 30
                            onClicked: homeRoot.requestAdvancedModal("export")
                        }

                        TactileButton {
                            text: "Folder"
                            variant: "ghost"
                            fontSize: 12
                            implicitHeight: 30
                            onClicked: blaze.openInstanceFolder(blaze.selectedId)
                        }
                    }

                    // Instance Title & Subtitle
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Text {
                            text: blaze.selectedName
                            color: "#FFFFFF"
                            font.family: "Segoe UI"
                            font.pixelSize: 28
                            font.weight: Font.Black
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: blaze.instanceMods.length + (blaze.instanceMods.length === 1 ? " mod" : " mods") +
                                  "  ·  " + blaze.instanceResourcePacks.length + " resource packs" +
                                  "  ·  Last played: " + blaze.selectedLastPlayed
                            color: "#9AA1B4"
                            font.family: "Segoe UI"
                            font.pixelSize: 13
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Smooth Download Progress Bar when Preparing
                    Rectangle {
                        visible: blaze.isBusy
                        Layout.fillWidth: true
                        height: 6
                        radius: 3
                        color: "#0F1117"
                        Rectangle {
                            width: parent.width * (blaze.progressPercent / 100.0)
                            height: parent.height
                            radius: 3
                            color: "#FF8A24"
                            Behavior on width { NumberAnimation { duration: 120 } }
                        }
                    }

                    // Bottom Action Bar inside Hero Card
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        TactileButton {
                            text: "+ Add Mods"
                            variant: "ghost"
                            implicitHeight: 42
                            onClicked: homeRoot.requestBrowseHub("mod")
                        }

                        TactileButton {
                            text: "Duplicate"
                            variant: "ghost"
                            implicitHeight: 42
                            onClicked: blaze.duplicateInstance(blaze.selectedId)
                        }

                        TactileButton {
                            text: "Advanced & Debug"
                            variant: "ghost"
                            implicitHeight: 42
                            onClicked: homeRoot.requestAdvancedModal("commands")
                        }

                        Item { Layout.fillWidth: true }

                        // Quick Inline Version Selector
                        ComboBox {
                            id: heroVerCombo
                            Layout.preferredWidth: 164
                            implicitHeight: 44
                            enabled: !blaze.isBusy && !blaze.isRunning
                            model: blaze.versionOptions
                            currentIndex: {
                                var idx = blaze.versionOptions.indexOf(blaze.selectedVersion)
                                return idx >= 0 ? idx : 0
                            }
                            onActivated: function(index) {
                                if (index >= 0 && index < blaze.versionOptions.length)
                                    blaze.changeSelectedVersion(blaze.versionOptions[index])
                            }

                            contentItem: Text {
                                leftPadding: 14
                                rightPadding: 26
                                text: "MC " + blaze.selectedVersion
                                color: "#F4F5F8"
                                font.family: "Segoe UI"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }

                            background: Rectangle {
                                radius: 10
                                color: "#111319"
                                border.color: heroVerCombo.popup.visible ? "#FF8A24" : "#2B3040"
                                border.width: 1
                            }

                            delegate: ItemDelegate {
                                width: heroVerCombo.width
                                height: 32
                                contentItem: Text {
                                    text: modelData
                                    color: "#F4F5F8"
                                    font.pixelSize: 12
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle { color: highlighted ? "#291E14" : "#161820" }
                            }

                            popup: Popup {
                                y: heroVerCombo.height + 4
                                width: heroVerCombo.width
                                implicitHeight: Math.min(260, contentItem.implicitHeight + 8)
                                padding: 4
                                contentItem: ListView {
                                    clip: true
                                    implicitHeight: contentHeight
                                    model: heroVerCombo.popup.visible ? heroVerCombo.delegateModel : null
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                }
                                background: Rectangle {
                                    radius: 10
                                    color: "#161820"
                                    border.color: "#363C4F"
                                    border.width: 1
                                }
                            }
                        }

                        // Primary Launch Button
                        TactileButton {
                            Layout.preferredWidth: 168
                            implicitHeight: 44
                            cornerRadius: 10
                            text: blaze.isRunning ? "Stop Game" : (blaze.isBusy ? "Cancel" : "Play")
                            variant: (blaze.isRunning || blaze.isBusy) ? "danger" : "emerald"
                            fontSize: 15
                            showPlayTriangle: !blaze.isRunning && !blaze.isBusy
                            onClicked: blaze.playSelected()
                        }
                    }
                }
            }

            // =================================================================
            // 2. INLINE WORKSPACE NAVIGATION TABS (Everything 1 click away!)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SubTabPill { tabId: "instances";     label: "All Instances";   badgeCount: blaze.instances.length }
                SubTabPill { tabId: "mods";          label: "Mods";            badgeCount: blaze.instanceMods.length }
                SubTabPill { tabId: "resourcepacks"; label: "Resource Packs";  badgeCount: blaze.instanceResourcePacks.length }
                SubTabPill { tabId: "shaderpacks";   label: "Shaders";         badgeCount: blaze.instanceShaderPacks.length }
                SubTabPill { tabId: "settings";      label: "Java & Settings"; badgeCount: -1 }

                Item { Layout.fillWidth: true }

                TactileButton {
                    visible: homeRoot.activeSubTab === "instances"
                    text: "+ New Instance"
                    variant: "primary"
                    implicitHeight: 34
                    onClicked: homeRoot.requestNewInstance()
                }
            }

            // =================================================================
            // SUB-TAB A: ALL INSTANCES INTERACTIVE GRID
            // =================================================================
            GridLayout {
                visible: homeRoot.activeSubTab === "instances"
                Layout.fillWidth: true
                columns: Math.max(2, Math.floor((pageScroll.availableWidth - 48) / 310))
                columnSpacing: 14
                rowSpacing: 14

                Repeater {
                    model: blaze.instances
                    delegate: Rectangle {
                        id: icard
                        Layout.fillWidth: true
                        implicitHeight: 112
                        radius: 12
                        readonly property bool isSel: Boolean(modelData.selected)
                        readonly property bool isRun: Boolean(modelData.running)

                        color: isSel
                               ? "#1E1A17"
                               : (icardHover.containsMouse ? "#1C1F29" : "#161820")
                        border.width: isSel ? 1.5 : 1
                        border.color: isRun
                                      ? "#2AE86E"
                                      : (isSel ? "#FF8A24" : (icardHover.containsMouse ? "#343A4C" : "#242834"))
                        Behavior on color { ColorAnimation { duration: 110 } }

                        MouseArea {
                            id: icardHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: blaze.selectInstance(modelData.id)
                            onDoubleClicked: blaze.playInstance(modelData.id)
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                VoxelIcon { loaderName: modelData.loader || "Vanilla" }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: modelData.name
                                        color: "#F4F5F8"
                                        font.pixelSize: 15
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: (modelData.loader || "Vanilla") + " " + modelData.mcVersion +
                                              "  ·  " + (modelData.ramMb / 1024).toFixed(1) + " GB"
                                        color: "#939AAC"
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                TactileButton {
                                    text: icard.isRun ? "Stop" : "Play"
                                    variant: icard.isRun ? "danger" : (icard.isSel ? "emerald" : "ghost")
                                    fontSize: 12
                                    implicitWidth: 74
                                    implicitHeight: 34
                                    onClicked: blaze.playInstance(modelData.id)
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Text {
                                    text: modelData.lastPlayed || "Ready"
                                    color: "#6C7385"
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                TactileButton {
                                    text: "Mods"
                                    variant: "link"
                                    fontSize: 11
                                    onClicked: {
                                        blaze.selectInstance(modelData.id)
                                        blaze.refreshInstanceContent()
                                        homeRoot.activeSubTab = "mods"
                                    }
                                }

                                TactileButton {
                                    text: "Shortcut"
                                    variant: "link"
                                    fontSize: 11
                                    onClicked: blaze.createDesktopShortcut(modelData.id)
                                }

                                TactileButton {
                                    text: "Folder"
                                    variant: "link"
                                    fontSize: 11
                                    onClicked: blaze.openInstanceFolder(modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TABS B/C/D: INLINE MODS, RESOURCE PACKS, SHADERS
            // =================================================================
            InlinePackManager {
                visible: homeRoot.activeSubTab === "mods"
                Layout.fillWidth: true
                category: "mods"
                hubType: "mod"
                emptyHint: "No mods installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceMods
            }

            InlinePackManager {
                visible: homeRoot.activeSubTab === "resourcepacks"
                Layout.fillWidth: true
                category: "resourcepacks"
                hubType: "resourcepack"
                emptyHint: "No resource packs installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceResourcePacks
            }

            InlinePackManager {
                visible: homeRoot.activeSubTab === "shaderpacks"
                Layout.fillWidth: true
                category: "shaderpacks"
                hubType: "shader"
                emptyHint: "No shader packs installed in '" + blaze.selectedName + "' yet."
                itemsList: blaze.instanceShaderPacks
            }

            // =================================================================
            // SUB-TAB E: INLINE INSTANCE JAVA, LOADER & MEMORY SETTINGS
            // =================================================================
            Rectangle {
                visible: homeRoot.activeSubTab === "settings"
                Layout.fillWidth: true
                implicitHeight: inlineSetCol.implicitHeight + 36
                radius: 12
                color: "#161820"
                border.color: "#242834"
                border.width: 1

                ColumnLayout {
                    id: inlineSetCol
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text { text: "Instance Name"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            TextField {
                                id: instNameEdit
                                Layout.fillWidth: true
                                implicitHeight: 36
                                color: "#F4F5F8"
                                font.pixelSize: 13
                                leftPadding: 12
                                background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                            }
                        }

                        ColumnLayout {
                            spacing: 4
                            Text { text: "Mod Loader"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            RowLayout {
                                spacing: 6
                                Repeater {
                                    model: ["Vanilla", "Fabric", "Quilt"]
                                    delegate: TactileButton {
                                        text: modelData
                                        variant: homeRoot.inlineLoader === modelData ? "primary" : "ghost"
                                        implicitHeight: 36
                                        onClicked: homeRoot.inlineLoader = modelData
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Allocated Memory (RAM)"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                        Text { text: Math.round(ramInlineSlider.value) + " MB"; color: "#FFA44F"; font.family: "Consolas"; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    Slider {
                        id: ramInlineSlider
                        Layout.fillWidth: true
                        from: 1024; to: 16384; stepSize: 512
                    }

                    Text { text: "Java Runtime Override (blank = automatic per-MC-version matching)"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                    TextField {
                        id: javaInlineEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        placeholderText: "Auto-select compatible Java runtime (or click a detected JDK below)"
                        placeholderTextColor: "#62687A"
                        color: "#F4F5F8"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        leftPadding: 12
                        background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: blaze.javaRuntimes
                            delegate: TactileButton {
                                text: modelData.label
                                variant: javaInlineEdit.text === modelData.path ? "primary" : "ghost"
                                fontSize: 11
                                implicitHeight: 28
                                onClicked: javaInlineEdit.text = modelData.path
                            }
                        }
                    }

                    Text { text: "Custom JVM Arguments"; color: "#AEB5C6"; font.pixelSize: 12; font.weight: Font.DemiBold }
                    TextField {
                        id: jvmInlineEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        placeholderText: "-XX:+UnlockExperimentalVMOptions"
                        placeholderTextColor: "#62687A"
                        color: "#F4F5F8"
                        font.family: "Consolas"
                        font.pixelSize: 12
                        leftPadding: 12
                        background: Rectangle { radius: 8; color: "#101217"; border.color: "#282C3A"; border.width: 1 }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 10

                        TactileButton {
                            text: "Pre/Post Hooks & JDWP Debug..."
                            variant: "ghost"
                            implicitHeight: 36
                            onClicked: homeRoot.requestAdvancedModal("commands")
                        }

                        TactileButton {
                            text: "Verify & Repair Game Files"
                            variant: "ghost"
                            enabledButton: !blaze.isBusy && !blaze.isRunning
                            implicitHeight: 36
                            onClicked: blaze.prepareSelectedAgain()
                        }

                        TactileButton {
                            visible: !homeRoot.confirmingDelete && blaze.instances.length > 1
                            text: "Delete Instance"
                            variant: "danger"
                            implicitHeight: 36
                            onClicked: homeRoot.confirmingDelete = true
                        }

                        TactileButton {
                            visible: homeRoot.confirmingDelete
                            text: "Confirm Delete?"
                            variant: "danger"
                            implicitHeight: 36
                            onClicked: {
                                homeRoot.confirmingDelete = false
                                blaze.deleteInstance(blaze.selectedId)
                                homeRoot.activeSubTab = "instances"
                            }
                        }

                        Item { Layout.fillWidth: true }

                        TactileButton {
                            text: "Save Instance Settings"
                            variant: "primary"
                            implicitWidth: 184
                            implicitHeight: 38
                            onClicked: {
                                var cur = blaze.selectedInstanceConfig
                                cur.name = instNameEdit.text
                                cur.loader = homeRoot.inlineLoader
                                cur.ramMb = Math.round(ramInlineSlider.value)
                                cur.javaPathOverride = javaInlineEdit.text
                                cur.extraJvmArgs = jvmInlineEdit.text
                                blaze.saveInstanceSettings(cur)
                            }
                        }
                    }
                }
            }

            Item { implicitHeight: 20 }
        }
    }
}
