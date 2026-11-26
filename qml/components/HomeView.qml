import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: homeRoot
    color: "#111318"

    signal requestNewInstance()
    signal requestOpenTab(string tabId)
    signal requestBrowseHub(string projectType)
    signal requestAdvancedModal(string section)

    property string activeSubTab: "instances"
    property bool confirmingDelete: false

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

    // Beveled OreUI Sub-Tab Button
    component SubTabPill: Rectangle {
        id: stp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool activePill: homeRoot.activeSubTab === tabId

        implicitWidth: stpRow.implicitWidth + 28
        implicitHeight: 36
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: stp.activePill ? "#261910" : (stpMouse.containsMouse ? "#1D2230" : "#151822")
            border.width: 1
            border.color: stp.activePill ? "#FF8A24" : (stpMouse.containsMouse ? "#384056" : "#262B3B")

            Rectangle {
                visible: stp.activePill
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: "#FF8A24"
            }
        }

        RowLayout {
            id: stpRow
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: stp.label
                color: stp.activePill ? "#FFB067" : (stpMouse.containsMouse ? "#FFFFFF" : "#A6AEBF")
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
                font.weight: Font.Normal
                font.hintingPreference: Font.PreferFullHinting
            }

            Rectangle {
                visible: stp.badgeCount >= 0
                color: stp.activePill ? "#DF6214" : "#232836"
                border.width: 1
                border.color: stp.activePill ? "#FFA45C" : "#32384A"
                implicitWidth: Math.max(20, bTxt.implicitWidth + 10)
                implicitHeight: 18
                Text {
                    id: bTxt
                    anchors.centerIn: parent
                    text: String(stp.badgeCount)
                    color: "#FFFFFF"
                    font.family: blaze.monoFontFamily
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

    // Reusable Beveled Text Input Background
    component OreFieldBg: Rectangle {
        property bool focused: false
        color: "#050608"
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: "#0E1016"
            border.width: 1
            border.color: parent.focused ? "#FF8A24" : "#282E3E"
        }
    }

    // Reusable Inline Content Manager (Mods / Resource Packs / Shader Packs)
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
                implicitHeight: 38
                placeholderText: "Filter installed " + ipm.category + "..."
                placeholderTextColor: "#666D7E"
                color: "#F4F5F8"
                font.family: blaze.monoFontFamily
                font.pixelSize: 12
                leftPadding: 14
                background: OreFieldBg { focused: localFilter.activeFocus }
            }

            TactileButton {
                text: "+ Browse Hub"
                variant: "primary"
                implicitHeight: 38
                onClicked: homeRoot.requestBrowseHub(ipm.hubType)
            }

            TactileButton {
                text: ipm.category === "mods" ? "Add .jar" : "Add .zip"
                variant: "ghost"
                implicitHeight: 38
                onClicked: {
                    localDropFileDlg.targetCategory = ipm.category
                    localDropFileDlg.open()
                }
            }

            TactileButton {
                text: "Open Folder"
                variant: "ghost"
                implicitHeight: 38
                onClicked: blaze.openInstanceSubfolder(ipm.category)
            }
        }

        // Sharp OreUI Drop Zone + Items List
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(200, packRepeaterCol.implicitHeight + 28)
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: dropArea.containsDrag ? "#221811" : "#151821"
                border.width: 1
                border.color: dropArea.containsDrag ? "#FF8A24" : "#262B3A"
            }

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
                anchors.margins: 14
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
                        implicitHeight: 52
                        color: "#050608"
                        opacity: modelData.enabled ? 1.0 : 0.62

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#1B1F2B"
                            border.width: 1
                            border.color: modelData.enabled ? "#2F3649" : "#222634"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            // Crisp OreUI Voxel Toggle Switch
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                color: "#050608"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: modelData.enabled ? "#1FA347" : "#232836"
                                    border.width: 1
                                    border.color: modelData.enabled ? "#5CE083" : "#343B4E"
                                }

                                Rectangle {
                                    x: modelData.enabled ? parent.width - width - 4 : 4
                                    y: 4
                                    width: 16
                                    height: 16
                                    color: "#FFFFFF"
                                    border.color: "#050608"
                                    border.width: 1
                                    Behavior on x { NumberAnimation { duration: 100; easing.type: Easing.OutQuad } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.toggleContentItem(ipm.category, modelData.fileName)
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: modelData.displayName
                                    color: "#F4F5F8"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                    font.hintingPreference: Font.PreferFullHinting
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.enabled ? "ENABLED" : "DISABLED") + "  |  " + modelData.sizeLabel
                                    color: modelData.enabled ? "#68E394" : "#8A91A4"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 11
                                implicitHeight: 32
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
                    color: "#D0D6E4"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Drag and drop files here, or browse Modrinth and CurseForge in one click."
                    color: "#7E869A"
                    font.family: "Segoe UI"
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
            spacing: 16

            // =================================================================
            // 1. SIGNATURE BLAZE OREUI HERO BANNER (Volcanic Basalt + Horizon Controls)
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 218
                color: "#050608"
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#151821"
                    border.width: 1
                    border.color: "#2C3244"

                    // Top inner specular highlight edge
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 2
                        color: "#363E54"
                    }

                    // Crisp Pixel-Grid Volcanic Horizon Artwork on Right Half
                    Canvas {
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            var w = width
                            var h = height
                            ctx.clearRect(0, 0, w, h)

                            // Stepped horizontal volcanic sky bands on right side
                            var grad = ctx.createRadialGradient(w * 0.78, h * 0.48, 12, w * 0.78, h * 0.48, w * 0.50)
                            grad.addColorStop(0.0, "rgba(255, 138, 36, 0.30)")
                            grad.addColorStop(0.48, "rgba(223, 98, 20, 0.13)")
                            grad.addColorStop(1.0, "rgba(21, 24, 33, 0.0)")
                            ctx.fillStyle = grad
                            ctx.fillRect(0, 0, w, h)

                            // Pixelated square Minecraft sunset sun
                            ctx.fillStyle = "rgba(255, 152, 56, 0.18)"
                            ctx.fillRect(w - 246, 30, 68, 68)
                            ctx.fillStyle = "rgba(255, 196, 102, 0.34)"
                            ctx.fillRect(w - 234, 42, 44, 44)

                            // Pixel cloud strips
                            ctx.fillStyle = "rgba(255, 168, 88, 0.12)"
                            ctx.fillRect(w - 360, 38, 64, 10)
                            ctx.fillRect(w - 344, 28, 32, 10)
                            ctx.fillRect(w - 138, 52, 56, 10)

                            // Far stepped basalt ridge
                            var px = 12
                            ctx.fillStyle = "#1D212E"
                            for (var x1 = Math.floor(w * 0.38); x1 < w; x1 += px) {
                                var i1 = Math.floor(x1 / px)
                                var bh1 = Math.floor(3 + 2.4 * Math.sin(i1 * 0.24) + 1.5 * Math.cos(i1 * 0.41))
                                ctx.fillRect(x1, h - bh1 * px, px, bh1 * px)
                            }

                            // Foreground dark obsidian ridge
                            ctx.fillStyle = "#10131B"
                            for (var x2 = Math.floor(w * 0.48); x2 < w; x2 += px) {
                                var i2 = Math.floor(x2 / px)
                                var bh2 = Math.floor(1.8 + 1.5 * Math.cos(i2 * 0.33))
                                ctx.fillRect(x2, h - bh2 * px, px, bh2 * px)
                            }

                            // Floating pixel Blaze sparks
                            ctx.fillStyle = "rgba(255, 174, 84, 0.55)"
                            var sparks = [[0.64, 0.30], [0.71, 0.56], [0.85, 0.24], [0.91, 0.48], [0.76, 0.18]]
                            for (var s = 0; s < sparks.length; ++s) {
                                ctx.fillRect(Math.floor(w * sparks[s][0]), Math.floor(h * sparks[s][1]), 6, 6)
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 24
                        anchors.rightMargin: 24
                        anchors.topMargin: 20
                        anchors.bottomMargin: 20
                        spacing: 10

                        // Top Voxel Status Badges + Quick Instance Utilities
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                color: "#050608"
                                implicitWidth: rdyRow.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: blaze.isRunning ? "#11291A" : "#1B1F2B"
                                    border.width: 1
                                    border.color: blaze.isRunning ? "#29D66B" : "#30374B"
                                }
                                RowLayout {
                                    id: rdyRow
                                    anchors.centerIn: parent
                                    spacing: 8
                                    Rectangle {
                                        width: 8; height: 8
                                        color: blaze.isRunning ? "#2AE86E" : (blaze.isBusy ? "#FF9838" : "#2AE86E")
                                    }
                                    Text {
                                        text: blaze.isRunning ? "PLAYING NOW" : (blaze.isBusy ? "PREPARING" : "READY TO PLAY")
                                        color: "#F0F2F7"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                        font.hintingPreference: Font.PreferFullHinting
                                    }
                                }
                            }

                            Rectangle {
                                color: "#050608"
                                implicitWidth: ldrLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#261910"
                                    border.width: 1
                                    border.color: "#88FF8A24"
                                }
                                Text {
                                    id: ldrLbl
                                    anchors.centerIn: parent
                                    text: (blaze.selectedLoader + " " + blaze.selectedVersion).toUpperCase()
                                    color: "#FFB36B"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                    font.hintingPreference: Font.PreferFullHinting
                                }
                            }

                            Rectangle {
                                color: "#050608"
                                implicitWidth: ramLbl.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#191D28"
                                    border.width: 1
                                    border.color: "#2E3547"
                                }
                                Text {
                                    id: ramLbl
                                    anchors.centerIn: parent
                                    text: (blaze.selectedRamMb / 1024).toFixed(1) + " GB RAM"
                                    color: "#C4CCDE"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }

                            Item { Layout.fillWidth: true }

                            TactileButton {
                                text: "Shortcut"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 32
                                onClicked: blaze.createDesktopShortcut(blaze.selectedId)
                            }

                            TactileButton {
                                text: "Export .zip"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 32
                                onClicked: homeRoot.requestAdvancedModal("export")
                            }

                            TactileButton {
                                text: "Folder"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 32
                                onClicked: blaze.openInstanceFolder(blaze.selectedId)
                            }
                        }

                        // Hero Instance Title (Authentic Mojang Pixel Font at 24px = 3x3 exact pixel scale!)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Text {
                                text: blaze.selectedName
                                color: "#FFFFFF"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 24
                                font.weight: Font.Normal
                                font.hintingPreference: Font.PreferFullHinting
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: blaze.instanceMods.length + (blaze.instanceMods.length === 1 ? " mod" : " mods") +
                                      "  |  " + blaze.instanceResourcePacks.length + " resource packs" +
                                      "  |  Last played: " + blaze.selectedLastPlayed
                                color: "#9DA5B8"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Sharp Voxel Progress Bar when Preparing
                        Rectangle {
                            visible: blaze.isBusy
                            Layout.fillWidth: true
                            height: 10
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                color: "#0F1219"
                                Rectangle {
                                    width: parent.width * (blaze.progressPercent / 100.0)
                                    height: parent.height
                                    color: "#FF8A24"
                                    Behavior on width { NumberAnimation { duration: 120 } }
                                }
                            }
                        }

                        // Bottom Action Bar: Secondary Actions Left | Stacked VERSION OreComboBox + Chunky Play Right!
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            TactileButton {
                                text: "+ Add Mods"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 42
                                onClicked: homeRoot.requestBrowseHub("mod")
                            }

                            TactileButton {
                                text: "Duplicate"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 42
                                onClicked: blaze.duplicateInstance(blaze.selectedId)
                            }

                            TactileButton {
                                text: "Hooks & Debug"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 42
                                onClicked: homeRoot.requestAdvancedModal("commands")
                            }

                            TactileButton {
                                text: "Host a server"
                                variant: "link"
                                fontSize: 11
                                onClicked: homeRoot.requestOpenTab("servers")
                            }

                            Item { Layout.fillWidth: true }

                            // Exact Horizon / OreUI Stacked Two-Line VERSION Dropdown
                            OreComboBox {
                                id: heroVerCombo
                                Layout.preferredWidth: 224
                                implicitHeight: 48
                                enabled: !blaze.isBusy && !blaze.isRunning
                                label: "VERSION"
                                displayValue: blaze.selectedLoader.toLowerCase() + "-" + blaze.selectedVersion
                                model: blaze.versionOptions
                                currentIndex: {
                                    var idx = blaze.versionOptions.indexOf(blaze.selectedVersion)
                                    return idx >= 0 ? idx : 0
                                }
                                onActivated: function(index) {
                                    if (index >= 0 && index < blaze.versionOptions.length)
                                        blaze.changeSelectedVersion(blaze.versionOptions[index])
                                }
                            }

                            // Chunky Beveled In-Game Play Button
                            TactileButton {
                                Layout.preferredWidth: 176
                                implicitHeight: 48
                                text: blaze.isRunning ? "Stop" : (blaze.isBusy ? "Cancel" : "Play")
                                variant: (blaze.isRunning || blaze.isBusy) ? "danger" : "emerald"
                                fontSize: 16
                                showPlayTriangle: !blaze.isRunning && !blaze.isBusy
                                onClicked: blaze.playSelected()
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 2. INLINE WORKSPACE NAVIGATION TABS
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
                    fontSize: 11
                    implicitHeight: 36
                    onClicked: homeRoot.requestNewInstance()
                }
            }

            // =================================================================
            // SUB-TAB A: ALL INSTANCES BEVELED VOXEL GRID
            // =================================================================
            GridLayout {
                visible: homeRoot.activeSubTab === "instances"
                Layout.fillWidth: true
                columns: Math.max(2, Math.floor((pageScroll.availableWidth - 48) / 320))
                columnSpacing: 14
                rowSpacing: 14

                Repeater {
                    model: blaze.instances
                    delegate: Rectangle {
                        id: icard
                        Layout.fillWidth: true
                        implicitHeight: 118
                        color: "#050608"
                        readonly property bool isSel: Boolean(modelData.selected)
                        readonly property bool isRun: Boolean(modelData.running)

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: icard.isSel
                                   ? "#211913"
                                   : (icardHover.containsMouse ? "#1C202C" : "#161922")
                            border.width: icard.isSel ? 2 : 1
                            border.color: icard.isRun
                                          ? "#2AE86E"
                                          : (icard.isSel ? "#FF8A24" : (icardHover.containsMouse ? "#3A4258" : "#272C3C"))
                            Behavior on color { ColorAnimation { duration: 100 } }
                        }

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
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                VoxelIcon { loaderName: modelData.loader || "Vanilla" }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    Text {
                                        text: modelData.name
                                        color: "#F4F5F8"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        font.hintingPreference: Font.PreferFullHinting
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: (modelData.loader || "Vanilla") + " " + modelData.mcVersion +
                                              "  |  " + (modelData.ramMb / 1024).toFixed(1) + " GB"
                                        color: "#9AA2B5"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                TactileButton {
                                    text: icard.isRun ? "Stop" : "Play"
                                    variant: icard.isRun ? "danger" : (icard.isSel ? "emerald" : "ghost")
                                    fontSize: 11
                                    implicitWidth: 82
                                    implicitHeight: 36
                                    onClicked: blaze.playInstance(modelData.id)
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                Text {
                                    text: modelData.lastPlayed || "Ready"
                                    color: "#72798C"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                TactileButton {
                                    text: "Mods..."
                                    variant: "link"
                                    fontSize: 10
                                    onClicked: {
                                        blaze.selectInstance(modelData.id)
                                        blaze.refreshInstanceContent()
                                        homeRoot.activeSubTab = "mods"
                                    }
                                }

                                TactileButton {
                                    text: "Shortcut"
                                    variant: "link"
                                    fontSize: 10
                                    onClicked: blaze.createDesktopShortcut(modelData.id)
                                }

                                TactileButton {
                                    text: "Open folder"
                                    variant: "link"
                                    fontSize: 10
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
                implicitHeight: inlineSetCol.implicitHeight + 40
                color: "#050608"

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#161922"
                    border.width: 1
                    border.color: "#282E3E"
                }

                ColumnLayout {
                    id: inlineSetCol
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 5
                            Text { text: "INSTANCE NAME"; color: "#9BA3B6"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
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
                        }

                        ColumnLayout {
                            spacing: 5
                            Text { text: "MOD LOADER"; color: "#9BA3B6"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                            RowLayout {
                                spacing: 6
                                Repeater {
                                    model: ["Vanilla", "Fabric", "Quilt"]
                                    delegate: TactileButton {
                                        text: modelData
                                        variant: homeRoot.inlineLoader === modelData ? "primary" : "ghost"
                                        fontSize: 11
                                        implicitHeight: 38
                                        onClicked: homeRoot.inlineLoader = modelData
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "ALLOCATED MEMORY (RAM)"; color: "#9BA3B6"; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                        Text { text: Math.round(ramInlineSlider.value) + " MB"; color: "#FFA44F"; font.family: blaze.monoFontFamily; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    Slider {
                        id: ramInlineSlider
                        Layout.fillWidth: true
                        from: 1024; to: 16384; stepSize: 512
                        background: Rectangle {
                            x: ramInlineSlider.leftPadding
                            y: ramInlineSlider.topPadding + ramInlineSlider.availableHeight / 2 - 5
                            width: ramInlineSlider.availableWidth
                            height: 10
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                color: "#0E1016"
                                Rectangle {
                                    width: ramInlineSlider.visualPosition * parent.width
                                    height: parent.height
                                    color: "#DF6214"
                                }
                            }
                        }
                        handle: Rectangle {
                            x: ramInlineSlider.leftPadding + ramInlineSlider.visualPosition * (ramInlineSlider.availableWidth - width)
                            y: ramInlineSlider.topPadding + ramInlineSlider.availableHeight / 2 - height / 2
                            implicitWidth: 14; implicitHeight: 22
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: "#F4F5F8"; border.color: "#FF8A24"; border.width: 1
                            }
                        }
                    }

                    Text { text: "JAVA RUNTIME OVERRIDE (BLANK = AUTOMATIC MATCHING)"; color: "#9BA3B6"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: javaInlineEdit
                        Layout.fillWidth: true
                        implicitHeight: 38
                        placeholderText: "Auto-select compatible Java runtime (or pick a detected JDK below)"
                        placeholderTextColor: "#62687A"
                        color: "#F4F5F8"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        background: OreFieldBg { focused: javaInlineEdit.activeFocus }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: blaze.javaRuntimes
                            delegate: TactileButton {
                                text: modelData.label
                                variant: javaInlineEdit.text === modelData.path ? "primary" : "ghost"
                                pixelFont: false
                                fontSize: 11
                                implicitHeight: 30
                                onClicked: javaInlineEdit.text = modelData.path
                            }
                        }
                    }

                    Text { text: "CUSTOM JVM ARGUMENTS"; color: "#9BA3B6"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: jvmInlineEdit
                        Layout.fillWidth: true
                        implicitHeight: 38
                        placeholderText: "-XX:+UnlockExperimentalVMOptions"
                        placeholderTextColor: "#62687A"
                        color: "#F4F5F8"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        background: OreFieldBg { focused: jvmInlineEdit.activeFocus }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 10

                        TactileButton {
                            text: "Hooks & JDWP..."
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: homeRoot.requestAdvancedModal("commands")
                        }

                        TactileButton {
                            text: "Prepare again"
                            variant: "ghost"
                            fontSize: 11
                            enabledButton: !blaze.isBusy && !blaze.isRunning
                            implicitHeight: 38
                            onClicked: blaze.prepareSelectedAgain()
                        }

                        TactileButton {
                            visible: !homeRoot.confirmingDelete && blaze.instances.length > 1
                            text: "Delete"
                            variant: "danger"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: homeRoot.confirmingDelete = true
                        }

                        TactileButton {
                            visible: homeRoot.confirmingDelete
                            text: "Confirm Delete?"
                            variant: "danger"
                            fontSize: 11
                            implicitHeight: 38
                            onClicked: {
                                homeRoot.confirmingDelete = false
                                blaze.deleteInstance(blaze.selectedId)
                                homeRoot.activeSubTab = "instances"
                            }
                        }

                        Item { Layout.fillWidth: true }

                        TactileButton {
                            text: "Save Settings"
                            variant: "primary"
                            fontSize: 12
                            implicitWidth: 176
                            implicitHeight: 40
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
