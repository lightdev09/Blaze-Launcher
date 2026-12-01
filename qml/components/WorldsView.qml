import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: rootWrap
    color: "#111318"

    signal requestBrowseDatapacks(string instanceId, string worldFolder)

    property string searchQuery: ""
    property string pendingDeleteKey: ""
    property string dpInstanceId: ""
    property string dpInstanceName: ""
    property string dpWorldFolder: ""
    property string dpWorldDisplayName: ""
    property var dpItems: []

    property string bkInstanceId: ""
    property string bkInstanceName: ""
    property string bkWorldFolder: ""
    property string bkWorldDisplayName: ""
    property bool bkInstanceRunning: false
    property string bkConfirmRestoreName: ""
    property var bkItems: []
    property string importTargetInstanceId: ""

    function openWorldDatapacks(instId, instName, worldFolder, worldDisplay) {
        dpInstanceId = instId
        dpInstanceName = instName
        dpWorldFolder = worldFolder
        dpWorldDisplayName = worldDisplay || worldFolder
        dpItems = blaze.listWorldDatapacks(instId, worldFolder)
        worldDatapacksModal.open()
    }

    function openWorldBackups(instId, instName, worldFolder, worldDisplay, isInstRunning) {
        bkInstanceId = instId
        bkInstanceName = instName
        bkWorldFolder = worldFolder
        bkWorldDisplayName = worldDisplay || worldFolder
        bkInstanceRunning = Boolean(isInstRunning)
        bkConfirmRestoreName = ""
        bkItems = blaze.listWorldBackups(instId, worldFolder)
        worldBackupsModal.open()
    }

    Connections {
        target: blaze
        function onDatapacksChanged() {
            if (worldDatapacksModal.opened && rootWrap.dpInstanceId.length > 0 && rootWrap.dpWorldFolder.length > 0) {
                rootWrap.dpItems = blaze.listWorldDatapacks(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
            }
        }
        function onWorldBackupsChanged() {
            if (worldBackupsModal.opened && rootWrap.bkInstanceId.length > 0 && rootWrap.bkWorldFolder.length > 0) {
                rootWrap.bkItems = blaze.listWorldBackups(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
            }
        }
    }

    FileDialog {
        id: worldDpImportDlg
        title: "Add Data Pack (.zip)"
        nameFilters: ["Data Packs (*.zip)", "All files (*)"]
        onAccepted: blaze.importWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, selectedFile.toString())
    }

    FileDialog {
        id: importWorldDlg
        title: "Import Minecraft World (.zip)"
        nameFilters: ["Minecraft World Archive (*.zip)", "All files (*)"]
        onAccepted: {
            if (rootWrap.importTargetInstanceId.length > 0) {
                blaze.importWorldFromFile(rootWrap.importTargetInstanceId, selectedFile.toString())
            }
        }
    }

    FileDialog {
        id: exportWorldDlg
        fileMode: FileDialog.SaveFile
        title: "Export World Archive (.zip)"
        nameFilters: ["World Archive (*.zip)"]
        onAccepted: {
            if (rootWrap.bkInstanceId.length > 0 && rootWrap.bkWorldFolder.length > 0) {
                blaze.exportWorldToFile(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, selectedFile.toString())
            }
        }
    }

    function modeColor(mode) {
        if (mode === "Creative") return "#52AEFF"
        if (mode === "Hardcore") return "#F45B69"
        if (mode === "Adventure") return "#FFB24A"
        return "#2CE574"
    }

    function matchesFilter(group, world) {
        var q = rootWrap.searchQuery.trim().toLowerCase()
        if (q.length === 0) return true
        if ((group.instanceName || "").toLowerCase().indexOf(q) >= 0) return true
        if (world && (world.displayName || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: root.availableWidth - 48
            x: 24
            y: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text {
                        text: "Singleplayer Worlds"
                        color: "#F4F5F8"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 18
                        font.hintingPreference: Font.PreferFullHinting
                    }
                    Text {
                        text: blaze.totalWorldCount + " saved worlds across " + blaze.worldGroups.length + " instances  |  Launch directly into any world."
                        color: "#939AAC"
                        font.family: "Segoe UI"
                        font.pixelSize: 13
                    }
                }

                TextField {
                    id: searchBox
                    Layout.preferredWidth: 250
                    implicitHeight: 38
                    placeholderText: "Filter worlds or instances..."
                    placeholderTextColor: "#666D80"
                    color: "#F4F5F8"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    onTextChanged: rootWrap.searchQuery = text
                    background: Rectangle {
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#0E1016"
                            border.color: searchBox.activeFocus ? blaze.accentBright : "#292F40"
                            border.width: 1
                        }
                    }
                }

                TactileButton {
                    text: "Refresh"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: blaze.refreshWorlds()
                }
            }

            Repeater {
                model: blaze.worldGroups
                delegate: Rectangle {
                    id: groupCard
                    property var grp: modelData
                    property bool expanded: true

                    readonly property var filteredWorlds: {
                        var res = []
                        var list = grp.worlds || []
                        for (var i = 0; i < list.length; ++i) {
                            if (rootWrap.matchesFilter(grp, list[i])) res.push(list[i])
                        }
                        return res
                    }

                    Layout.fillWidth: true
                    implicitHeight: groupCol.implicitHeight + 32
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#161922"
                        border.width: 1
                        border.color: grp.running ? "#2AE86E" : "#282E3E"
                    }

                    ColumnLayout {
                        id: groupCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                color: "#050608"
                                readonly property string instIconUrl: {
                                    var list = blaze.instances || []
                                    for (var i = 0; i < list.length; ++i) {
                                        if (list[i].id === grp.instanceId && list[i].iconUrl) return list[i].iconUrl
                                    }
                                    return "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                }
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: "#1B1F2B"
                                    border.color: "#343C52"
                                    border.width: 1
                                    Image {
                                        anchors.centerIn: parent
                                        width: 28
                                        height: 28
                                        source: parent.parent.instIconUrl
                                        fillMode: Image.PreserveAspectFit
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: grp.instanceName || "Instance"
                                    color: "#F4F5F8"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }
                                Text {
                                    text: (grp.loader || "Vanilla") + " " + (grp.mcVersion || "") + "  |  " +
                                          grp.worldCount + (grp.worldCount === 1 ? " world" : " worlds")
                                    color: "#8E95A8"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                            }

                            TactileButton {
                                text: "Import World..."
                                iconKind: "plus"
                                variant: "ghost"
                                fontSize: 11
                                enabledButton: !blaze.worldsBusy
                                implicitHeight: 34
                                onClicked: {
                                    rootWrap.importTargetInstanceId = grp.instanceId
                                    importWorldDlg.open()
                                }
                            }

                            TactileButton {
                                text: "Saves Folder"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 34
                                onClicked: blaze.openWorldFolder(grp.instanceId, "")
                            }

                            TactileButton {
                                text: groupCard.expanded ? "Collapse" : "Expand"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 34
                                onClicked: groupCard.expanded = !groupCard.expanded
                            }
                        }

                        RowLayout {
                            visible: groupCard.expanded && groupCard.filteredWorlds.length === 0
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "No saved worlds in this instance yet."
                                color: "#788094"
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                            }
                            TactileButton {
                                visible: !blaze.isBusy && !grp.running
                                text: "Launch Instance"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 32
                                onClicked: blaze.playInstance(grp.instanceId)
                            }
                        }

                        ColumnLayout {
                            visible: groupCard.expanded && groupCard.filteredWorlds.length > 0
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: groupCard.filteredWorlds
                                delegate: Rectangle {
                                    id: worldRow
                                    property var w: modelData
                                    readonly property string delKey: w.instanceId + "/" + w.folderName
                                    readonly property bool confirmingDelete: rootWrap.pendingDeleteKey === delKey

                                    Layout.fillWidth: true
                                    implicitHeight: 64
                                    color: "#050608"

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        color: "#1B1F2B"
                                        border.color: "#2E3547"
                                        border.width: 1
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        spacing: 12

                                        Rectangle {
                                            Layout.preferredWidth: 44
                                            Layout.preferredHeight: 44
                                            color: "#050608"
                                            clip: true

                                            Image {
                                                visible: Boolean(w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                source: w.hasIcon ? w.iconUrl : ""
                                                sourceSize: Qt.size(88, 88)
                                                asynchronous: true
                                                smooth: false
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            Column {
                                                visible: !Boolean(w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                Rectangle { width: parent.width; height: 13; color: "#52BA47" }
                                                Rectangle { width: parent.width; height: 27; color: "#6E4C32" }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3
                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: w.displayName || w.folderName
                                                    color: "#F4F5F8"
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    text: (w.gameMode || "Survival").toUpperCase()
                                                    color: rootWrap.modeColor(w.gameMode)
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            Text {
                                                text: "MC " + (w.mcVersion || grp.mcVersion) + "  |  Last played: " + (w.lastPlayed || "Unknown")
                                                color: "#8E96AA"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        TactileButton {
                                            text: "Play"
                                            variant: "emerald"
                                            fontSize: 11
                                            showPlayTriangle: true
                                            enabledButton: !blaze.isBusy && !grp.running
                                            implicitHeight: 36
                                            onClicked: blaze.playWorld(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            text: "Backups"
                                            variant: "ghost"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: rootWrap.openWorldBackups(w.instanceId, grp.instanceName || "Instance", w.folderName, w.displayName || w.folderName, Boolean(grp.running))
                                        }

                                        TactileButton {
                                            text: "Data Packs"
                                            variant: "ghost"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: rootWrap.openWorldDatapacks(w.instanceId, grp.instanceName || "Instance", w.folderName, w.displayName || w.folderName)
                                        }

                                        TactileButton {
                                            text: "Folder"
                                            variant: "ghost"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: blaze.openWorldFolder(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            visible: !worldRow.confirmingDelete
                                            text: "Delete"
                                            variant: "danger"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: rootWrap.pendingDeleteKey = worldRow.delKey
                                        }

                                        TactileButton {
                                            visible: worldRow.confirmingDelete
                                            text: "Confirm?"
                                            variant: "danger"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: {
                                                rootWrap.pendingDeleteKey = ""
                                                blaze.deleteWorld(w.instanceId, w.folderName)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item { implicitHeight: 20 }
        }
    }

    // Per-World Data Packs Manager Popup
    Popup {
        id: worldDatapacksModal
        anchors.centerIn: Overlay.overlay
        width: 620
        height: 500
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 165; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 95; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: "#C8050608" }
        background: Rectangle {
            color: "#050608"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#161922"
                border.color: "#343B50"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Data Packs — " + rootWrap.dpWorldDisplayName
                        color: "#F4F5F8"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: rootWrap.dpInstanceName + "  |  " + rootWrap.dpItems.length +
                              (rootWrap.dpItems.length === 1 ? " data pack" : " data packs")
                        color: "#8E96AA"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: worldDatapacksModal.close()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    text: "Browse Data Packs"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: {
                        worldDatapacksModal.close()
                        rootWrap.requestBrowseDatapacks(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
                    }
                }
                TactileButton {
                    text: "Add .zip..."
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: worldDpImportDlg.open()
                }
                TactileButton {
                    text: "Open Folder"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openWorldDatapacksFolder(rootWrap.dpInstanceId, rootWrap.dpWorldFolder)
                }
                Item { Layout.fillWidth: true }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "#050608"
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#0E1016"
                    border.color: "#262C3C"
                    border.width: 1
                }

                ListView {
                    id: worldDpList
                    visible: rootWrap.dpItems.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    clip: true
                    model: rootWrap.dpItems

                    delegate: Rectangle {
                        width: worldDpList.width
                        height: 52
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#181C27"
                            border.color: modelData.enabled ? "#2E3548" : "#222634"
                            border.width: 1
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                opacity: modelData.enabled ? 1.0 : 0.55
                                Text {
                                    text: modelData.displayName || modelData.fileName
                                    color: "#F4F5F8"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.sizeLabel || "") + (modelData.enabled ? "" : "  |  DISABLED")
                                    color: "#8A92A6"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            // OreUI Toggle Switch
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                color: "#050608"
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: modelData.enabled ? "#1FA347" : "#232836"
                                    border.color: modelData.enabled ? "#5CE083" : "#3A4259"
                                    border.width: 1
                                }
                                Rectangle {
                                    y: 4
                                    width: 16
                                    height: 16
                                    x: modelData.enabled ? (parent.width - width - 4) : 4
                                    color: "#FFFFFF"
                                    border.color: "#050608"
                                    border.width: 1
                                    Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: blaze.toggleWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, modelData.fileName)
                                }
                            }

                            TactileButton {
                                text: "Remove"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: blaze.deleteWorldDatapack(rootWrap.dpInstanceId, rootWrap.dpWorldFolder, modelData.fileName)
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                ColumnLayout {
                    visible: rootWrap.dpItems.length === 0
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No data packs installed in this world yet."
                        color: "#D0D6E4"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Browse Modrinth & CurseForge or add a local .zip data pack."
                        color: "#7E869A"
                        font.family: "Segoe UI"
                        font.pixelSize: 12
                    }
                }
            }
        }
    }

    // Per-World Backups, Restore & Portable Export Popup
    Popup {
        id: worldBackupsModal
        anchors.centerIn: Overlay.overlay
        width: 650
        height: 520
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 165; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 95; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: "#C8050608" }
        background: Rectangle {
            color: "#050608"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#161922"
                border.color: "#343B50"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "World Backups — " + rootWrap.bkWorldDisplayName
                        color: "#F4F5F8"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: rootWrap.bkInstanceName + "  |  " + rootWrap.bkItems.length +
                              (rootWrap.bkItems.length === 1 ? " snapshot" : " snapshots") +
                              "  |  Safety backup saved automatically before restore"
                        color: "#8E96AA"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: worldBackupsModal.close()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    text: "Create Backup"
                    iconKind: "plus"
                    variant: "emerald"
                    fontSize: 10
                    enabledButton: !blaze.worldsBusy
                    implicitHeight: 36
                    onClicked: blaze.createWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
                }
                TactileButton {
                    text: "Export World .zip..."
                    variant: "primary"
                    fontSize: 10
                    enabledButton: !blaze.worldsBusy
                    implicitHeight: 36
                    onClicked: exportWorldDlg.open()
                }
                TactileButton {
                    text: "Open Backups Folder"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openWorldBackupsFolder(rootWrap.bkInstanceId, rootWrap.bkWorldFolder)
                }
                Item { Layout.fillWidth: true }
                RowLayout {
                    visible: blaze.worldsBusy
                    spacing: 6
                    BlazeSpinner { size: 18; running: blaze.worldsBusy }
                    Text {
                        text: blaze.worldsStatus || "Working..."
                        color: blaze.accentSoft
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "#050608"
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#0E1016"
                    border.color: "#262C3C"
                    border.width: 1
                }

                ListView {
                    id: worldBkList
                    visible: rootWrap.bkItems.length > 0
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6
                    clip: true
                    model: rootWrap.bkItems

                    delegate: Rectangle {
                        readonly property bool confirmingRestore: rootWrap.bkConfirmRestoreName === modelData.fileName
                        width: worldBkList.width
                        height: 54
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#181C27"
                            border.color: "#2E3548"
                            border.width: 1
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: modelData.fileName
                                    color: "#F4F5F8"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.createdLabel || "") + "  |  " + (modelData.sizeLabel || "")
                                    color: "#8A92A6"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            TactileButton {
                                visible: !parent.parent.confirmingRestore
                                text: "Restore"
                                variant: "amber"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy && !rootWrap.bkInstanceRunning
                                implicitHeight: 30
                                onClicked: rootWrap.bkConfirmRestoreName = modelData.fileName
                            }

                            TactileButton {
                                visible: parent.parent.confirmingRestore
                                text: "Confirm Restore?"
                                variant: "primary"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy && !rootWrap.bkInstanceRunning
                                implicitHeight: 30
                                onClicked: {
                                    rootWrap.bkConfirmRestoreName = ""
                                    blaze.restoreWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, modelData.fileName)
                                }
                            }

                            TactileButton {
                                text: "Delete"
                                variant: "danger"
                                fontSize: 10
                                enabledButton: !blaze.worldsBusy
                                implicitHeight: 30
                                onClicked: blaze.deleteWorldBackup(rootWrap.bkInstanceId, rootWrap.bkWorldFolder, modelData.fileName)
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }

                ColumnLayout {
                    visible: rootWrap.bkItems.length === 0
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No backups saved for this world yet."
                        color: "#D0D6E4"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Click 'Create Backup' to snapshot this world before updating mods or testing changes."
                        color: "#7E869A"
                        font.family: "Segoe UI"
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
}
