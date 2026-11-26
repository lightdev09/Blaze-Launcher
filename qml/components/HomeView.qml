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
    signal requestInstanceSettings(string section)

    // Default directly to Mods workspace (All Instances duplicate grid & Java tab removed)
    property string activeSubTab: "mods"
    property string editingFileRelPath: ""
    property bool creatingFolderInline: false
    property string logSearchQuery: ""
    property bool confirmingHeroDelete: false

    onVisibleChanged: {
        if (visible) {
            blaze.refreshInstanceContent()
            blaze.refreshInstanceFiles()
            blaze.refreshInstanceLogs()
        }
    }

    Connections {
        target: blaze
        function onStateChanged() {
            // Reset inline editor if user switched selected instance
            if (homeRoot.editingFileRelPath.length > 0 && blaze.currentFilesSubpath.length === 0) {
                homeRoot.editingFileRelPath = ""
            }
        }
    }

    FileDialog {
        id: localDropFileDlg
        property string targetCategory: "mods"
        title: "Add File to Instance"
        nameFilters: targetCategory === "mods" ? ["Minecraft Mods (*.jar)", "All files (*)"] : ["Packs (*.zip)", "All files (*)"]
        onAccepted: blaze.importLocalContentFile(targetCategory, selectedFile.toString())
    }

    FileDialog {
        id: fileManagerImportDlg
        title: "Import File into Current Folder"
        nameFilters: ["All files (*)"]
        onAccepted: blaze.importFileToCurrentDir(selectedFile.toString())
    }

    // Beveled OreUI Sub-Tab Button (Optically Centered Text + Badge)
    component SubTabPill: Rectangle {
        id: stp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool activePill: homeRoot.activeSubTab === tabId

        implicitWidth: stpRow.implicitWidth + 28
        implicitHeight: 38
        color: "#050608"

        Rectangle {
            id: pillInner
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
                    Layout.alignment: Qt.AlignVCenter
                    topPadding: 1
                }

                Rectangle {
                    visible: stp.badgeCount >= 0
                    Layout.alignment: Qt.AlignVCenter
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
        }

        MouseArea {
            id: stpMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                homeRoot.editingFileRelPath = ""
                if (stp.tabId === "files") blaze.refreshInstanceFiles()
                else if (stp.tabId === "logs") blaze.refreshInstanceLogs()
                else blaze.refreshInstanceContent()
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

    // Reusable Beveled Three-Dots Menu Row
    component MenuRowItem: Rectangle {
        id: mri
        property string label: ""
        property bool dangerItem: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 34
        color: mriHover.containsMouse ? (dangerItem ? "#2B1418" : "#261910") : "#141720"
        border.width: mriHover.containsMouse ? 1 : 0
        border.color: dangerItem ? "#C62D39" : "#77FF8A24"

        Rectangle {
            visible: mriHover.containsMouse
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 3
            color: mri.dangerItem ? "#FF6E7A" : "#FF8A24"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            text: mri.label
            color: mri.dangerItem
                   ? (mriHover.containsMouse ? "#FF9AA2" : "#F26D78")
                   : (mriHover.containsMouse ? "#FFFFFF" : "#DCE2F0")
            font.family: blaze.pixelFontFamily
            font.pixelSize: 10
            font.hintingPreference: Font.PreferFullHinting
            topPadding: 1
        }

        MouseArea {
            id: mriHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mri.triggered()
        }
    }

    // Reusable Inline Content Manager (Mods / Resource Packs / Shaders)
    // Rule: Show search bar ONLY when itemsList.length > 0 ("No mods, nothing to search, no search bar")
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
                visible: ipm.itemsList.length > 0
                Layout.fillWidth: true
                implicitHeight: 38
                placeholderText: "Search installed " + ipm.category + "..."
                placeholderTextColor: "#666D7E"
                color: "#F4F5F8"
                font.family: blaze.monoFontFamily
                font.pixelSize: 12
                leftPadding: 14
                background: OreFieldBg { focused: localFilter.activeFocus }
            }

            Item {
                visible: ipm.itemsList.length === 0
                Layout.fillWidth: true
            }

            TactileButton {
                text: "Browse Hub"
                iconKind: "plus"
                variant: "primary"
                fontSize: 11
                implicitHeight: 38
                onClicked: homeRoot.requestBrowseHub(ipm.hubType)
            }

            TactileButton {
                text: ipm.category === "mods" ? "Add .jar" : "Add .zip"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 38
                onClicked: {
                    localDropFileDlg.targetCategory = ipm.category
                    localDropFileDlg.open()
                }
            }

            TactileButton {
                text: "Folder"
                iconKind: "folder"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 38
                onClicked: blaze.openInstanceSubfolder(ipm.category)
            }
        }

        // Sharp OreUI Drop Zone + Items List
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: Math.max(240, packRepeaterCol.implicitHeight + 28)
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
                visible: ipm.itemsList.length > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 6

                Repeater {
                    model: {
                        var q = localFilter.text.trim().toLowerCase()
                        if (q.length === 0 || ipm.itemsList.length === 0) return ipm.itemsList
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
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: ipm.emptyHint
                    color: "#D0D6E4"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Drag and drop files here, or browse Modrinth and CurseForge."
                    color: "#7E869A"
                    font.family: "Segoe UI"
                    font.pixelSize: 12
                }
                TactileButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Browse Modrinth & CurseForge"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: homeRoot.requestBrowseHub(ipm.hubType)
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
            // 1. EXPANDED BLAZE HERO BANNER (Zero Overlap, Playtime, Settings + Three Dots)
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 248
                color: "#050608"
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#151821"
                    border.width: 1
                    border.color: "#2C3244"

                    // Optional User Custom Banner Image
                    Image {
                        visible: blaze.selectedBannerUrl.length > 0
                        anchors.fill: parent
                        anchors.margins: 1
                        source: blaze.selectedBannerUrl
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                    }

                    // Readability vignette over custom banner
                    Rectangle {
                        visible: blaze.selectedBannerUrl.length > 0
                        anchors.fill: parent
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#DE10131B" }
                            GradientStop { position: 0.55; color: "#A812151E" }
                            GradientStop { position: 1.0; color: "#7812151E" }
                        }
                    }

                    // Default Stepped Volcanic Horizon Artwork when no custom banner is set
                    Canvas {
                        visible: blaze.selectedBannerUrl.length === 0
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            var w = width
                            var h = height
                            ctx.clearRect(0, 0, w, h)

                            var grad = ctx.createRadialGradient(w * 0.78, h * 0.48, 12, w * 0.78, h * 0.48, w * 0.52)
                            grad.addColorStop(0.0, "rgba(255, 138, 36, 0.30)")
                            grad.addColorStop(0.48, "rgba(223, 98, 20, 0.13)")
                            grad.addColorStop(1.0, "rgba(21, 24, 33, 0.0)")
                            ctx.fillStyle = grad
                            ctx.fillRect(0, 0, w, h)

                            ctx.fillStyle = "rgba(255, 152, 56, 0.18)"
                            ctx.fillRect(w - 256, 36, 72, 72)
                            ctx.fillStyle = "rgba(255, 196, 102, 0.34)"
                            ctx.fillRect(w - 244, 48, 48, 48)

                            ctx.fillStyle = "rgba(255, 168, 88, 0.12)"
                            ctx.fillRect(w - 370, 44, 64, 10)
                            ctx.fillRect(w - 354, 34, 32, 10)
                            ctx.fillRect(w - 144, 58, 56, 10)

                            var px = 12
                            ctx.fillStyle = "#1D212E"
                            for (var x1 = Math.floor(w * 0.38); x1 < w; x1 += px) {
                                var i1 = Math.floor(x1 / px)
                                var bh1 = Math.floor(3 + 2.4 * Math.sin(i1 * 0.24) + 1.5 * Math.cos(i1 * 0.41))
                                ctx.fillRect(x1, h - bh1 * px, px, bh1 * px)
                            }

                            ctx.fillStyle = "#10131B"
                            for (var x2 = Math.floor(w * 0.48); x2 < w; x2 += px) {
                                var i2 = Math.floor(x2 / px)
                                var bh2 = Math.floor(1.8 + 1.5 * Math.cos(i2 * 0.33))
                                ctx.fillRect(x2, h - bh2 * px, px, bh2 * px)
                            }

                            ctx.fillStyle = "rgba(255, 174, 84, 0.55)"
                            var sparks = [[0.64, 0.30], [0.71, 0.56], [0.85, 0.24], [0.91, 0.48], [0.76, 0.18]]
                            for (var s = 0; s < sparks.length; ++s) {
                                ctx.fillRect(Math.floor(w * sparks[s][0]), Math.floor(h * sparks[s][1]), 6, 6)
                            }
                        }
                    }

                    // Top inner specular highlight edge
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 2
                        color: "#363E54"
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 26
                        anchors.rightMargin: 26
                        anchors.topMargin: 22
                        anchors.bottomMargin: 22
                        spacing: 14

                        // Row 1: Loader + RAM Badges Left | Modrinth-Style [Settings] + [...] Right!
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            // Live Running / Preparing Badge ONLY when active ("READY TO PLAY" pill removed!)
                            Rectangle {
                                visible: blaze.isRunning || blaze.isBusy
                                color: "#050608"
                                implicitWidth: runRow.implicitWidth + 22
                                implicitHeight: 28
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: blaze.isRunning ? "#11291A" : "#261910"
                                    border.width: 1
                                    border.color: blaze.isRunning ? "#29D66B" : "#FF8A24"
                                }
                                RowLayout {
                                    id: runRow
                                    anchors.centerIn: parent
                                    spacing: 8
                                    Rectangle {
                                        width: 8; height: 8
                                        color: blaze.isRunning ? "#2AE86E" : "#FF9838"
                                    }
                                    Text {
                                        text: blaze.isRunning ? "PLAYING NOW" : "PREPARING"
                                        color: "#F0F2F7"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                        topPadding: 1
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
                                    topPadding: 1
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

                            // Collapsed Modrinth-Style [ Settings ] + [ ... ] Buttons!
                            TactileButton {
                                text: "Settings"
                                iconKind: "gear"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 38
                                onClicked: homeRoot.requestInstanceSettings("general")
                            }

                            Item {
                                implicitWidth: 38
                                implicitHeight: 38

                                TactileButton {
                                    id: threeDotsBtn
                                    anchors.fill: parent
                                    text: ""
                                    iconKind: "dots"
                                    variant: "ghost"
                                    implicitHeight: 38
                                    onClicked: {
                                        homeRoot.confirmingHeroDelete = false
                                        moreActionsPopup.open()
                                    }
                                }

                                Popup {
                                    id: moreActionsPopup
                                    x: threeDotsBtn.width - width
                                    y: threeDotsBtn.height + 4
                                    width: 236
                                    padding: 6
                                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                                    background: Rectangle {
                                        color: "#050608"
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            color: "#141720"
                                            border.color: "#343B50"
                                            border.width: 1
                                        }
                                    }

                                    contentItem: ColumnLayout {
                                        spacing: 2

                                        MenuRowItem {
                                            label: "+ Add Content (Hub)"
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestBrowseHub("mod") }
                                        }
                                        MenuRowItem {
                                            label: "Open Instance Folder"
                                            onTriggered: { moreActionsPopup.close(); blaze.openInstanceFolder(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Create Desktop Shortcut"
                                            onTriggered: { moreActionsPopup.close(); blaze.createDesktopShortcut(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Duplicate Instance"
                                            onTriggered: { moreActionsPopup.close(); blaze.duplicateInstance(blaze.selectedId) }
                                        }
                                        MenuRowItem {
                                            label: "Export Portable .zip..."
                                            onTriggered: { moreActionsPopup.close(); homeRoot.requestInstanceSettings("general") }
                                        }
                                        MenuRowItem {
                                            label: "Verify / Reinstall Files"
                                            onTriggered: { moreActionsPopup.close(); blaze.reinstallOrSwitchModpack("") }
                                        }
                                        Rectangle { Layout.fillWidth: true; height: 1; color: "#262B3A"; Layout.topMargin: 2; Layout.bottomMargin: 2 }
                                        MenuRowItem {
                                            visible: blaze.instances.length > 1 && !homeRoot.confirmingHeroDelete
                                            label: "Delete Instance"
                                            dangerItem: true
                                            onTriggered: homeRoot.confirmingHeroDelete = true
                                        }
                                        MenuRowItem {
                                            visible: blaze.instances.length > 1 && homeRoot.confirmingHeroDelete
                                            label: "Confirm Delete?"
                                            dangerItem: true
                                            onTriggered: {
                                                homeRoot.confirmingHeroDelete = false
                                                moreActionsPopup.close()
                                                blaze.deleteInstance(blaze.selectedId)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Row 2: Instance Icon + Generously Spaced Title & Playtime/Last-Played Subtitle (ZERO overlap!)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                Layout.preferredWidth: 54
                                Layout.preferredHeight: 54
                                Layout.alignment: Qt.AlignVCenter
                                color: "#050608"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#1B1F2B"
                                    border.color: "#343C52"
                                    border.width: 1

                                    Image {
                                        anchors.centerIn: parent
                                        width: 40
                                        height: 40
                                        source: blaze.selectedIconUrl
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 8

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
                                          "  |  " + blaze.selectedPlayTime +
                                          "  |  Last played: " + blaze.selectedLastPlayed
                                    color: "#A6AEBF"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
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

                        // Row 3: Clean Bottom Action Bar -> Stacked VERSION OreComboBox + Chunky Play Right!
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                visible: blaze.isBusy
                                text: blaze.statusText
                                color: "#FFCA99"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Item {
                                visible: !blaze.isBusy
                                Layout.fillWidth: true
                            }

                            OreComboBox {
                                id: heroVerCombo
                                Layout.preferredWidth: 228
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

                            TactileButton {
                                Layout.preferredWidth: 178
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
            // 2. MODRINTH-STYLE INSTANCE WORKSPACE TABS (Mods, Resource Packs, Shaders, Files, Logs)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SubTabPill { tabId: "mods";          label: "Mods";           badgeCount: blaze.instanceMods.length }
                SubTabPill { tabId: "resourcepacks"; label: "Resource Packs"; badgeCount: blaze.instanceResourcePacks.length }
                SubTabPill { tabId: "shaderpacks";   label: "Shaders";        badgeCount: blaze.instanceShaderPacks.length }
                SubTabPill { tabId: "files";         label: "Files";          badgeCount: -1 }
                SubTabPill { tabId: "logs";          label: "Logs";           badgeCount: -1 }

                Item { Layout.fillWidth: true }
            }

            // =================================================================
            // SUB-TABS 1/2/3: MODS, RESOURCE PACKS, SHADERS (With Conditional Search Bar!)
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
            // SUB-TAB 4: BUILT-IN INSTANCE FILE MANAGER (.minecraft)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "files"
                Layout.fillWidth: true
                spacing: 10

                // File Manager Toolbar / Breadcrumb
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length === 0
                        text: "Up"
                        variant: "ghost"
                        fontSize: 11
                        enabledButton: blaze.currentFilesSubpath.length > 0
                        implicitHeight: 36
                        onClicked: blaze.navigateFilesUp()
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length > 0
                        text: "Back to Files"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 36
                        onClicked: homeRoot.editingFileRelPath = ""
                    }

                    // Current Path Breadcrumb Box
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        color: "#050608"

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#0E1016"
                            border.color: "#282E3E"
                            border.width: 1
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            text: homeRoot.editingFileRelPath.length > 0
                                  ? (".minecraft / " + homeRoot.editingFileRelPath)
                                  : (".minecraft" + (blaze.currentFilesSubpath.length > 0 ? (" / " + blaze.currentFilesSubpath) : ""))
                            color: "#DCE2F0"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            elide: Text.ElideMiddle
                        }
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length > 0
                        text: "Save File"
                        variant: "primary"
                        fontSize: 11
                        implicitHeight: 36
                        onClicked: blaze.saveInstanceTextFile(homeRoot.editingFileRelPath, inlineFileEditor.text)
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length === 0
                        text: "New Folder"
                        iconKind: "plus"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: {
                            newFolderNameEdit.text = ""
                            homeRoot.creatingFolderInline = !homeRoot.creatingFolderInline
                        }
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length === 0
                        text: "Import File"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: fileManagerImportDlg.open()
                    }

                    TactileButton {
                        visible: homeRoot.editingFileRelPath.length === 0
                        text: "Explorer"
                        iconKind: "folder"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: blaze.revealInstancePath("")
                    }
                }

                // Optional Inline New Folder Input Bar
                RowLayout {
                    visible: homeRoot.creatingFolderInline && homeRoot.editingFileRelPath.length === 0
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: newFolderNameEdit
                        Layout.fillWidth: true
                        implicitHeight: 36
                        placeholderText: "Enter new folder name..."
                        placeholderTextColor: "#666D80"
                        color: "#F4F5F8"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        onAccepted: {
                            if (text.trim().length > 0) {
                                blaze.createInstanceFolder(text)
                                homeRoot.creatingFolderInline = false
                            }
                        }
                        background: OreFieldBg { focused: newFolderNameEdit.activeFocus }
                    }

                    TactileButton {
                        text: "Create"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: {
                            if (newFolderNameEdit.text.trim().length > 0) {
                                blaze.createInstanceFolder(newFolderNameEdit.text)
                                homeRoot.creatingFolderInline = false
                            }
                        }
                    }
                }

                // Inline Text/Config File Editor View
                Rectangle {
                    visible: homeRoot.editingFileRelPath.length > 0
                    Layout.fillWidth: true
                    implicitHeight: 360
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#090B0F"
                        border.color: "#282E3E"
                        border.width: 1
                    }

                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true

                        TextArea {
                            id: inlineFileEditor
                            color: "#E4E8F2"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            selectByMouse: true
                            wrapMode: TextEdit.NoWrap
                            background: null
                        }
                    }
                }

                // Directory & File Listing Table
                Rectangle {
                    visible: homeRoot.editingFileRelPath.length === 0
                    Layout.fillWidth: true
                    implicitHeight: Math.max(240, filesCol.implicitHeight + 24)
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#151821"
                        border.color: "#262B3A"
                        border.width: 1
                    }

                    ColumnLayout {
                        id: filesCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 4

                        Repeater {
                            model: blaze.instanceFiles
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 42
                                color: "#050608"

                                HoverHandler { id: fRowHover }

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: fRowHover.hovered ? "#1F2432" : "#191D28"
                                    border.color: fRowHover.hovered ? "#3A4258" : "#252A3A"
                                    border.width: 1
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 58
                                        Layout.preferredHeight: 20
                                        color: modelData.isDir ? "#281A10" : "#12151E"
                                        border.color: modelData.isDir ? "#88FF8A24" : "#2D3446"
                                        border.width: 1
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.isDir ? "DIR" : (modelData.isEditable ? "TEXT" : "FILE")
                                            color: modelData.isDir ? "#FFB067" : "#9AA2B5"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 9
                                            topPadding: 1
                                        }
                                    }

                                    Text {
                                        text: modelData.name
                                        color: modelData.isDir ? "#FFD0A3" : "#F4F5F8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        font.weight: modelData.isDir ? Font.Bold : Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: (modelData.isDir || modelData.isEditable) ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                if (modelData.isDir) {
                                                    blaze.navigateFiles(modelData.relPath)
                                                } else if (modelData.isEditable) {
                                                    var r = blaze.readInstanceTextFile(modelData.relPath)
                                                    if (r.ok) {
                                                        inlineFileEditor.text = r.content
                                                        homeRoot.editingFileRelPath = modelData.relPath
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        visible: (modelData.modifiedLabel || "").length > 0
                                        text: modelData.modifiedLabel || ""
                                        color: "#727A8E"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                    }

                                    Text {
                                        text: modelData.sizeLabel
                                        color: "#9AA2B5"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        Layout.preferredWidth: 72
                                        horizontalAlignment: Text.AlignRight
                                    }

                                    TactileButton {
                                        visible: modelData.isDir || modelData.isEditable
                                        text: modelData.isDir ? "Open" : "Edit"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitWidth: 68
                                        implicitHeight: 28
                                        onClicked: {
                                            if (modelData.isDir) {
                                                blaze.navigateFiles(modelData.relPath)
                                            } else {
                                                var r = blaze.readInstanceTextFile(modelData.relPath)
                                                if (r.ok) {
                                                    inlineFileEditor.text = r.content
                                                    homeRoot.editingFileRelPath = modelData.relPath
                                                }
                                            }
                                        }
                                    }

                                    TactileButton {
                                        text: "Delete"
                                        variant: "danger"
                                        fontSize: 10
                                        implicitWidth: 72
                                        implicitHeight: 28
                                        onClicked: blaze.deleteInstancePath(modelData.name)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: blaze.instanceFiles.length === 0
                        anchors.centerIn: parent
                        text: "This folder is currently empty."
                        color: "#8E96AA"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            // =================================================================
            // SUB-TAB 5: PER-INSTANCE LOGS VIEWER (Pulls logs/ & crash-reports/ of this instance!)
            // =================================================================
            ColumnLayout {
                visible: homeRoot.activeSubTab === "logs"
                Layout.fillWidth: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    OreComboBox {
                        id: instLogCombo
                        visible: blaze.instanceLogFiles.length > 0
                        Layout.preferredWidth: 260
                        implicitHeight: 42
                        label: ""
                        displayValue: blaze.selectedInstanceLogFile
                        model: blaze.instanceLogFiles
                        currentIndex: Math.max(0, blaze.instanceLogFiles.indexOf(blaze.selectedInstanceLogFile))
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < blaze.instanceLogFiles.length)
                                blaze.selectInstanceLogFile(blaze.instanceLogFiles[idx])
                        }
                    }

                    TextField {
                        id: instLogSearch
                        visible: blaze.instanceLogLines.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 42
                        placeholderText: "Search lines in " + blaze.selectedInstanceLogFile + "..."
                        placeholderTextColor: "#666D80"
                        color: "#F4F5F8"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        leftPadding: 12
                        onTextChanged: homeRoot.logSearchQuery = text
                        background: OreFieldBg { focused: instLogSearch.activeFocus }
                    }

                    Item {
                        visible: blaze.instanceLogLines.length === 0
                        Layout.fillWidth: true
                    }

                    TactileButton {
                        text: "Refresh"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.refreshInstanceLogs()
                    }

                    TactileButton {
                        visible: blaze.instanceLogLines.length > 0
                        text: "Copy"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.copyToClipboard(blaze.instanceLogLines.join("\n"))
                    }

                    TactileButton {
                        text: "logs Folder"
                        iconKind: "folder"
                        variant: "ghost"
                        fontSize: 11
                        implicitHeight: 42
                        onClicked: blaze.openInstanceSubfolder("logs")
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 360
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#090B0F"
                        border.color: "#252A3A"
                        border.width: 1
                    }

                    ListView {
                        id: instLogListView
                        visible: blaze.instanceLogLines.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        spacing: 2
                        model: {
                            var q = homeRoot.logSearchQuery.trim().toLowerCase()
                            if (q.length === 0) return blaze.instanceLogLines
                            var out = []
                            for (var i = 0; i < blaze.instanceLogLines.length; ++i) {
                                if (blaze.instanceLogLines[i].toLowerCase().indexOf(q) >= 0)
                                    out.push(blaze.instanceLogLines[i])
                            }
                            return out
                        }
                        onCountChanged: if (count > 0) positionViewAtEnd()

                        delegate: Text {
                            width: instLogListView.width
                            text: modelData
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
                            color: {
                                if (modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0 || modelData.indexOf("FATAL") >= 0)
                                    return "#FF6E7A"
                                if (modelData.indexOf("WARN") >= 0)
                                    return "#FFCA63"
                                return "#C8CEDE"
                            }
                        }

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    }

                    ColumnLayout {
                        visible: blaze.instanceLogLines.length === 0
                        anchors.centerIn: parent
                        spacing: 8

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "No logs recorded for '" + blaze.selectedName + "' yet."
                            color: "#D0D6E4"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Launch this instance once to generate logs/latest.log."
                            color: "#7E869A"
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                        }
                    }
                }
            }

            Item { implicitHeight: 20 }
        }
    }
}
