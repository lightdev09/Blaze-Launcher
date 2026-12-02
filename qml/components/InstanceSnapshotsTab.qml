import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: snapRoot
    signal requestOpenSnapshotSettings()

    property string selectedSnapshotId: ""
    property string compareTargetId: "" // empty = Current Live State
    property string diffSubTab: "mods"  // "mods" or "configs"
    property var diffData: ({})
    property string selectedDiffFile: ""
    property var fileDiffData: ({})

    // Snapshot 3-dot action state
    property string menuSnapId: ""
    property string menuSnapLabel: ""
    property bool rollbackRestoreMods: true
    property bool rollbackRestoreConfigs: true

    readonly property var selectedSnapObj: {
        var list = blaze.instanceSnapshots || []
        for (var i = 0; i < list.length; ++i) {
            if (list[i].id === selectedSnapshotId) return list[i]
        }
        return null
    }

    readonly property bool effectiveAutoEnabled: {
        var c = blaze.selectedInstanceConfig || ({})
        var mode = c.snapshotAutoMode || "inherit"
        if (mode === "always") return true
        if (mode === "never") return false
        return blaze.autoSnapshotBeforeUpdates
    }

    function ensureSelectionAndDiff() {
        var list = blaze.instanceSnapshots || []
        if (list.length === 0) {
            selectedSnapshotId = ""
            compareTargetId = ""
            diffData = ({})
            selectedDiffFile = ""
            fileDiffData = ({})
            return
        }
        var exists = false
        for (var i = 0; i < list.length; ++i) {
            if (list[i].id === selectedSnapshotId) { exists = true; break }
        }
        if (!exists) {
            selectedSnapshotId = list[0].id
        }
        if (compareTargetId === selectedSnapshotId) {
            compareTargetId = ""
        }
        recomputeDiff()
    }

    function recomputeDiff() {
        if (!selectedSnapshotId || selectedSnapshotId.length === 0) {
            diffData = ({})
            selectedDiffFile = ""
            fileDiffData = ({})
            return
        }
        diffData = blaze.computeSnapshotDiff(selectedSnapshotId, compareTargetId) || ({})
        var files = diffData.fileDiffs || []
        if (files.length === 0) {
            selectedDiffFile = ""
            fileDiffData = ({})
            return
        }
        var keep = false
        for (var i = 0; i < files.length; ++i) {
            if (files[i].relPath === selectedDiffFile) { keep = true; break }
        }
        if (!keep) selectedDiffFile = files[0].relPath
        recomputeFileDiff()
    }

    function recomputeFileDiff() {
        if (!selectedSnapshotId || !selectedDiffFile) {
            fileDiffData = ({})
            return
        }
        fileDiffData = blaze.computeSnapshotFileDiff(selectedSnapshotId, compareTargetId, selectedDiffFile) || ({})
    }

    function openSnapshotMenu(anchorBtn, snap) {
        menuSnapId = snap.id || ""
        menuSnapLabel = snap.label || ""
        var ov = Overlay.overlay
        if (ov && anchorBtn) {
            var pt = anchorBtn.mapToItem(ov, anchorBtn.width - snapRowMenu.width, anchorBtn.height + 4)
            snapRowMenu.x = Math.max(8, Math.min(ov.width - snapRowMenu.width - 8, pt.x))
            var estH = 90
            snapRowMenu.y = (pt.y + estH > ov.height - 8)
                ? Math.max(8, pt.y - anchorBtn.height - estH - 8)
                : Math.max(8, pt.y)
        }
        snapRowMenu.open()
    }

    onVisibleChanged: {
        if (visible) {
            blaze.refreshInstanceSnapshots()
            ensureSelectionAndDiff()
        }
    }

    Connections {
        target: blaze
        function onSnapshotsChanged() {
            if (snapRoot.visible) snapRoot.ensureSelectionAndDiff()
        }
        function onContentChanged() {
            if (snapRoot.visible && snapRoot.selectedSnapshotId.length > 0 && snapRoot.compareTargetId.length === 0) {
                snapRoot.recomputeDiff()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // =====================================================================
        // TOP TOOLBAR: Status, Storage, Create Snapshot & Settings Shortcut
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: blaze.instanceSnapshotsCount + " snapshot" + (blaze.instanceSnapshotsCount === 1 ? "" : "s") +
                      (blaze.instanceSnapshotsStorageLabel.length > 0 ? ("  |  " + blaze.instanceSnapshotsStorageLabel) : "")
                color: blaze.themeTextSecondary
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
            }

            Rectangle {
                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                color: snapRoot.effectiveAutoEnabled ? blaze.themeSuccessBg : blaze.themeBadgeBg
                border.color: snapRoot.effectiveAutoEnabled ? blaze.themeSuccessBorder : blaze.themeBorder
                border.width: 1
                implicitWidth: autoBadgeLbl.implicitWidth + 14
                implicitHeight: 24
                Text {
                    id: autoBadgeLbl
                    anchors.centerIn: parent
                    text: snapRoot.effectiveAutoEnabled ? "AUTO-SNAPSHOT: ON" : "AUTO-SNAPSHOT: OFF"
                    color: snapRoot.effectiveAutoEnabled ? blaze.themeSuccessFg : blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 9
                    font.weight: Font.Bold
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: snapRoot.requestOpenSnapshotSettings()
                }
                ToolTip.visible: false
            }

            BlazeSpinner {
                visible: blaze.snapshotsBusy
                running: blaze.snapshotsBusy
                size: 20
            }

            Item { Layout.fillWidth: true }

            TactileButton {
                text: "Refresh"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 34
                enabledButton: !blaze.snapshotsBusy
                onClicked: {
                    blaze.refreshInstanceSnapshots()
                    snapRoot.recomputeDiff()
                }
            }

            TactileButton {
                text: "Snapshot Settings"
                iconKind: "gear"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: snapRoot.requestOpenSnapshotSettings()
            }

            TactileButton {
                text: blaze.snapshotsBusy ? "Snapshotting..." : "+ Create Snapshot"
                variant: "emerald"
                fontSize: 10
                implicitHeight: 34
                enabledButton: !blaze.snapshotsBusy
                onClicked: {
                    newSnapLabelField.text = ""
                    createSnapPopup.open()
                }
            }
        }

        // =====================================================================
        // EMPTY STATE (when no snapshots exist yet)
        // =====================================================================
        Rectangle {
            visible: blaze.instanceSnapshotsCount === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorder
                border.width: 1
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 40)
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "No Snapshots Yet"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Snapshots capture config/, defaultconfigs/, kubejs/, options.txt, shader settings, and your exact mod roster so you can inspect side-by-side diffs and roll back broken updates cleanly."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                TactileButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Create First Snapshot"
                    variant: "emerald"
                    fontSize: 11
                    implicitHeight: 36
                    enabledButton: !blaze.snapshotsBusy
                    onClicked: {
                        newSnapLabelField.text = "Initial Baseline"
                        createSnapPopup.open()
                    }
                }
            }
        }

        // =====================================================================
        // MAIN SPLIT WORKSPACE: Left Snapshot Timeline | Right Diff & Rollback
        // =====================================================================
        RowLayout {
            visible: blaze.instanceSnapshotsCount > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // LEFT COLUMN: Snapshot Timeline List
            Rectangle {
                Layout.preferredWidth: 286
                Layout.minimumWidth: 240
                Layout.maximumWidth: 320
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    Text {
                        text: "SNAPSHOT HISTORY"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                    }

                    ListView {
                        id: snapTimelineList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        model: blaze.instanceSnapshots
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Rectangle {
                            readonly property bool isSel: modelData.id === snapRoot.selectedSnapshotId
                            width: snapTimelineList.width - (snapTimelineList.ScrollBar.vertical.visible ? 10 : 0)
                            height: snapRowCol.implicitHeight + 16
                            radius: blaze.themeRadiusCard
                            color: isSel ? blaze.accentTint : (sRowMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                            border.color: isSel ? blaze.accentBright : blaze.themeBorderSubtle
                            border.width: 1

                            MouseArea {
                                id: sRowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    snapRoot.selectedSnapshotId = modelData.id
                                    if (snapRoot.compareTargetId === modelData.id) snapRoot.compareTargetId = ""
                                    snapRoot.recomputeDiff()
                                }
                            }

                            ColumnLayout {
                                id: snapRowCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: modelData.label || "Snapshot"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    TactileButton {
                                        id: snapDotsBtn
                                        text: ""
                                        iconKind: "dots"
                                        variant: "ghost"
                                        implicitWidth: 26
                                        implicitHeight: 26
                                        ToolTip.visible: isHovered
                                        ToolTip.delay: 220
                                        ToolTip.text: "Rename or delete snapshot"
                                        onClicked: snapRoot.openSnapshotMenu(snapDotsBtn, modelData)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        radius: blaze.themeRadiusSmall
                                        color: modelData.isAuto ? "#1B2335" : blaze.themeSuccessBg
                                        border.color: modelData.isAuto ? "#4D699B" : blaze.themeSuccessBorder
                                        border.width: 1
                                        implicitWidth: trigLbl.implicitWidth + 8
                                        implicitHeight: 16
                                        Text {
                                            id: trigLbl
                                            anchors.centerIn: parent
                                            text: modelData.isAuto ? "AUTO" : "MANUAL"
                                            color: modelData.isAuto ? "#9EC0FF" : blaze.themeSuccessFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        visible: Boolean(modelData.hasJarBackups)
                                        radius: blaze.themeRadiusSmall
                                        color: blaze.themeBadgeBg
                                        border.color: blaze.themeBorder
                                        border.width: 1
                                        implicitWidth: jarLbl.implicitWidth + 8
                                        implicitHeight: 16
                                        Text {
                                            id: jarLbl
                                            anchors.centerIn: parent
                                            text: "JARS"
                                            color: blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: modelData.createdAt || ""
                                        color: blaze.themeTextDim
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Text {
                                    text: (modelData.modCount || 0) + " mods  |  " + (modelData.configFileCount || 0) + " config/script files"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT WORKSPACE: Diff & Rollback Pane
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    // Selected Snapshot Header & Rollback Controls
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: snapRoot.selectedSnapObj ? (snapRoot.selectedSnapObj.label || "Snapshot") : "Select a Snapshot"
                                color: blaze.themeTextPrimary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: snapRoot.diffData.valid
                                      ? ("Comparing: " + (snapRoot.diffData.baseLabel || "Snapshot") + "  ->  " + (snapRoot.diffData.targetLabel || "Current Instance"))
                                      : "Select a snapshot on the left to inspect changes"
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }

                        TactileButton {
                            visible: snapRoot.selectedSnapObj !== null
                            text: "Rollback Configs"
                            variant: "primary"
                            fontSize: 10
                            implicitHeight: 32
                            enabledButton: !blaze.snapshotsBusy && !blaze.selectedRunning
                            ToolTip.visible: isHovered
                            ToolTip.delay: 200
                            ToolTip.text: "Restore config/, defaultconfigs/, kubejs/, options.txt, and shader settings while keeping current mods"
                            onClicked: {
                                snapRoot.rollbackRestoreMods = false
                                snapRoot.rollbackRestoreConfigs = true
                                rollbackConfirmPopup.open()
                            }
                        }

                        TactileButton {
                            visible: snapRoot.selectedSnapObj !== null
                            text: "Full Rollback"
                            variant: "emerald"
                            fontSize: 10
                            implicitHeight: 32
                            enabledButton: !blaze.snapshotsBusy && !blaze.selectedRunning
                            ToolTip.visible: isHovered
                            ToolTip.delay: 200
                            ToolTip.text: "Restore both mods and configs to this snapshot (automatically saves a safety backup first)"
                            onClicked: {
                                snapRoot.rollbackRestoreMods = true
                                snapRoot.rollbackRestoreConfigs = true
                                rollbackConfirmPopup.open()
                            }
                        }
                    }

                    // Sub-view Switcher: Mods Diff vs Config Side-by-Side Diff + Compare Target
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        readonly property int modChangeTotal: (snapRoot.diffData.modsAdded || 0) + (snapRoot.diffData.modsRemoved || 0) +
                                                              (snapRoot.diffData.modsUpdated || 0) + (snapRoot.diffData.modsToggled || 0)
                        readonly property int fileChangeTotal: (snapRoot.diffData.filesAdded || 0) + (snapRoot.diffData.filesRemoved || 0) +
                                                               (snapRoot.diffData.filesModified || 0)

                        TactileButton {
                            text: "Mods Diff (" + parent.modChangeTotal + ")"
                            variant: snapRoot.diffSubTab === "mods" ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: snapRoot.diffSubTab = "mods"
                        }

                        TactileButton {
                            text: "Config & Script Diff (" + parent.fileChangeTotal + ")"
                            variant: snapRoot.diffSubTab === "configs" ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: snapRoot.diffSubTab = "configs"
                        }

                        Item { Layout.fillWidth: true }

                        // Summary badges
                        Text {
                            visible: (snapRoot.diffData.modsAdded || 0) > 0 && snapRoot.diffSubTab === "mods"
                            text: "+" + snapRoot.diffData.modsAdded + " added"
                            color: "#7CE8A5"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Text {
                            visible: (snapRoot.diffData.modsUpdated || 0) > 0 && snapRoot.diffSubTab === "mods"
                            text: "~" + snapRoot.diffData.modsUpdated + " updated"
                            color: "#FFD080"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Text {
                            visible: (snapRoot.diffData.modsRemoved || 0) > 0 && snapRoot.diffSubTab === "mods"
                            text: "-" + snapRoot.diffData.modsRemoved + " removed"
                            color: "#FF8B96"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                    // =========================================================
                    // VIEW A: MODS DIFF LIST
                    // =========================================================
                    Item {
                        visible: snapRoot.diffSubTab === "mods"
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ListView {
                            id: modDiffListView
                            anchors.fill: parent
                            clip: true
                            spacing: 6
                            boundsBehavior: Flickable.StopAtBounds
                            model: snapRoot.diffData.modDiffs || []
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            delegate: Rectangle {
                                readonly property string st: modelData.status || ""
                                width: modDiffListView.width - (modDiffListView.ScrollBar.vertical.visible ? 10 : 0)
                                height: 42
                                radius: blaze.themeRadiusControl
                                color: blaze.themeBgCardAlt
                                border.color: st === "removed" ? blaze.themeDangerBorder
                                            : (st === "added" ? blaze.themeSuccessBorder
                                            : (st === "updated" ? "#9E6D24" : blaze.themeBorder))
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Rectangle {
                                        radius: blaze.themeRadiusSmall
                                        color: st === "removed" ? blaze.themeDangerBg
                                             : (st === "added" ? blaze.themeSuccessBg
                                             : (st === "updated" ? "#2E2514" : "#1B2335"))
                                        border.color: st === "removed" ? blaze.themeDangerBorder
                                                    : (st === "added" ? blaze.themeSuccessBorder
                                                    : (st === "updated" ? "#9E6D24" : "#4D699B"))
                                        border.width: 1
                                        implicitWidth: mStLbl.implicitWidth + 12
                                        implicitHeight: 20
                                        Text {
                                            id: mStLbl
                                            anchors.centerIn: parent
                                            text: st.toUpperCase()
                                            color: st === "removed" ? blaze.themeDangerFg
                                                 : (st === "added" ? blaze.themeSuccessFg
                                                 : (st === "updated" ? "#FFD080" : "#9EC0FF"))
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: modelData.displayName || modelData.modId || "Mod"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: {
                                            if (st === "updated") return (modelData.oldVersion || "") + "  ->  " + (modelData.newVersion || "")
                                            if (st === "removed") return "Was: " + (modelData.oldVersion || modelData.oldFile || "")
                                            if (st === "added") return "Now: " + (modelData.newVersion || modelData.newFile || "")
                                            if (st === "toggled") return (modelData.oldEnabled ? "Enabled" : "Disabled") + "  ->  " + (modelData.newEnabled ? "Enabled" : "Disabled")
                                            return ""
                                        }
                                        color: st === "updated" ? "#FFD080" : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }

                        Text {
                            visible: (snapRoot.diffData.modDiffs || []).length === 0
                            anchors.centerIn: parent
                            text: "No mod changes between this snapshot and Current Instance."
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 12
                        }
                    }

                    // =========================================================
                    // VIEW B: CONFIG & SCRIPT SIDE-BY-SIDE DIFF VIEWER
                    // =========================================================
                    RowLayout {
                        visible: snapRoot.diffSubTab === "configs"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        // Changed Files List (Left)
                        Rectangle {
                            visible: (snapRoot.diffData.fileDiffs || []).length > 0
                            Layout.preferredWidth: 218
                            Layout.minimumWidth: 180
                            Layout.fillHeight: true
                            radius: blaze.themeRadiusControl
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorderSubtle
                            border.width: 1

                            ListView {
                                id: fileDiffList
                                anchors.fill: parent
                                anchors.margins: 6
                                clip: true
                                spacing: 4
                                boundsBehavior: Flickable.StopAtBounds
                                model: snapRoot.diffData.fileDiffs || []
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                delegate: Rectangle {
                                    readonly property bool isCur: modelData.relPath === snapRoot.selectedDiffFile
                                    readonly property string fst: modelData.status || "modified"
                                    width: fileDiffList.width - (fileDiffList.ScrollBar.vertical.visible ? 8 : 0)
                                    height: 34
                                    radius: blaze.themeRadiusSmall
                                    color: isCur ? blaze.accentTint : (fMa.containsMouse ? blaze.themeBgCardHover : "transparent")
                                    border.color: isCur ? blaze.accentBright : "transparent"
                                    border.width: 1

                                    MouseArea {
                                        id: fMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            snapRoot.selectedDiffFile = modelData.relPath
                                            snapRoot.recomputeFileDiff()
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        spacing: 6

                                        Text {
                                            text: fst === "added" ? "ADD" : (fst === "removed" ? "DEL" : "MOD")
                                            color: fst === "added" ? "#7CE8A5" : (fst === "removed" ? "#FF8B96" : "#FFD080")
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            text: modelData.relPath || ""
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }

                        // Side-by-Side Line Diff Viewer (Right)
                        Rectangle {
                            visible: (snapRoot.diffData.fileDiffs || []).length > 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: blaze.themeRadiusControl
                            color: "#090B0F"
                            border.color: blaze.themeBorderSubtle
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0

                                // File Diff Header
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 36
                                    color: blaze.themeBgCardAlt

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        Text {
                                            text: snapRoot.selectedDiffFile || ""
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: !Boolean(snapRoot.fileDiffData.isBinary)
                                            text: "+" + (snapRoot.fileDiffData.linesAdded || 0)
                                            color: "#7CE8A5"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            visible: !Boolean(snapRoot.fileDiffData.isBinary)
                                            text: "-" + (snapRoot.fileDiffData.linesRemoved || 0)
                                            color: "#FF8B96"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }

                                        TactileButton {
                                            visible: snapRoot.compareTargetId.length === 0 && snapRoot.selectedDiffFile.length > 0
                                            text: "Restore This File"
                                            variant: "emerald"
                                            fontSize: 9
                                            implicitHeight: 24
                                            enabledButton: !blaze.selectedRunning
                                            onClicked: {
                                                if (blaze.restoreSnapshotFile(snapRoot.selectedSnapshotId, snapRoot.selectedDiffFile)) {
                                                    snapRoot.recomputeDiff()
                                                }
                                            }
                                        }
                                    }
                                }

                                // Side-by-Side Column Titles
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 24
                                    color: "#11151E"
                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 0
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            Layout.fillHeight: true
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 10
                                                text: "SNAPSHOT (BEFORE)"
                                                color: "#FF9CA6"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                        Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; color: "#252C3D" }
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            Layout.fillHeight: true
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 10
                                                text: "CURRENT (AFTER)"
                                                color: "#84EDA9"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#252C3D" }

                                // Binary file message OR Virtualized Side-by-Side Diff Rows
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Text {
                                        visible: Boolean(snapRoot.fileDiffData.isBinary)
                                        anchors.centerIn: parent
                                        text: "Binary file changed — line diff unavailable. Use 'Restore This File' above to revert it."
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                    }

                                    ListView {
                                        id: sbsListView
                                        visible: !Boolean(snapRoot.fileDiffData.isBinary)
                                        anchors.fill: parent
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: snapRoot.fileDiffData.rows || []
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                        delegate: Row {
                                            readonly property real halfW: Math.max(80, Math.floor((sbsListView.width - (sbsListView.ScrollBar.vertical.visible ? 10 : 0) - 1) / 2))
                                            width: halfW * 2 + 1
                                            height: 20

                                            // LEFT HALF (Before)
                                            Rectangle {
                                                width: parent.halfW
                                                height: 20
                                                color: modelData.leftKind === "removed" ? "#2D1318"
                                                     : (modelData.leftKind === "empty" ? "#0D1017" : "transparent")
                                                clip: true
                                                Row {
                                                    anchors.fill: parent
                                                    spacing: 6
                                                    Text {
                                                        width: 34
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        horizontalAlignment: Text.AlignRight
                                                        text: modelData.leftLine > 0 ? String(modelData.leftLine) : ""
                                                        color: modelData.leftKind === "removed" ? "#E07D89" : "#4E576B"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                    }
                                                    Text {
                                                        width: 10
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: modelData.leftKind === "removed" ? "-" : " "
                                                        color: "#FF7B89"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                    }
                                                    Text {
                                                        width: Math.max(10, parent.width - 56)
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: modelData.leftText || ""
                                                        color: modelData.leftKind === "removed" ? "#FFC2C9" : "#BCC4D6"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }

                                            // CENTER DIVIDER
                                            Rectangle { width: 1; height: 20; color: "#252C3D" }

                                            // RIGHT HALF (After)
                                            Rectangle {
                                                width: parent.halfW
                                                height: 20
                                                color: modelData.rightKind === "added" ? "#112B1C"
                                                     : (modelData.rightKind === "empty" ? "#0D1017" : "transparent")
                                                clip: true
                                                Row {
                                                    anchors.fill: parent
                                                    spacing: 6
                                                    Text {
                                                        width: 34
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        horizontalAlignment: Text.AlignRight
                                                        text: modelData.rightLine > 0 ? String(modelData.rightLine) : ""
                                                        color: modelData.rightKind === "added" ? "#67D890" : "#4E576B"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                    }
                                                    Text {
                                                        width: 10
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: modelData.rightKind === "added" ? "+" : " "
                                                        color: "#67D890"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                    }
                                                    Text {
                                                        width: Math.max(10, parent.width - 56)
                                                        height: 20
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: modelData.rightText || ""
                                                        color: modelData.rightKind === "added" ? "#B8F7CE" : "#BCC4D6"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Empty config diff state
                        Item {
                            visible: (snapRoot.diffData.fileDiffs || []).length === 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Text {
                                anchors.centerIn: parent
                                text: "No config, KubeJS, options.txt, or shader setting changes detected."
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 3-DOT SNAPSHOT ROW ACTION MENU (Rename, Delete)
    // =========================================================================
    Popup {
        id: snapRowMenu
        parent: Overlay.overlay
        width: 176
        padding: 6
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgPopup
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 2

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 32
                radius: blaze.themeRadiusSmall
                color: renMa.containsMouse ? blaze.themeBgCardHover : "transparent"
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    text: "Rename Snapshot"
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    id: renMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        snapRowMenu.close()
                        renameSnapField.text = snapRoot.menuSnapLabel
                        renameSnapPopup.open()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 32
                radius: blaze.themeRadiusSmall
                color: delMa.containsMouse ? blaze.themeDangerBg : "transparent"
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    text: "Delete Snapshot"
                    color: blaze.themeDangerFg
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    id: delMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        snapRowMenu.close()
                        deleteSnapPopup.open()
                    }
                }
            }
        }
    }

    // =========================================================================
    // CREATE SNAPSHOT POPUP
    // =========================================================================
    Popup {
        id: createSnapPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: 440
        height: 224
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                Text {
                    text: "Create Instance Snapshot"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    text: "Captures config/, defaultconfigs/, kubejs/, options.txt, shader settings, and your mod roster."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                TextField {
                    id: newSnapLabelField
                    Layout.fillWidth: true
                    implicitHeight: 38
                    placeholderText: "Snapshot label (e.g. Before Create config tweaks)"
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    background: Rectangle {
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgCardAlt
                        border.color: newSnapLabelField.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                    onAccepted: {
                        createSnapPopup.close()
                        blaze.createInstanceSnapshot(newSnapLabelField.text)
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: createSnapPopup.close()
                    }
                    TactileButton {
                        text: "Create Snapshot"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: {
                            createSnapPopup.close()
                            blaze.createInstanceSnapshot(newSnapLabelField.text)
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // RENAME SNAPSHOT POPUP
    // =========================================================================
    Popup {
        id: renameSnapPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: 420
        height: 196
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                Text {
                    text: "Rename Snapshot"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                TextField {
                    id: renameSnapField
                    Layout.fillWidth: true
                    implicitHeight: 38
                    placeholderText: "New snapshot name"
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    background: Rectangle {
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgCardAlt
                        border.color: renameSnapField.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                    onAccepted: {
                        if (renameSnapField.text.trim().length > 0) {
                            blaze.renameInstanceSnapshot(snapRoot.menuSnapId, renameSnapField.text)
                            renameSnapPopup.close()
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: renameSnapPopup.close()
                    }
                    TactileButton {
                        text: "Save Name"
                        variant: "primary"
                        fontSize: 10
                        implicitHeight: 34
                        enabledButton: renameSnapField.text.trim().length > 0
                        onClicked: {
                            blaze.renameInstanceSnapshot(snapRoot.menuSnapId, renameSnapField.text)
                            renameSnapPopup.close()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // DELETE SNAPSHOT CONFIRM POPUP
    // =========================================================================
    Popup {
        id: deleteSnapPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: 420
        height: 196
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard
                border.color: blaze.themeDangerBorder
                border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                Text {
                    text: "Delete Snapshot?"
                    color: blaze.themeDangerFg
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    text: "Delete '" + snapRoot.menuSnapLabel + "'? Unused blobs and cached JARs will be automatically cleaned up."
                    color: blaze.themeTextSecondary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: deleteSnapPopup.close()
                    }
                    TactileButton {
                        text: "Delete Snapshot"
                        variant: "danger"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: {
                            deleteSnapPopup.close()
                            blaze.deleteInstanceSnapshot(snapRoot.menuSnapId)
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // ROLLBACK CONFIRM POPUP
    // =========================================================================
    Popup {
        id: rollbackConfirmPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: 470
        height: 248
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                Text {
                    text: snapRoot.rollbackRestoreMods ? "Confirm Full Rollback" : "Confirm Configs Rollback"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    text: {
                        var lbl = snapRoot.selectedSnapObj ? snapRoot.selectedSnapObj.label : "this snapshot"
                        if (snapRoot.rollbackRestoreMods) {
                            return "Restore BOTH mods and configs/scripts/options.txt of '" + blaze.selectedName + "' back to '" + lbl + "'?"
                        }
                        return "Restore config/, defaultconfigs/, kubejs/, options.txt, and shader settings of '" + blaze.selectedName + "' back to '" + lbl + "' (keeping your current mods)?"
                    }
                    color: blaze.themeTextSecondary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: safeTxt.implicitHeight + 14
                    radius: blaze.themeRadiusControl
                    color: blaze.themeSuccessBg
                    border.color: blaze.themeSuccessBorder
                    border.width: 1
                    Text {
                        id: safeTxt
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 8
                        text: "A safety snapshot of your current state will be created automatically before rolling back."
                        color: blaze.themeSuccessFg
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: rollbackConfirmPopup.close()
                    }
                    TactileButton {
                        text: snapRoot.rollbackRestoreMods ? "Rollback Everything" : "Rollback Configs"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 36
                        onClicked: {
                            rollbackConfirmPopup.close()
                            blaze.rollbackInstanceSnapshot(
                                snapRoot.selectedSnapshotId,
                                snapRoot.rollbackRestoreMods,
                                snapRoot.rollbackRestoreConfigs
                            )
                        }
                    }
                }
            }
        }
    }
}
