import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: snapRoot
    signal requestOpenSnapshotSettings()

    // When true, operates on the selected local server instead of the selected client instance
    property bool serverMode: false
    readonly property bool targetRunning: serverMode ? (blaze.serverRunning || blaze.serverBusy) : blaze.selectedRunning
    readonly property string targetName: serverMode ? ((blaze.selectedServerConfig && blaze.selectedServerConfig.name) ? blaze.selectedServerConfig.name : "Server") : blaze.selectedName
    readonly property string targetLabel: serverMode ? "Current Server" : "Current Instance"

    // "__WORKING__" = Working Tree (uncommitted changes since HEAD); otherwise a committed snapshot ID
    property string selectedItemId: ""
    property bool compareVsCurrentMode: false // When viewing a past snapshot: false = git show (Parent->Snap), true = Snap->Current (enables selective option revert!)
    property string diffSubTab: "content"     // "content" (mods/packs/shaders/datapacks) or "configs"
    property var diffData: ({})
    property var workingDiffData: ({})
    property string selectedDiffFile: ""
    property var fileDiffData: ({})

    // Selective per-option config revert state (changeId -> true)
    property var selectedChangeMap: ({})
    property int selectedChangeCount: 0
    property bool changesOnlyDiff: true

    readonly property var displayDiffRows: {
        var all = (fileDiffData && fileDiffData.rows) ? fileDiffData.rows : []
        if (!changesOnlyDiff || all.length === 0) return all

        var ctx = 1
        var keep = new Array(all.length)
        var anyChanged = false
        for (var i = 0; i < all.length; ++i) {
            if ((all[i].changeId !== undefined ? all[i].changeId : -1) >= 0) {
                anyChanged = true
                var from = Math.max(0, i - ctx)
                var to = Math.min(all.length - 1, i + ctx)
                for (var k = from; k <= to; ++k) keep[k] = true
            }
        }
        if (!anyChanged) return all

        var out = []
        var skipped = 0
        for (var j = 0; j < all.length; ++j) {
            if (keep[j]) {
                if (skipped > 0) {
                    out.push({ isSeparator: true, skippedCount: skipped, changeId: -1 })
                    skipped = 0
                }
                out.push(all[j])
            } else {
                ++skipped
            }
        }
        if (skipped > 0) {
            out.push({ isSeparator: true, skippedCount: skipped, changeId: -1 })
        }
        return out
    }

    function fileBaseName(rel) {
        if (!rel) return ""
        var idx = rel.lastIndexOf("/")
        return idx >= 0 ? rel.slice(idx + 1) : rel
    }

    function fileDirLabel(rel) {
        if (!rel) return ""
        var idx = rel.lastIndexOf("/")
        return idx >= 0 ? rel.slice(0, idx + 1) : (snapRoot.serverMode ? "server root" : "instance root")
    }

    // Create / Commit Snapshot modal ignore builder state
    property var createIgnorableItems: []
    property bool createIncludeMods: true
    property bool createIncludePacks: true
    property bool createIncludeShaders: true
    property bool createIncludeDatapacks: true
    property var createExcludedMap: ({})
    property int createExcludedCount: 0
    property string createItemFilterCat: "all"
    property string createItemSearch: ""
    property bool createSaveIgnoreToInstance: true

    readonly property var createFilteredItems: {
        var list = createIgnorableItems || []
        var cat = createItemFilterCat
        var q = createItemSearch.trim().toLowerCase()
        var out = []
        for (var i = 0; i < list.length; ++i) {
            var it = list[i]
            if (cat !== "all" && it.category !== cat) continue
            if (q.length > 0) {
                var lbl = (it.label || "").toLowerCase()
                var fn = (it.fileName || "").toLowerCase()
                var wn = (it.worldName || "").toLowerCase()
                if (lbl.indexOf(q) < 0 && fn.indexOf(q) < 0 && wn.indexOf(q) < 0) continue
            }
            out.push(it)
        }
        return out
    }

    function countIgnorableInCat(cat) {
        var list = createIgnorableItems || []
        var n = 0
        for (var i = 0; i < list.length; ++i) {
            if (list[i].category === cat) ++n
        }
        return n
    }

    function isCategoryIncluded(cat) {
        if (cat === "mods") return createIncludeMods
        if (cat === "resourcepacks") return createIncludePacks
        if (cat === "shaderpacks") return createIncludeShaders
        if (cat === "datapacks") return createIncludeDatapacks
        return true
    }

    function toggleCreateExcludePattern(pat) {
        if (!pat) return
        var copy = Object.assign({}, createExcludedMap)
        if (copy[pat]) delete copy[pat]
        else copy[pat] = true
        createExcludedMap = copy
        var c = 0
        for (var k in copy) {
            if (copy.hasOwnProperty(k) && copy[k]) ++c
        }
        createExcludedCount = c
    }

    function openCreateSnapshotModal() {
        newSnapLabelField.text = ""
        if (blaze.instanceSnapshotsCount > 0) {
            createSnapPopup.open()
            newSnapLabelField.forceActiveFocus()
            return
        }
        createItemFilterCat = "all"
        createItemSearch = ""
        createSaveIgnoreToInstance = true

        var items = blaze.listSnapshotIgnorableItems() || []
        createIgnorableItems = items

        createIncludeMods = snapRoot.serverMode
                            ? (!blaze.isSnapshotPathIgnored("mods", true) && !blaze.isSnapshotPathIgnored("plugins", true))
                            : !blaze.isSnapshotPathIgnored("mods", true)
        createIncludePacks = !blaze.isSnapshotPathIgnored("resourcepacks", true)
        createIncludeShaders = !blaze.isSnapshotPathIgnored("shaderpacks", true)
        createIncludeDatapacks = !blaze.isSnapshotPathIgnored("datapacks", true)

        var itemPatSet = ({})
        var excl = ({})
        var exclCnt = 0
        for (var i = 0; i < items.length; ++i) {
            var it = items[i]
            var patLow = (it.pattern || "").toLowerCase()
            itemPatSet[patLow] = true
            if (Boolean(it.ignored) && isCategoryIncluded(it.category)) {
                excl[it.pattern] = true
                ++exclCnt
            }
        }
        createExcludedMap = excl
        createExcludedCount = exclCnt

        // Preserve any custom file/folder lines from instance/server ignore config (excluding GUI-managed patterns)
        var raw = snapRoot.serverMode
                  ? ((blaze.selectedServerConfig && blaze.selectedServerConfig.snapshotIgnorePatterns)
                     ? String(blaze.selectedServerConfig.snapshotIgnorePatterns) : "")
                  : ((blaze.selectedInstanceConfig && blaze.selectedInstanceConfig.snapshotIgnorePatterns)
                     ? String(blaze.selectedInstanceConfig.snapshotIgnorePatterns) : "")
        var catManaged = {
            "mods/**": true, "mods/": true,
            "plugins/**": true, "plugins/": true,
            "resourcepacks/**": true, "resourcepacks/": true,
            "shaderpacks/**": true, "shaderpacks/": true,
            "datapacks/**": true, "datapacks/": true,
            "saves/*/datapacks/**": true, "saves/*/datapacks/": true,
            "world/datapacks/**": true, "world/datapacks/": true
        }
        var keptLines = []
        if (raw.length > 0) {
            var lines = raw.replace(/\r\n/g, "\n").split("\n")
            for (var j = 0; j < lines.length; ++j) {
                var ln = lines[j]
                var tl = ln.trim().toLowerCase().replace(/\\/g, "/")
                if (tl.length > 0 && (catManaged[tl] || itemPatSet[tl])) continue
                keptLines.push(ln)
            }
        }
        while (keptLines.length > 0 && keptLines[keptLines.length - 1].trim().length === 0) keptLines.pop()
        createCustomIgnoreEdit.text = keptLines.join("\n")

        createSnapPopup.open()
        newSnapLabelField.forceActiveFocus()
    }

    function assembleCreateIgnoreRules() {
        var lines = []
        var seen = ({})
        var pushUnique = function(s) {
            var t = (s || "").trim()
            if (t.length === 0) return
            var k = t.toLowerCase()
            if (seen[k]) return
            seen[k] = true
            lines.push(t)
        }

        if (!createIncludeMods) {
            pushUnique("mods/**")
            if (snapRoot.serverMode) pushUnique("plugins/**")
        }
        if (!snapRoot.serverMode && !createIncludePacks) pushUnique("resourcepacks/**")
        if (!snapRoot.serverMode && !createIncludeShaders) pushUnique("shaderpacks/**")
        if (!createIncludeDatapacks) {
            pushUnique("datapacks/**")
            if (snapRoot.serverMode) pushUnique("world/datapacks/**")
            else pushUnique("saves/*/datapacks/**")
        }

        var items = createIgnorableItems || []
        for (var i = 0; i < items.length; ++i) {
            var it = items[i]
            if (!isCategoryIncluded(it.category)) continue
            if (createExcludedMap[it.pattern]) {
                pushUnique(it.pattern)
            }
        }

        var customRaw = (createCustomIgnoreEdit.text || "").replace(/\r\n/g, "\n")
        if (customRaw.trim().length > 0) {
            var clines = customRaw.split("\n")
            for (var j = 0; j < clines.length; ++j) {
                var l = clines[j]
                if (l.trim().length === 0 || l.trim().charAt(0) === "#") {
                    lines.push(l)
                } else {
                    pushUnique(l)
                }
            }
        }
        return lines.join("\n")
    }

    function submitCreateSnapshot() {
        var lbl = newSnapLabelField.text
        if (blaze.instanceSnapshotsCount > 0) {
            createSnapPopup.close()
            blaze.createInstanceSnapshot(lbl)
            return
        }
        var rules = assembleCreateIgnoreRules()
        var saveToInst = createSaveIgnoreToInstance
        createSnapPopup.close()
        blaze.createInstanceSnapshotWithOptions(lbl, rules, saveToInst)
    }

    // Snapshot 3-dot menu & rollback modal state
    property string menuSnapId: ""
    property string menuSnapLabel: ""
    property string rollbackTargetId: ""
    property string rollbackTargetLabel: ""
    property bool rollbackIsDiscard: false
    property bool rollbackRestoreMods: true
    property bool rollbackRestoreConfigs: true
    property bool rollbackCreateRevertCommit: false

    readonly property bool viewingWorkingTree: selectedItemId === "__WORKING__"
    readonly property bool canRevertIndividualOptions: (viewingWorkingTree || compareVsCurrentMode) && !Boolean(fileDiffData.isBinary)

    readonly property var selectedSnapObj: {
        if (viewingWorkingTree) return null
        var list = blaze.instanceSnapshots || []
        for (var i = 0; i < list.length; ++i) {
            if (list[i].id === selectedItemId) return list[i]
        }
        return null
    }

    readonly property bool selectedIsHead: selectedSnapObj !== null && (Boolean(selectedSnapObj.isHead) || selectedSnapObj.id === blaze.headSnapshotId)

    readonly property int workingChangeCount: {
        var wd = workingDiffData || ({})
        if (!wd.valid) return 0
        var rtCnt = (wd.runtimeDiffs && wd.runtimeDiffs.length) ? wd.runtimeDiffs.length : 0
        return rtCnt +
               (wd.modsAdded || 0) + (wd.modsRemoved || 0) + (wd.modsUpdated || 0) + (wd.modsToggled || 0) +
               (wd.filesAdded || 0) + (wd.filesRemoved || 0) + (wd.filesModified || 0)
    }

    readonly property string activeBaseId: diffData.baseSnapshotId || ""

    function clearSelectedChanges() {
        selectedChangeMap = ({})
        selectedChangeCount = 0
    }

    function toggleChangeId(cid) {
        if (cid < 0) return
        var copy = Object.assign({}, selectedChangeMap)
        if (copy[cid]) delete copy[cid]
        else copy[cid] = true
        selectedChangeMap = copy
        var cnt = 0
        for (var k in copy) {
            if (copy.hasOwnProperty(k) && copy[k]) ++cnt
        }
        selectedChangeCount = cnt
    }

    function selectedChangeIdsList() {
        var out = []
        for (var k in selectedChangeMap) {
            if (selectedChangeMap.hasOwnProperty(k) && selectedChangeMap[k]) {
                out.push(parseInt(k))
            }
        }
        return out
    }

    function formatSnapSummary(s) {
        if (!s) return ""
        var parts = []
        if (s.mcVersion && s.mcVersion.length > 0) {
            var rt = (s.loader && s.loader.length > 0 ? s.loader : "Vanilla") + " " + s.mcVersion
            if (s.loaderVersion && s.loaderVersion.length > 0) rt += " (" + s.loaderVersion + ")"
            parts.push(rt)
        }
        parts.push((s.modCount || 0) + " mods")
        if ((s.resourcepackCount || 0) > 0) parts.push(s.resourcepackCount + " packs")
        if ((s.shaderCount || 0) > 0) parts.push(s.shaderCount + " shaders")
        if ((s.datapackCount || 0) > 0) parts.push(s.datapackCount + " datapacks")
        parts.push((s.configFileCount || 0) + " configs")
        return parts.join("  |  ")
    }

    function categoryTagLabel(cat) {
        if (cat === "resourcepacks") return "PACK"
        if (cat === "shaderpacks") return "SHADER"
        if (cat === "datapacks") return "DATAPACK"
        return "MOD"
    }

    function refreshWorkingTreeStatus() {
        var headId = blaze.headSnapshotId || ""
        if (headId.length === 0) {
            workingDiffData = ({})
            return
        }
        workingDiffData = blaze.computeSnapshotDiff(headId, "") || ({})
    }

    function ensureSelectionAndDiff() {
        var list = blaze.instanceSnapshots || []
        if (list.length === 0) {
            selectedItemId = ""
            diffData = ({})
            workingDiffData = ({})
            selectedDiffFile = ""
            fileDiffData = ({})
            clearSelectedChanges()
            return
        }
        refreshWorkingTreeStatus()

        if (selectedItemId !== "__WORKING__") {
            var exists = false
            for (var i = 0; i < list.length; ++i) {
                if (list[i].id === selectedItemId) { exists = true; break }
            }
            if (!exists) {
                selectedItemId = (workingChangeCount > 0) ? "__WORKING__" : (blaze.headSnapshotId || list[0].id)
                compareVsCurrentMode = false
            }
        }
        recomputeDiff()
    }

    function recomputeDiff() {
        clearSelectedChanges()
        if (!selectedItemId || selectedItemId.length === 0) {
            diffData = ({})
            selectedDiffFile = ""
            fileDiffData = ({})
            return
        }
        if (selectedItemId === "__WORKING__") {
            refreshWorkingTreeStatus()
            diffData = workingDiffData || ({})
        } else if (compareVsCurrentMode && !selectedIsHead) {
            // Compare selected past snapshot directly against live Working Tree (for cherry-picking options!)
            diffData = blaze.computeSnapshotDiff(selectedItemId, "") || ({})
        } else {
            if (selectedIsHead && compareVsCurrentMode) compareVsCurrentMode = false
            // Strict Git commit diff: Parent Snapshot -> This Snapshot (immutable!)
            diffData = blaze.computeSnapshotCommitDiff(selectedItemId) || ({})
        }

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
        clearSelectedChanges()
        if (!diffData.valid || !selectedDiffFile) {
            fileDiffData = ({})
            return
        }
        fileDiffData = blaze.computeSnapshotFileDiff(
            diffData.baseSnapshotId || "__EMPTY__",
            diffData.targetSnapshotId || "",
            selectedDiffFile
        ) || ({})
    }

    function openSnapshotMenu(anchorBtn, snap) {
        menuSnapId = snap.id || ""
        menuSnapLabel = snap.label || ""
        var ov = Overlay.overlay
        if (ov && anchorBtn) {
            var pt = anchorBtn.mapToItem(ov, anchorBtn.width - snapRowMenu.width, anchorBtn.height + 4)
            snapRowMenu.x = Math.max(8, Math.min(ov.width - snapRowMenu.width - 8, pt.x))
            var estH = 166
            snapRowMenu.y = (pt.y + estH > ov.height - 8)
                ? Math.max(8, pt.y - anchorBtn.height - estH - 8)
                : Math.max(8, pt.y)
        }
        snapRowMenu.open()
    }

    onVisibleChanged: {
        if (visible) {
            blaze.setSnapshotTargetMode(snapRoot.serverMode)
            ensureSelectionAndDiff()
        }
    }

    Connections {
        target: blaze
        function onSnapshotsChanged() {
            if (snapRoot.visible && blaze.snapshotTargetIsServer === snapRoot.serverMode) {
                snapRoot.ensureSelectionAndDiff()
            }
        }
        function onContentChanged() {
            if (snapRoot.visible && !snapRoot.serverMode && blaze.instanceSnapshotsCount > 0) {
                snapRoot.refreshWorkingTreeStatus()
                if (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode) snapRoot.recomputeDiff()
            }
        }
        function onServerContentChanged() {
            if (snapRoot.visible && snapRoot.serverMode && blaze.instanceSnapshotsCount > 0) {
                snapRoot.refreshWorkingTreeStatus()
                if (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode) snapRoot.recomputeDiff()
            }
        }
        function onServersChanged() {
            if (snapRoot.visible && snapRoot.serverMode) {
                if (blaze.snapshotTargetIsServer !== true) {
                    blaze.setSnapshotTargetMode(true)
                }
                if (blaze.instanceSnapshotsCount > 0 && !blaze.snapshotsBusy) {
                    snapRoot.refreshWorkingTreeStatus()
                    if (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode) snapRoot.recomputeDiff()
                }
            }
        }
        function onStateChanged() {
            if (snapRoot.visible && blaze.snapshotTargetIsServer === snapRoot.serverMode && blaze.instanceSnapshotsCount > 0 && !blaze.snapshotsBusy) {
                snapRoot.refreshWorkingTreeStatus()
                if (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode) snapRoot.recomputeDiff()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // =====================================================================
        // TOP TOOLBAR (Clean: Status, Refresh, Create Snapshot)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: blaze.instanceSnapshotsCount + " snapshot" + (blaze.instanceSnapshotsCount === 1 ? "" : "s") +
                      (blaze.instanceSnapshotsCount > 0 && blaze.instanceSnapshotsStorageLabel.length > 0
                       ? ("  |  " + blaze.instanceSnapshotsStorageLabel)
                       : "")
                color: blaze.themeTextSecondary
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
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
                    snapRoot.refreshWorkingTreeStatus()
                    snapRoot.recomputeDiff()
                }
            }

            TactileButton {
                visible: blaze.instanceSnapshotsCount === 0
                text: blaze.snapshotsBusy ? "Snapshotting..." : "+ Create Snapshot"
                variant: "emerald"
                fontSize: 10
                implicitHeight: 34
                enabledButton: !blaze.snapshotsBusy
                onClicked: snapRoot.openCreateSnapshotModal()
            }
        }

        // Running-instance/server checkout/restore block banner
        Rectangle {
            visible: snapRoot.targetRunning && blaze.instanceSnapshotsCount > 0
            Layout.fillWidth: true
            implicitHeight: runBlockLbl.implicitHeight + 14
            radius: blaze.themeRadiusControl
            color: blaze.themeDangerBg
            border.color: blaze.themeDangerBorder
            border.width: 1

            Text {
                id: runBlockLbl
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                text: snapRoot.serverMode
                      ? "This server is currently running — snapshot rollback, discard, and file restore are blocked until the server is stopped."
                      : "Minecraft is currently running for this instance — snapshot rollback, discard, and file restore are blocked until the game is stopped."
                color: blaze.themeDangerFg
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
        }

        // Crash / power-loss interrupted rollback recovery banner
        Rectangle {
            visible: Boolean(blaze.pendingCheckoutJournal && blaze.pendingCheckoutJournal.active)
            Layout.fillWidth: true
            implicitHeight: recBannerRow.implicitHeight + 16
            radius: blaze.themeRadiusControl
            color: "#2E2514"
            border.color: "#9E6D24"
            border.width: 1

            RowLayout {
                id: recBannerRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                Text {
                    text: "Interrupted rollback to '" + (blaze.pendingCheckoutJournal.targetLabel || "snapshot") + "' detected (crash or power loss)."
                    color: "#FFD080"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                TactileButton {
                    text: "Resume Rollback"
                    variant: "emerald"
                    fontSize: 9
                    implicitHeight: 28
                    enabledButton: !snapRoot.targetRunning && !blaze.snapshotsBusy
                    onClicked: blaze.recoverPendingCheckout(true)
                }

                TactileButton {
                    visible: (blaze.pendingCheckoutJournal.safetySnapshotId || "").length > 0
                    text: "Restore Pre-Rollback"
                    variant: "ghost"
                    fontSize: 9
                    implicitHeight: 28
                    enabledButton: !snapRoot.targetRunning && !blaze.snapshotsBusy
                    onClicked: blaze.recoverPendingCheckout(false)
                }

                TactileButton {
                    text: "Dismiss"
                    variant: "ghost"
                    fontSize: 9
                    implicitHeight: 28
                    enabledButton: !blaze.snapshotsBusy
                    onClicked: blaze.dismissPendingCheckoutJournal()
                }
            }
        }

        // =====================================================================
        // EMPTY STATE
        // =====================================================================
        Rectangle {
            visible: blaze.instanceSnapshotsCount === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard
            clip: true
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
                width: Math.min(520, parent.width - 48)
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "No Snapshots Yet"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: snapRoot.serverMode
                          ? "Click '+ Create Snapshot' above to record a Git-style commit of your server plugins, mods, server.properties, bukkit/spigot/purpur configs, ops, whitelist, and config/ files. Each snapshot stays immutable and lets you roll back full snapshots or individual config lines anytime."
                          : "Click '+ Create Snapshot' above to record a Git-style commit of your mods, resource packs, shaders, data packs, config/, kubejs/, options.txt, and shader settings. Each snapshot stays immutable and lets you roll back full snapshots or individual config options anytime."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
            }
        }

        // =====================================================================
        // MAIN SPLIT WORKSPACE: Left Git History | Right Diff Viewer
        // =====================================================================
        RowLayout {
            visible: blaze.instanceSnapshotsCount > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // LEFT COLUMN: Working Tree + Immutable Snapshot History
            Rectangle {
                Layout.preferredWidth: 280
                Layout.minimumWidth: 236
                Layout.maximumWidth: 310
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                clip: true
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
                        text: "WORKING TREE"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }

                    // Pinned Working Tree card (Uncommitted changes since HEAD)
                    Rectangle {
                        id: wtCard
                        readonly property bool isDirty: snapRoot.workingChangeCount > 0
                        readonly property bool isSel: snapRoot.viewingWorkingTree
                        Layout.fillWidth: true
                        implicitHeight: wtCol.implicitHeight + 16
                        radius: blaze.themeRadiusCard
                        color: isSel ? blaze.accentTint : (wtMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                        border.color: isSel ? blaze.accentBright : (isDirty ? "#9E6D24" : blaze.themeBorderSubtle)
                        border.width: 1

                        MouseArea {
                            id: wtMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                snapRoot.selectedItemId = "__WORKING__"
                                snapRoot.compareVsCurrentMode = false
                                snapRoot.recomputeDiff()
                            }
                        }

                        ColumnLayout {
                            id: wtCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: "Current Changes"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Rectangle {
                                    radius: blaze.themeRadiusSmall
                                    color: wtCard.isDirty ? "#2E2514" : blaze.themeSuccessBg
                                    border.color: wtCard.isDirty ? "#9E6D24" : blaze.themeSuccessBorder
                                    border.width: 1
                                    implicitWidth: wtTagLbl.implicitWidth + 10
                                    implicitHeight: 16
                                    Text {
                                        id: wtTagLbl
                                        anchors.centerIn: parent
                                        text: wtCard.isDirty ? (snapRoot.workingChangeCount + " UNCOMMITTED") : "CLEAN"
                                        color: wtCard.isDirty ? "#FFD080" : blaze.themeSuccessFg
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            Text {
                                text: snapRoot.workingChangeCount > 0
                                      ? "Uncommitted changes since HEAD"
                                      : "Matches latest HEAD snapshot"
                                color: blaze.themeTextDim
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                    Text {
                        text: "SNAPSHOT COMMITS"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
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
                            readonly property bool isSel: modelData.id === snapRoot.selectedItemId
                            readonly property bool isHeadSnap: Boolean(modelData.isHead) || (modelData.id === blaze.headSnapshotId)
                            width: Math.max(120, snapTimelineList.width - (snapTimelineList.ScrollBar.vertical.visible ? 10 : 0))
                            height: snapRowCol.implicitHeight + 16
                            radius: blaze.themeRadiusCard
                            clip: true
                            color: isSel ? blaze.accentTint : (sRowMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                            border.color: isSel ? blaze.accentBright : blaze.themeBorderSubtle
                            border.width: 1

                            MouseArea {
                                id: sRowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    snapRoot.selectedItemId = modelData.id
                                    snapRoot.compareVsCurrentMode = false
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
                                        onClicked: snapRoot.openSnapshotMenu(snapDotsBtn, modelData)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 5

                                    Rectangle {
                                        visible: isHeadSnap
                                        radius: blaze.themeRadiusSmall
                                        color: blaze.accentTint
                                        border.color: blaze.accentBright
                                        border.width: 1
                                        implicitWidth: headLbl.implicitWidth + 8
                                        implicitHeight: 16
                                        Text {
                                            id: headLbl
                                            anchors.centerIn: parent
                                            text: "HEAD"
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }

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
                                    text: snapRoot.formatSnapSummary(modelData)
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: Boolean(modelData.isDivergent) && (modelData.parentLabel || "").length > 0
                                    text: "Branched from: " + (modelData.parentLabel || "")
                                    color: "#9EC0FF"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT WORKSPACE: Diff Viewer (Rollback actions safely moved to 3-dot menu!)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                clip: true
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

                    // Clean Header: Title, Diff Subtitle, and Commit-vs-Current toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: snapRoot.viewingWorkingTree
                                      ? "Uncommitted Working Tree Changes"
                                      : (snapRoot.selectedSnapObj ? (snapRoot.selectedSnapObj.label || "Snapshot") : "Select a Snapshot")
                                color: blaze.themeTextPrimary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: {
                                    if (!snapRoot.diffData.valid) return "Select a snapshot on the left to inspect changes, or click '...' to roll back"
                                    if (snapRoot.viewingWorkingTree) {
                                        return "Diff since HEAD: " + (snapRoot.diffData.baseLabel || "HEAD") + "  ->  " + snapRoot.targetLabel
                                    }
                                    if (snapRoot.compareVsCurrentMode) {
                                        return "Comparing snapshot vs live: " + (snapRoot.diffData.baseLabel || "Snapshot") + "  ->  " + snapRoot.targetLabel
                                    }
                                    if (snapRoot.diffData.baseSnapshotId === "__EMPTY__") {
                                        return "Initial snapshot commit — " + snapRoot.formatSnapSummary(snapRoot.selectedSnapObj)
                                    }
                                    return "Commit diff: " + (snapRoot.diffData.baseLabel || "Parent") + "  ->  " + (snapRoot.diffData.targetLabel || "Snapshot")
                                }
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }

                        // Working Tree Actions (only shown when uncommitted changes exist!)
                        Row {
                            visible: snapRoot.viewingWorkingTree && snapRoot.workingChangeCount > 0 && blaze.headSnapshotId.length > 0
                            spacing: 6

                            TactileButton {
                                text: "Discard Changes"
                                variant: "danger"
                                fontSize: 10
                                implicitHeight: 30
                                enabledButton: !blaze.snapshotsBusy && !snapRoot.targetRunning
                                onClicked: {
                                    snapRoot.rollbackIsDiscard = true
                                    snapRoot.rollbackTargetId = blaze.headSnapshotId
                                    snapRoot.rollbackTargetLabel = "HEAD"
                                    snapRoot.rollbackRestoreMods = true
                                    snapRoot.rollbackRestoreConfigs = true
                                    rollbackConfirmPopup.open()
                                }
                            }

                            TactileButton {
                                text: blaze.snapshotsBusy ? "Committing..." : "Commit Changes"
                                variant: "emerald"
                                fontSize: 10
                                implicitHeight: 30
                                enabledButton: !blaze.snapshotsBusy
                                onClicked: snapRoot.openCreateSnapshotModal()
                            }
                        }

                        // Diff mode toggle on older (non-HEAD) snapshots only
                        Row {
                            visible: !snapRoot.viewingWorkingTree && snapRoot.selectedSnapObj !== null && !snapRoot.selectedIsHead
                            spacing: 6
                            TactileButton {
                                text: "Snapshot Diff"
                                variant: !snapRoot.compareVsCurrentMode ? "primary" : "ghost"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: {
                                    if (snapRoot.compareVsCurrentMode) {
                                        snapRoot.compareVsCurrentMode = false
                                        snapRoot.recomputeDiff()
                                    }
                                }
                            }
                            TactileButton {
                                text: "Compare vs Current"
                                variant: snapRoot.compareVsCurrentMode ? "primary" : "ghost"
                                fontSize: 10
                                implicitHeight: 30
                                onClicked: {
                                    if (!snapRoot.compareVsCurrentMode) {
                                        snapRoot.compareVsCurrentMode = true
                                        snapRoot.recomputeDiff()
                                    }
                                }
                            }
                        }
                    }

                    // Sub-view Switcher: Content (Mods/Packs/Shaders/Datapacks) vs Configs & Scripts
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        readonly property int runtimeChangeTotal: (snapRoot.diffData.runtimeDiffs && snapRoot.diffData.runtimeDiffs.length) ? snapRoot.diffData.runtimeDiffs.length : 0
                        readonly property int contentChangeTotal: runtimeChangeTotal +
                                                                  (snapRoot.diffData.modsAdded || 0) + (snapRoot.diffData.modsRemoved || 0) +
                                                                  (snapRoot.diffData.modsUpdated || 0) + (snapRoot.diffData.modsToggled || 0)
                        readonly property int fileChangeTotal: (snapRoot.diffData.filesAdded || 0) + (snapRoot.diffData.filesRemoved || 0) +
                                                               (snapRoot.diffData.filesModified || 0)

                        TactileButton {
                            text: "Mods & Runtime (" + parent.contentChangeTotal + ")"
                            variant: snapRoot.diffSubTab === "content" ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: snapRoot.diffSubTab = "content"
                        }

                        TactileButton {
                            text: "Configs & Scripts (" + parent.fileChangeTotal + ")"
                            variant: snapRoot.diffSubTab === "configs" ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 30
                            onClicked: snapRoot.diffSubTab = "configs"
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            visible: (snapRoot.diffData.modsAdded || 0) > 0 && snapRoot.diffSubTab === "content"
                            text: "+" + snapRoot.diffData.modsAdded + " added"
                            color: "#7CE8A5"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Text {
                            visible: (snapRoot.diffData.modsUpdated || 0) > 0 && snapRoot.diffSubTab === "content"
                            text: "~" + snapRoot.diffData.modsUpdated + " updated"
                            color: "#FFD080"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                        Text {
                            visible: (snapRoot.diffData.modsRemoved || 0) > 0 && snapRoot.diffSubTab === "content"
                            text: "-" + snapRoot.diffData.modsRemoved + " removed"
                            color: "#FF8B96"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                    // =========================================================
                    // VIEW A: RUNTIME + CONTENT DIFF LIST (MC/Loader/JVM + Mods/Packs/Shaders/Datapacks)
                    // =========================================================
                    ColumnLayout {
                        visible: snapRoot.diffSubTab === "content"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        // Runtime Changes Section (Minecraft Version, Mod Loader, Loader Version, Custom JVM Args)
                        ColumnLayout {
                            visible: (snapRoot.diffData.runtimeDiffs || []).length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: snapRoot.diffData.runtimeDiffs || []
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 42
                                    radius: blaze.themeRadiusControl
                                    clip: true
                                    color: blaze.themeBgCardAlt
                                    border.color: blaze.themeBorderSubtle
                                    border.width: 1

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 3
                                        color: "#6E98E8"
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 12
                                        spacing: 8

                                        Rectangle {
                                            radius: blaze.themeRadiusSmall
                                            color: "#1B2335"
                                            border.color: "#4D699B"
                                            border.width: 1
                                            implicitWidth: rtTagLbl.implicitWidth + 10
                                            implicitHeight: 20
                                            Text {
                                                id: rtTagLbl
                                                anchors.centerIn: parent
                                                text: "RUNTIME"
                                                color: "#9EC0FF"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }

                                        Text {
                                            text: modelData.label || modelData.field || "Runtime"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            text: {
                                                var o = (modelData.oldValue && modelData.oldValue.length > 0) ? modelData.oldValue : "(none)"
                                                var n = (modelData.newValue && modelData.newValue.length > 0) ? modelData.newValue : "(none)"
                                                if (snapRoot.diffData.baseSnapshotId === "__EMPTY__") return n
                                                return o + "  ->  " + n
                                            }
                                            color: "#FFD080"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            ListView {
                                id: contentDiffListView
                                anchors.fill: parent
                                clip: true
                                spacing: 8
                                boundsBehavior: Flickable.StopAtBounds
                                model: snapRoot.diffData.modDiffs || []
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            delegate: Rectangle {
                                readonly property string st: modelData.status || ""
                                readonly property string cat: modelData.category || "mods"
                                width: Math.max(120, contentDiffListView.width - (contentDiffListView.ScrollBar.vertical.visible ? 12 : 0))
                                height: 46
                                radius: blaze.themeRadiusControl
                                clip: true
                                color: blaze.themeBgCardAlt
                                border.color: blaze.themeBorderSubtle
                                border.width: 1

                                // Clean left status accent bar (eliminates stacked double-border visual clutter!)
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 3
                                    color: st === "removed" ? "#E85A68"
                                         : (st === "added" ? "#45C97B"
                                         : (st === "updated" ? "#E6A545" : "#6E98E8"))
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    // Status Badge
                                    Rectangle {
                                        radius: blaze.themeRadiusSmall
                                        color: st === "removed" ? blaze.themeDangerBg
                                             : (st === "added" ? blaze.themeSuccessBg
                                             : (st === "updated" ? "#2E2514" : "#1B2335"))
                                        border.color: st === "removed" ? blaze.themeDangerBorder
                                                    : (st === "added" ? blaze.themeSuccessBorder
                                                    : (st === "updated" ? "#9E6D24" : "#4D699B"))
                                        border.width: 1
                                        implicitWidth: mStLbl.implicitWidth + 10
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

                                    // Category Badge (MOD / PACK / SHADER / DATAPACK)
                                    Rectangle {
                                        radius: blaze.themeRadiusSmall
                                        color: blaze.themeBadgeBg
                                        border.color: blaze.themeBorder
                                        border.width: 1
                                        implicitWidth: catTagLbl.implicitWidth + 10
                                        implicitHeight: 20
                                        Text {
                                            id: catTagLbl
                                            anchors.centerIn: parent
                                            text: snapRoot.categoryTagLabel(cat)
                                            color: blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: (modelData.displayName || modelData.modId || "Item") +
                                              (modelData.worldName && modelData.worldName.length > 0 ? (" [" + modelData.worldName + "]") : "")
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: {
                                            if (st === "updated") return (modelData.oldVersion || "") + "  ->  " + (modelData.newVersion || "")
                                            if (st === "removed") return "Removed: " + (modelData.oldVersion || modelData.oldFile || "")
                                            if (st === "added") return (modelData.newVersion || modelData.newFile || "")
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
                                visible: (snapRoot.diffData.modDiffs || []).length === 0 && (snapRoot.diffData.runtimeDiffs || []).length === 0
                                anchors.centerIn: parent
                                width: Math.min(440, parent.width - 24)
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: snapRoot.viewingWorkingTree
                                      ? (snapRoot.serverMode
                                         ? "Working tree is clean — no uncommitted runtime, plugin, mod, or datapack changes since HEAD."
                                         : "Working tree is clean — no uncommitted runtime, mod, pack, shader, or datapack changes since HEAD.")
                                      : (snapRoot.compareVsCurrentMode
                                         ? (snapRoot.serverMode
                                            ? "Current server has identical runtime settings, plugins, mods, and datapacks as this snapshot."
                                            : "Current instance has identical runtime settings, mods, resource packs, shaders, and datapacks as this snapshot.")
                                         : (snapRoot.serverMode
                                            ? "No runtime, plugin, mod, or datapack changes in this snapshot commit."
                                            : "No runtime, mod, resource pack, shader, or datapack changes in this snapshot commit."))
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 12
                            }
                        }
                    }

                    // =========================================================
                    // VIEW B: CONFIG & SCRIPT SIDE-BY-SIDE DIFF WITH PER-OPTION REVERT
                    // =========================================================
                    RowLayout {
                        visible: snapRoot.diffSubTab === "configs"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        // Changed Files List (Left — clean 2-line cards, no overlapping tooltips)
                        Rectangle {
                            visible: (snapRoot.diffData.fileDiffs || []).length > 0
                            Layout.preferredWidth: 236
                            Layout.minimumWidth: 196
                            Layout.fillHeight: true
                            radius: blaze.themeRadiusControl
                            clip: true
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorderSubtle
                            border.width: 1

                            ListView {
                                id: fileDiffList
                                anchors.fill: parent
                                anchors.margins: 8
                                topMargin: 2
                                bottomMargin: 2
                                clip: true
                                spacing: 6
                                boundsBehavior: Flickable.StopAtBounds
                                model: snapRoot.diffData.fileDiffs || []
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                delegate: Rectangle {
                                    readonly property bool isCur: modelData.relPath === snapRoot.selectedDiffFile
                                    readonly property string fst: modelData.status || "modified"
                                    width: Math.max(120, fileDiffList.width - (fileDiffList.ScrollBar.vertical.visible ? 10 : 0))
                                    height: Math.max(48, fileCardCol.implicitHeight + 14)
                                    radius: blaze.themeRadiusSmall
                                    clip: true
                                    color: isCur ? blaze.accentTint : (fMa.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
                                    border.color: isCur ? blaze.accentBright : blaze.themeBorderSubtle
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

                                    ColumnLayout {
                                        id: fileCardCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 9
                                        anchors.rightMargin: 9
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Rectangle {
                                                radius: 3
                                                color: fst === "added" ? blaze.themeSuccessBg : (fst === "removed" ? blaze.themeDangerBg : "#2E2514")
                                                border.color: fst === "added" ? blaze.themeSuccessBorder : (fst === "removed" ? blaze.themeDangerBorder : "#9E6D24")
                                                border.width: 1
                                                implicitWidth: fStTxt.implicitWidth + 8
                                                implicitHeight: 16
                                                Text {
                                                    id: fStTxt
                                                    anchors.centerIn: parent
                                                    text: fst === "added" ? "ADD" : (fst === "removed" ? "DEL" : "MOD")
                                                    color: fst === "added" ? "#7CE8A5" : (fst === "removed" ? "#FF8B96" : "#FFD080")
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 8
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            Text {
                                                text: snapRoot.fileBaseName(modelData.relPath)
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            text: snapRoot.fileDirLabel(modelData.relPath)
                                            color: blaze.themeTextDim
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }

                        // Side-by-Side Line Diff Viewer with Per-Option Checkboxes (Right)
                        Rectangle {
                            visible: (snapRoot.diffData.fileDiffs || []).length > 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: blaze.themeRadiusControl
                            clip: true
                            color: "#090B0F"
                            border.color: blaze.themeBorderSubtle
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 0

                                // File Diff Header with Revert Selected Options + Restore Full File
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 38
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

                                        // Granular Per-Option Revert Button
                                        TactileButton {
                                            visible: snapRoot.canRevertIndividualOptions && snapRoot.selectedChangeCount > 0
                                            text: "Revert Selected (" + snapRoot.selectedChangeCount + ")"
                                            variant: "emerald"
                                            fontSize: 9
                                            implicitHeight: 26
                                            enabledButton: !snapRoot.targetRunning
                                            onClicked: {
                                                var snapId = snapRoot.viewingWorkingTree ? blaze.headSnapshotId : snapRoot.selectedItemId
                                                if (blaze.restoreSnapshotFileChanges(snapId, snapRoot.selectedDiffFile, snapRoot.selectedChangeIdsList())) {
                                                    snapRoot.refreshWorkingTreeStatus()
                                                    snapRoot.recomputeDiff()
                                                }
                                            }
                                        }

                                        TactileButton {
                                            visible: snapRoot.selectedDiffFile.length > 0 &&
                                                     (snapRoot.viewingWorkingTree ? blaze.headSnapshotId.length > 0 : snapRoot.selectedItemId.length > 0)
                                            text: "Restore Full File"
                                            variant: (snapRoot.canRevertIndividualOptions && snapRoot.selectedChangeCount > 0) ? "ghost" : "primary"
                                            fontSize: 9
                                            implicitHeight: 26
                                            enabledButton: !snapRoot.targetRunning
                                            onClicked: {
                                                var snapId = snapRoot.viewingWorkingTree ? blaze.headSnapshotId : snapRoot.selectedItemId
                                                if (blaze.restoreSnapshotFile(snapId, snapRoot.selectedDiffFile)) {
                                                    snapRoot.refreshWorkingTreeStatus()
                                                    snapRoot.recomputeDiff()
                                                }
                                            }
                                        }

                                        // Expand Diff Viewer Icon (opens near-fullscreen side-by-side modal)
                                        Rectangle {
                                            visible: snapRoot.selectedDiffFile.length > 0
                                            implicitWidth: 26
                                            implicitHeight: 26
                                            radius: blaze.themeRadiusSmall
                                            color: expandIconMa.containsMouse ? blaze.themeBgCardHover : "transparent"

                                            Canvas {
                                                anchors.centerIn: parent
                                                width: 16
                                                height: 16
                                                property color fg: expandIconMa.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                                property bool volcanic: blaze.isVolcanicTheme
                                                onFgChanged: requestPaint()
                                                onVolcanicChanged: requestPaint()
                                                onPaint: {
                                                    var ctx = getContext("2d")
                                                    ctx.clearRect(0, 0, width, height)
                                                    ctx.fillStyle = fg
                                                    ctx.strokeStyle = fg
                                                    if (volcanic) {
                                                        // Top-right expand arrow
                                                        ctx.fillRect(9, 2, 5, 2)
                                                        ctx.fillRect(12, 2, 2, 5)
                                                        ctx.fillRect(10, 4, 2, 2)
                                                        // Bottom-left expand arrow
                                                        ctx.fillRect(2, 12, 5, 2)
                                                        ctx.fillRect(2, 9, 2, 5)
                                                        ctx.fillRect(4, 10, 2, 2)
                                                    } else {
                                                        ctx.lineWidth = 1.6
                                                        ctx.lineCap = "round"
                                                        ctx.lineJoin = "round"
                                                        ctx.beginPath()
                                                        ctx.moveTo(9.5, 2.5); ctx.lineTo(13.5, 2.5); ctx.lineTo(13.5, 6.5)
                                                        ctx.moveTo(13.5, 2.5); ctx.lineTo(9.2, 6.8)
                                                        ctx.moveTo(6.5, 13.5); ctx.lineTo(2.5, 13.5); ctx.lineTo(2.5, 9.5)
                                                        ctx.moveTo(2.5, 13.5); ctx.lineTo(6.8, 9.2)
                                                        ctx.stroke()
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: expandIconMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: bigDiffPopup.open()
                                            }
                                        }
                                    }
                                }

                                // Helpful hint bar when selective option revert is active
                                Rectangle {
                                    visible: snapRoot.canRevertIndividualOptions && (snapRoot.fileDiffData.changeCount || 0) > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 24
                                    color: "#141A26"
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        Text {
                                            text: "Check individual changed options below to roll back only those lines while keeping your other edits."
                                            color: "#9DB2DF"
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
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
                                            visible: snapRoot.canRevertIndividualOptions
                                            Layout.preferredWidth: 28
                                            Layout.fillHeight: true
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            Layout.fillHeight: true
                                            clip: true
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 10
                                                text: snapRoot.viewingWorkingTree
                                                      ? "HEAD (SNAPSHOT)"
                                                      : (snapRoot.compareVsCurrentMode
                                                         ? "SNAPSHOT (RESTORE FROM)"
                                                         : (snapRoot.activeBaseId === "__EMPTY__" ? "INITIAL (EMPTY)" : "PARENT (BEFORE)"))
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
                                            clip: true
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 10
                                                text: (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode)
                                                      ? "CURRENT LIVE FILE"
                                                      : "SNAPSHOT (COMMIT)"
                                                color: "#84EDA9"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#252C3D" }

                                // Binary message OR Virtualized Side-by-Side Diff Rows
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true

                                    Text {
                                        visible: Boolean(snapRoot.fileDiffData.isBinary)
                                        anchors.centerIn: parent
                                        width: Math.min(360, parent.width - 24)
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: "Binary file changed — line diff unavailable. Use Restore Full File above to revert it."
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
                                        model: snapRoot.displayDiffRows
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                        delegate: Rectangle {
                                            id: diffRowItem
                                            readonly property bool isSep: Boolean(modelData.isSeparator)
                                            readonly property int cid: modelData.changeId !== undefined ? modelData.changeId : -1
                                            readonly property bool isChanged: !isSep && cid >= 0
                                            readonly property bool isChecked: isChanged && Boolean(snapRoot.selectedChangeMap[cid])
                                            readonly property real chkW: snapRoot.canRevertIndividualOptions ? 28 : 0
                                            readonly property real availW: Math.max(160, sbsListView.width - (sbsListView.ScrollBar.vertical.visible ? 10 : 0) - chkW - 1)
                                            readonly property real halfW: Math.floor(availW / 2)
                                            width: chkW + halfW * 2 + 1
                                            height: isSep ? 22 : 24
                                            color: isSep ? "#121722" : (isChecked ? "#1B2E24" : "transparent")

                                            // Collapsed unchanged-lines separator bar
                                            RowLayout {
                                                visible: diffRowItem.isSep
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 12
                                                Text {
                                                    text: "... " + (modelData.skippedCount || 0) + " unchanged line" +
                                                          ((modelData.skippedCount || 0) === 1 ? "" : "s") + " hidden (click to show full file) ..."
                                                    color: "#6B7894"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 9
                                                    horizontalAlignment: Text.AlignHCenter
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            MouseArea {
                                                visible: diffRowItem.isSep
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    snapRoot.changesOnlyDiff = false
                                                    bigDiffPopup.open()
                                                }
                                            }

                                            Row {
                                                visible: !diffRowItem.isSep
                                                anchors.fill: parent

                                                // PER-OPTION SELECTION GUTTER
                                                Item {
                                                    visible: snapRoot.canRevertIndividualOptions
                                                    width: diffRowItem.chkW
                                                    height: diffRowItem.height

                                                    Rectangle {
                                                        visible: diffRowItem.isChanged && Boolean(modelData.isChangeHead)
                                                        anchors.centerIn: parent
                                                        width: 14
                                                        height: 14
                                                        radius: 3
                                                        color: diffRowItem.isChecked ? "#2EA05E" : "#161B26"
                                                        border.color: diffRowItem.isChecked ? "#7CE8A5" : "#4F5D78"
                                                        border.width: 1

                                                        Text {
                                                            visible: diffRowItem.isChecked
                                                            anchors.centerIn: parent
                                                            text: "x"
                                                            color: "#FFFFFF"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 9
                                                            font.weight: Font.Bold
                                                        }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        enabled: diffRowItem.isChanged
                                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                        onClicked: snapRoot.toggleChangeId(diffRowItem.cid)
                                                    }
                                                }

                                                // LEFT HALF
                                                Rectangle {
                                                    width: diffRowItem.halfW
                                                    height: diffRowItem.height
                                                    color: diffRowItem.isChecked ? "#243D2E"
                                                         : (modelData.leftKind === "removed" ? "#2D1318"
                                                         : (modelData.leftKind === "empty" ? "#0D1017" : "transparent"))
                                                    clip: true
                                                    Row {
                                                        anchors.fill: parent
                                                        spacing: 6
                                                        Text {
                                                            width: 34
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            horizontalAlignment: Text.AlignRight
                                                            text: modelData.leftLine > 0 ? String(modelData.leftLine) : ""
                                                            color: modelData.leftKind === "removed" ? "#E07D89" : "#4E576B"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                        }
                                                        Text {
                                                            width: 10
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: modelData.leftKind === "removed" ? "-" : " "
                                                            color: "#FF7B89"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                        }
                                                        Text {
                                                            width: Math.max(10, parent.width - 56)
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: modelData.leftText || ""
                                                            color: modelData.leftKind === "removed" ? "#FFC2C9" : "#BCC4D6"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        enabled: snapRoot.canRevertIndividualOptions && diffRowItem.isChanged
                                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                        onClicked: snapRoot.toggleChangeId(diffRowItem.cid)
                                                    }
                                                }

                                                // CENTER DIVIDER
                                                Rectangle { width: 1; height: diffRowItem.height; color: "#252C3D" }

                                                // RIGHT HALF
                                                Rectangle {
                                                    width: diffRowItem.halfW
                                                    height: diffRowItem.height
                                                    color: diffRowItem.isChecked ? "#243D2E"
                                                         : (modelData.rightKind === "added" ? "#112B1C"
                                                         : (modelData.rightKind === "empty" ? "#0D1017" : "transparent"))
                                                    clip: true
                                                    Row {
                                                        anchors.fill: parent
                                                        spacing: 6
                                                        Text {
                                                            width: 34
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            horizontalAlignment: Text.AlignRight
                                                            text: modelData.rightLine > 0 ? String(modelData.rightLine) : ""
                                                            color: modelData.rightKind === "added" ? "#67D890" : "#4E576B"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                        }
                                                        Text {
                                                            width: 10
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: modelData.rightKind === "added" ? "+" : " "
                                                            color: "#67D890"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                        }
                                                        Text {
                                                            width: Math.max(10, parent.width - 56)
                                                            height: diffRowItem.height
                                                            verticalAlignment: Text.AlignVCenter
                                                            text: modelData.rightText || ""
                                                            color: modelData.rightKind === "added" ? "#B8F7CE" : "#BCC4D6"
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        enabled: snapRoot.canRevertIndividualOptions && diffRowItem.isChanged
                                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                        onClicked: snapRoot.toggleChangeId(diffRowItem.cid)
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
                                width: Math.min(440, parent.width - 24)
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: snapRoot.viewingWorkingTree
                                      ? "No uncommitted config, KubeJS, options.txt, or shader setting changes."
                                      : (snapRoot.compareVsCurrentMode
                                         ? "All config, KubeJS, options.txt, and shader settings currently match this snapshot."
                                         : "No config, KubeJS, options.txt, or shader setting changes in this commit.")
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
    // 3-DOT SNAPSHOT ROW ACTION MENU (Full Rollback, Rollback Configs, Rename, Delete)
    // =========================================================================
    Popup {
        id: snapRowMenu
        parent: Overlay.overlay
        width: 232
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
                implicitHeight: 34
                radius: blaze.themeRadiusSmall
                color: rbFullMa.containsMouse ? blaze.themeSuccessBg : "transparent"
                opacity: (!blaze.snapshotsBusy && !snapRoot.targetRunning) ? 1.0 : 0.45
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    text: snapRoot.targetRunning ? (snapRoot.serverMode ? "Full Rollback (Stop server)" : "Full Rollback (Stop game)") : "Full Rollback"
                    color: blaze.themeSuccessFg
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: rbFullMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !blaze.snapshotsBusy && !snapRoot.targetRunning
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        snapRowMenu.close()
                        snapRoot.rollbackIsDiscard = false
                        snapRoot.rollbackTargetId = snapRoot.menuSnapId
                        snapRoot.rollbackTargetLabel = snapRoot.menuSnapLabel
                        snapRoot.rollbackRestoreMods = true
                        snapRoot.rollbackRestoreConfigs = true
                        rollbackConfirmPopup.open()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 34
                radius: blaze.themeRadiusSmall
                color: rbCfgMa.containsMouse ? blaze.accentTint : "transparent"
                opacity: (!blaze.snapshotsBusy && !snapRoot.targetRunning) ? 1.0 : 0.45
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    text: snapRoot.targetRunning ? (snapRoot.serverMode ? "Rollback Configs (Stop server)" : "Rollback Configs (Stop game)") : "Rollback Configs Only"
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    id: rbCfgMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !blaze.snapshotsBusy && !snapRoot.targetRunning
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        snapRowMenu.close()
                        snapRoot.rollbackIsDiscard = false
                        snapRoot.rollbackTargetId = snapRoot.menuSnapId
                        snapRoot.rollbackTargetLabel = snapRoot.menuSnapLabel
                        snapRoot.rollbackRestoreMods = false
                        snapRoot.rollbackRestoreConfigs = true
                        rollbackConfirmPopup.open()
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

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
    // CREATE / COMMIT SNAPSHOT POPUP (with GUI Ignore Checkboxes + Custom Ignore Box)
    // =========================================================================
    Popup {
        id: createSnapPopup
        readonly property bool isFirstSnap: blaze.instanceSnapshotsCount === 0
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: isFirstSnap ? Math.min(600, Overlay.overlay ? Overlay.overlay.width - 48 : 600) : 440
        height: isFirstSnap ? Math.min(590, Overlay.overlay ? Overlay.overlay.height - 48 : 590) : 216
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
                spacing: 10

                Text {
                    text: createSnapPopup.isFirstSnap ? "Create Initial Snapshot" : "Commit Changes"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    visible: !createSnapPopup.isFirstSnap
                    text: "Records your uncommitted runtime, mod/pack, and config changes as a new snapshot commit on top of HEAD."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                TextField {
                    id: newSnapLabelField
                    Layout.fillWidth: true
                    implicitHeight: 36
                    placeholderText: "Snapshot label (e.g. Added shaders & resource packs)"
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
                    onAccepted: snapRoot.submitCreateSnapshot()
                }

                // Category Include/Ignore Checkboxes (Initial Snapshot Only)
                ColumnLayout {
                    visible: createSnapPopup.isFirstSnap
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "INCLUDE CATEGORIES (UNCHECK TO IGNORE)"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: snapRoot.serverMode
                                   ? [
                                       { key: "mods",          label: "Plugins / Mods" },
                                       { key: "datapacks",     label: "Data Packs" }
                                     ]
                                   : [
                                       { key: "mods",          label: "Mods" },
                                       { key: "resourcepacks", label: "Resource Packs" },
                                       { key: "shaderpacks",   label: "Shaders" },
                                       { key: "datapacks",     label: "Data Packs" }
                                     ]
                            delegate: Rectangle {
                                id: catChip
                                readonly property bool checked: snapRoot.isCategoryIncluded(modelData.key)
                                readonly property int cnt: snapRoot.countIgnorableInCat(modelData.key)
                                implicitWidth: catChkRow.implicitWidth + 16
                                implicitHeight: 30
                                radius: blaze.themeRadiusControl
                                color: checked ? blaze.themeBgCardAlt : blaze.themeDangerBg
                                border.color: checked ? (catMa.containsMouse ? blaze.accentBright : blaze.themeBorder) : blaze.themeDangerBorder
                                border.width: 1

                                Row {
                                    id: catChkRow
                                    anchors.centerIn: parent
                                    spacing: 7
                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: catChip.checked ? "#2EA05E" : "#161B26"
                                        border.color: catChip.checked ? "#7CE8A5" : "#4F5D78"
                                        border.width: 1
                                        Text {
                                            visible: catChip.checked
                                            anchors.centerIn: parent
                                            text: "x"
                                            color: "#FFFFFF"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.label + " (" + catChip.cnt + ")"
                                        color: catChip.checked ? blaze.themeTextPrimary : blaze.themeDangerFg
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                }

                                MouseArea {
                                    id: catMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.key === "mods") snapRoot.createIncludeMods = !snapRoot.createIncludeMods
                                        else if (modelData.key === "resourcepacks") snapRoot.createIncludePacks = !snapRoot.createIncludePacks
                                        else if (modelData.key === "shaderpacks") snapRoot.createIncludeShaders = !snapRoot.createIncludeShaders
                                        else if (modelData.key === "datapacks") snapRoot.createIncludeDatapacks = !snapRoot.createIncludeDatapacks
                                    }
                                }
                            }
                        }
                    }
                }

                // Individual Mods / Shaders / Resource Packs / Data Packs Checklist (Initial Snapshot Only)
                ColumnLayout {
                    visible: createSnapPopup.isFirstSnap
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "SELECT INDIVIDUAL ITEMS (UNCHECK TO IGNORE)"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                            Layout.fillWidth: true
                        }

                        Text {
                            text: snapRoot.createExcludedCount > 0
                                  ? (snapRoot.createExcludedCount + " item" + (snapRoot.createExcludedCount === 1 ? "" : "s") + " ignored")
                                  : "All selected items included"
                            color: snapRoot.createExcludedCount > 0 ? "#FFD080" : blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: snapRoot.serverMode
                                   ? [
                                       { id: "all",       label: "All" },
                                       { id: "mods",      label: "Plugins / Mods" },
                                       { id: "datapacks", label: "Data" }
                                     ]
                                   : [
                                       { id: "all",           label: "All" },
                                       { id: "mods",          label: "Mods" },
                                       { id: "shaderpacks",   label: "Shaders" },
                                       { id: "resourcepacks", label: "Packs" },
                                       { id: "datapacks",     label: "Data" }
                                     ]
                            delegate: TactileButton {
                                text: modelData.label
                                variant: snapRoot.createItemFilterCat === modelData.id ? "primary" : "ghost"
                                fontSize: 9
                                implicitHeight: 26
                                onClicked: snapRoot.createItemFilterCat = modelData.id
                            }
                        }

                        TextField {
                            Layout.fillWidth: true
                            implicitHeight: 26
                            text: snapRoot.createItemSearch
                            onTextChanged: snapRoot.createItemSearch = text
                            placeholderText: "Filter items..."
                            placeholderTextColor: blaze.themeTextDim
                            color: blaze.themeTextPrimary
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                            leftPadding: 8
                            background: Rectangle {
                                radius: blaze.themeRadiusSmall
                                color: blaze.themeBgCardAlt
                                border.color: parent.activeFocus ? blaze.accentBright : blaze.themeBorderSubtle
                                border.width: 1
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 110
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgCardAlt
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                        clip: true

                        ListView {
                            id: createItemsList
                            anchors.fill: parent
                            anchors.margins: 6
                            clip: true
                            spacing: 3
                            boundsBehavior: Flickable.StopAtBounds
                            model: snapRoot.createFilteredItems
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            delegate: Rectangle {
                                id: ciRow
                                readonly property bool catOn: snapRoot.isCategoryIncluded(modelData.category)
                                readonly property bool itemIncluded: catOn && !Boolean(snapRoot.createExcludedMap[modelData.pattern])
                                width: Math.max(120, createItemsList.width - (createItemsList.ScrollBar.vertical.visible ? 10 : 0))
                                height: 28
                                radius: blaze.themeRadiusSmall
                                color: ciMa.containsMouse ? blaze.themeBgCardHover : (itemIncluded ? "transparent" : "#1E1418")
                                opacity: catOn ? 1.0 : 0.48

                                MouseArea {
                                    id: ciMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: ciRow.catOn
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: snapRoot.toggleCreateExcludePattern(modelData.pattern)
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 3
                                        color: ciRow.itemIncluded ? "#2EA05E" : "#161B26"
                                        border.color: ciRow.itemIncluded ? "#7CE8A5" : "#4F5D78"
                                        border.width: 1
                                        Text {
                                            visible: ciRow.itemIncluded
                                            anchors.centerIn: parent
                                            text: "x"
                                            color: "#FFFFFF"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        radius: 3
                                        color: blaze.themeBadgeBg
                                        border.color: blaze.themeBorderSubtle
                                        border.width: 1
                                        implicitWidth: ciCatTxt.implicitWidth + 8
                                        implicitHeight: 16
                                        Text {
                                            id: ciCatTxt
                                            anchors.centerIn: parent
                                            text: snapRoot.categoryTagLabel(modelData.category)
                                            color: blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 8
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: (modelData.label || modelData.fileName || "") +
                                              (modelData.worldName && modelData.worldName.length > 0 ? (" [" + modelData.worldName + "]") : "")
                                        color: ciRow.itemIncluded ? blaze.themeTextPrimary : blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        visible: !ciRow.itemIncluded
                                        text: ciRow.catOn ? "IGNORED" : "CAT IGNORED"
                                        color: "#FF9CA6"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                        }

                        Text {
                            visible: snapRoot.createFilteredItems.length === 0
                            anchors.centerIn: parent
                            text: snapRoot.createIgnorableItems.length === 0
                                  ? "No mods, resource packs, shaders, or datapacks installed."
                                  : "No matching items."
                            color: blaze.themeTextDim
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                        }
                    }
                }

                // Custom File / Folder Ignore Text Box (Initial Snapshot Only)
                ColumnLayout {
                    visible: createSnapPopup.isFirstSnap
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "CUSTOM IGNORE FILES / FOLDERS (.GITIGNORE, ONE PER LINE)"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 74
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgInput
                        border.color: createCustomIgnoreEdit.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        clip: true

                        Flickable {
                            id: createIgnoreFlick
                            anchors.fill: parent
                            anchors.margins: 5
                            contentWidth: width
                            contentHeight: createCustomIgnoreEdit.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            TextArea {
                                id: createCustomIgnoreEdit
                                width: createIgnoreFlick.width - 10
                                height: Math.max(createIgnoreFlick.height, implicitHeight)
                                placeholderText: "e.g. config/my_local_mod.json\nscripts/dev/**\n!config/essential/keep.json"
                                placeholderTextColor: blaze.themeTextDim
                                color: blaze.themeTextPrimary
                                selectionColor: blaze.accentColor
                                selectedTextColor: "#FFFFFF"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                wrapMode: TextEdit.NoWrap
                                background: null
                                padding: 3
                            }
                        }
                    }
                }

                Item {
                    visible: !createSnapPopup.isFirstSnap
                    Layout.fillHeight: true
                }

                // Footer Row: Save ignore list toggle (Initial Snapshot Only) + Cancel / Submit
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Row {
                        visible: createSnapPopup.isFirstSnap
                        spacing: 7
                        Rectangle {
                            width: 15
                            height: 15
                            radius: 3
                            anchors.verticalCenter: parent.verticalCenter
                            color: snapRoot.createSaveIgnoreToInstance ? "#2EA05E" : "#161B26"
                            border.color: snapRoot.createSaveIgnoreToInstance ? "#7CE8A5" : "#4F5D78"
                            border.width: 1
                            Text {
                                visible: snapRoot.createSaveIgnoreToInstance
                                anchors.centerIn: parent
                                text: "x"
                                color: "#FFFFFF"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: snapRoot.createSaveIgnoreToInstance = !snapRoot.createSaveIgnoreToInstance
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: snapRoot.serverMode ? "Save ignore list to this server" : "Save ignore list to this instance"
                            color: blaze.themeTextSecondary
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 11
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: snapRoot.createSaveIgnoreToInstance = !snapRoot.createSaveIgnoreToInstance
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    TactileButton {
                        text: "Cancel"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: createSnapPopup.close()
                    }
                    TactileButton {
                        text: blaze.instanceSnapshotsCount === 0 ? "Create Snapshot" : "Commit Changes"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: snapRoot.submitCreateSnapshot()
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
                    text: "Delete '" + snapRoot.menuSnapLabel + "'? Child snapshots will re-link cleanly and unused blobs will be cleaned up."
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
    // ROLLBACK / DISCARD CONFIRM POPUP
    // =========================================================================
    Popup {
        id: rollbackConfirmPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: 496
        height: (!snapRoot.rollbackIsDiscard && snapRoot.rollbackRestoreMods) ? 344 : 264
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
                    text: snapRoot.rollbackIsDiscard
                          ? "Discard Uncommitted Changes?"
                          : (snapRoot.rollbackRestoreMods ? "Confirm Full Rollback" : "Confirm Configs Rollback")
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }

                Text {
                    text: {
                        if (snapRoot.rollbackIsDiscard) {
                            return snapRoot.serverMode
                                   ? ("Reset all uncommitted runtime, plugin, mod, and config changes in '" + snapRoot.targetName + "' back to the active HEAD snapshot?")
                                   : ("Reset all uncommitted runtime, mod, pack, shader, datapack, and config changes in '" + snapRoot.targetName + "' back to the active HEAD snapshot?")
                        }
                        var lbl = snapRoot.rollbackTargetLabel || "this snapshot"
                        if (snapRoot.rollbackRestoreMods) {
                            return snapRoot.serverMode
                                   ? ("Restore Minecraft version, platform, JVM args, plugins, mods, server.properties, and configs of '" + snapRoot.targetName + "' from '" + lbl + "'?")
                                   : ("Restore Minecraft version, loader, JVM args, mods, packs, shaders, datapacks, and configs of '" + snapRoot.targetName + "' from '" + lbl + "'?")
                        }
                        return snapRoot.serverMode
                               ? ("Restore server.properties, bukkit/spigot/purpur configs, ops, whitelist, and config/ files of '" + snapRoot.targetName + "' back to '" + lbl + "' (keeping current plugins and mods)?")
                               : ("Restore config/, defaultconfigs/, kubejs/, scripts/, global_packs/, options.txt, and shader/pack settings of '" + snapRoot.targetName + "' back to '" + lbl + "' (keeping current mods and packs)?")
                    }
                    color: blaze.themeTextSecondary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                // Non-destructive history mode choice (Full Rollback only)
                ColumnLayout {
                    visible: !snapRoot.rollbackIsDiscard && snapRoot.rollbackRestoreMods
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "TIMELINE HISTORY MODE"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TactileButton {
                            text: "Switch HEAD Here"
                            variant: !snapRoot.rollbackCreateRevertCommit ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: snapRoot.rollbackCreateRevertCommit = false
                        }

                        TactileButton {
                            text: "Restore as New Commit"
                            variant: snapRoot.rollbackCreateRevertCommit ? "primary" : "ghost"
                            fontSize: 10
                            implicitHeight: 32
                            onClicked: snapRoot.rollbackCreateRevertCommit = true
                        }
                    }

                    Text {
                        text: snapRoot.rollbackCreateRevertCommit
                              ? "Keeps history linear by recording the restored state as a new commit on top of HEAD."
                              : "Moves HEAD to this snapshot. Future commits from here will be labeled as branched without deleting newer snapshots."
                        color: blaze.themeTextDim
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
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
                        text: "Uncommitted changes are auto-saved to a safety snapshot, and any missing remote mods are verified before live files are touched."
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
                        text: snapRoot.rollbackIsDiscard
                              ? "Discard Changes"
                              : (snapRoot.rollbackRestoreMods
                                 ? (snapRoot.rollbackCreateRevertCommit ? "Restore as Commit" : "Rollback Everything")
                                 : "Rollback Configs")
                        variant: snapRoot.rollbackIsDiscard ? "danger" : "emerald"
                        fontSize: 10
                        implicitHeight: 36
                        enabledButton: !snapRoot.targetRunning && !blaze.snapshotsBusy
                        onClicked: {
                            rollbackConfirmPopup.close()
                            blaze.rollbackInstanceSnapshot(
                                snapRoot.rollbackTargetId,
                                snapRoot.rollbackRestoreMods,
                                snapRoot.rollbackRestoreConfigs,
                                !snapRoot.rollbackIsDiscard && snapRoot.rollbackRestoreMods && snapRoot.rollbackCreateRevertCommit
                            )
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // FULL-WINDOW EXPANDED SIDE-BY-SIDE CONFIG DIFF MODAL
    // =========================================================================
    Popup {
        id: bigDiffPopup
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.max(820, Overlay.overlay ? Overlay.overlay.width - 48 : 1120)
        height: Math.max(540, Overlay.overlay ? Overlay.overlay.height - 48 : 680)
        padding: 18
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: snapRoot.changesOnlyDiff = true

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.97; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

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
                spacing: 10

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            text: snapRoot.selectedDiffFile || "Config Diff Viewer"
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                        Text {
                            text: (snapRoot.diffData.baseLabel || "Snapshot") + "  ->  " + (snapRoot.diffData.targetLabel || snapRoot.targetLabel) +
                                  (!Boolean(snapRoot.fileDiffData.isBinary)
                                   ? ("   |   +" + (snapRoot.fileDiffData.linesAdded || 0) + "  -" + (snapRoot.fileDiffData.linesRemoved || 0))
                                   : "")
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        visible: !Boolean(snapRoot.fileDiffData.isBinary)
                        text: snapRoot.changesOnlyDiff ? "Changes Only" : "Full File"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 32
                        onClicked: snapRoot.changesOnlyDiff = !snapRoot.changesOnlyDiff
                    }

                    TactileButton {
                        visible: snapRoot.canRevertIndividualOptions && snapRoot.selectedChangeCount > 0
                        text: "Revert Selected (" + snapRoot.selectedChangeCount + ")"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 32
                        enabledButton: !snapRoot.targetRunning
                        onClicked: {
                            var snapId = snapRoot.viewingWorkingTree ? blaze.headSnapshotId : snapRoot.selectedItemId
                            if (blaze.restoreSnapshotFileChanges(snapId, snapRoot.selectedDiffFile, snapRoot.selectedChangeIdsList())) {
                                snapRoot.refreshWorkingTreeStatus()
                                snapRoot.recomputeDiff()
                            }
                        }
                    }

                    TactileButton {
                        visible: snapRoot.selectedDiffFile.length > 0 &&
                                 (snapRoot.viewingWorkingTree ? blaze.headSnapshotId.length > 0 : snapRoot.selectedItemId.length > 0)
                        text: "Restore Full File"
                        variant: (snapRoot.canRevertIndividualOptions && snapRoot.selectedChangeCount > 0) ? "ghost" : "primary"
                        fontSize: 10
                        implicitHeight: 32
                        enabledButton: !snapRoot.targetRunning
                        onClicked: {
                            var snapId = snapRoot.viewingWorkingTree ? blaze.headSnapshotId : snapRoot.selectedItemId
                            if (blaze.restoreSnapshotFile(snapId, snapRoot.selectedDiffFile)) {
                                snapRoot.refreshWorkingTreeStatus()
                                snapRoot.recomputeDiff()
                            }
                        }
                    }

                    TactileButton {
                        text: ""
                        iconKind: "close"
                        variant: "ghost"
                        implicitWidth: 32
                        implicitHeight: 32
                        onClicked: bigDiffPopup.close()
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                // Split Body: File List (Left) + Large Side-by-Side Diff (Right)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 268
                        Layout.minimumWidth: 220
                        Layout.fillHeight: true
                        radius: blaze.themeRadiusControl
                        clip: true
                        color: blaze.themeBgCardAlt
                        border.color: blaze.themeBorderSubtle
                        border.width: 1

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                color: "#11151E"
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    text: "CHANGED FILES (" + (snapRoot.diffData.fileDiffs || []).length + ")"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }
                            }

                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#252C3D" }

                            ListView {
                                id: bigFileList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                anchors.margins: 0
                                clip: true
                                spacing: 2
                                topMargin: 6
                                bottomMargin: 6
                                leftMargin: 6
                                rightMargin: 6
                                boundsBehavior: Flickable.StopAtBounds
                                model: snapRoot.diffData.fileDiffs || []
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                delegate: Rectangle {
                                    readonly property bool isCur: modelData.relPath === snapRoot.selectedDiffFile
                                    readonly property string fst: modelData.status || "modified"
                                    width: Math.max(120, bigFileList.width - 12 - (bigFileList.ScrollBar.vertical.visible ? 10 : 0))
                                    height: 44
                                    radius: blaze.themeRadiusSmall
                                    clip: true
                                    color: isCur ? blaze.accentTint : (bfMa.containsMouse ? blaze.themeBgCardHover : "transparent")

                                    Rectangle {
                                        visible: isCur
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 3
                                        color: blaze.accentBright
                                    }

                                    MouseArea {
                                        id: bfMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            snapRoot.selectedDiffFile = modelData.relPath
                                            snapRoot.recomputeFileDiff()
                                        }
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        anchors.topMargin: 5
                                        anchors.bottomMargin: 5
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Rectangle {
                                                width: 6
                                                height: 6
                                                radius: 3
                                                color: fst === "added" ? "#45C97B" : (fst === "removed" ? "#E85A68" : "#E6A545")
                                            }
                                            Text {
                                                text: fst === "added" ? "ADD" : (fst === "removed" ? "DEL" : "MOD")
                                                color: fst === "added" ? "#7CE8A5" : (fst === "removed" ? "#FF8B96" : "#FFD080")
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                            Text {
                                                text: snapRoot.fileBaseName(modelData.relPath)
                                                color: isCur ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                font.weight: isCur ? Font.Bold : Font.DemiBold
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            text: snapRoot.fileDirLabel(modelData.relPath)
                                            color: blaze.themeTextDim
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Large Side-by-Side Diff Panel
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: blaze.themeRadiusControl
                        clip: true
                        color: "#090B0F"
                        border.color: blaze.themeBorderSubtle
                        border.width: 1

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            Rectangle {
                                visible: snapRoot.canRevertIndividualOptions && (snapRoot.fileDiffData.changeCount || 0) > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: 28
                                color: "#141A26"
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    text: "Check individual changed options below to roll back only those lines while keeping your other edits."
                                    color: "#9DB2DF"
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 28
                                color: "#11151E"
                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 0
                                    Item {
                                        visible: snapRoot.canRevertIndividualOptions
                                        Layout.preferredWidth: 32
                                        Layout.fillHeight: true
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        Layout.fillHeight: true
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.leftMargin: 12
                                            text: snapRoot.viewingWorkingTree
                                                  ? "HEAD (SNAPSHOT)"
                                                  : (snapRoot.compareVsCurrentMode
                                                     ? "SNAPSHOT (RESTORE FROM)"
                                                     : (snapRoot.activeBaseId === "__EMPTY__" ? "INITIAL (EMPTY)" : "PARENT (BEFORE)"))
                                            color: "#FF9CA6"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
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
                                            anchors.leftMargin: 12
                                            text: (snapRoot.viewingWorkingTree || snapRoot.compareVsCurrentMode)
                                                  ? "CURRENT LIVE FILE"
                                                  : "SNAPSHOT (COMMIT)"
                                            color: "#84EDA9"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#252C3D" }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true

                                Text {
                                    visible: Boolean(snapRoot.fileDiffData.isBinary)
                                    anchors.centerIn: parent
                                    text: "Binary file changed — line diff unavailable. Use Restore Full File above to revert it."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 13
                                }

                                ListView {
                                    id: bigSbsListView
                                    visible: !Boolean(snapRoot.fileDiffData.isBinary)
                                    anchors.fill: parent
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: snapRoot.displayDiffRows
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    delegate: Rectangle {
                                        id: bigRowItem
                                        readonly property bool isSep: Boolean(modelData.isSeparator)
                                        readonly property int cid: modelData.changeId !== undefined ? modelData.changeId : -1
                                        readonly property bool isChanged: !isSep && cid >= 0
                                        readonly property bool isChecked: isChanged && Boolean(snapRoot.selectedChangeMap[cid])
                                        readonly property real chkW: snapRoot.canRevertIndividualOptions ? 32 : 0
                                        readonly property real availW: Math.max(200, bigSbsListView.width - (bigSbsListView.ScrollBar.vertical.visible ? 12 : 0) - chkW - 1)
                                        readonly property real halfW: Math.floor(availW / 2)
                                        width: chkW + halfW * 2 + 1
                                        height: isSep ? 26 : Math.max(26, Math.max(bigLeftTxt.implicitHeight, bigRightTxt.implicitHeight) + 8)
                                        color: isSep ? "#121722" : (isChecked ? "#1B2E24" : "transparent")

                                        // Collapsed unchanged-lines separator bar
                                        Text {
                                            visible: bigRowItem.isSep
                                            anchors.centerIn: parent
                                            text: "... " + (modelData.skippedCount || 0) + " unchanged line" +
                                                  ((modelData.skippedCount || 0) === 1 ? "" : "s") + " hidden (click to show full file) ..."
                                            color: "#6B7894"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                        }
                                        MouseArea {
                                            visible: bigRowItem.isSep
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: snapRoot.changesOnlyDiff = false
                                        }

                                        Row {
                                            visible: !bigRowItem.isSep
                                            anchors.fill: parent

                                            Item {
                                                visible: snapRoot.canRevertIndividualOptions
                                                width: bigRowItem.chkW
                                                height: bigRowItem.height
                                                Rectangle {
                                                    visible: bigRowItem.isChanged && Boolean(modelData.isChangeHead)
                                                    anchors.centerIn: parent
                                                    width: 16
                                                    height: 16
                                                    radius: 3
                                                    color: bigRowItem.isChecked ? "#2EA05E" : "#161B26"
                                                    border.color: bigRowItem.isChecked ? "#7CE8A5" : "#4F5D78"
                                                    border.width: 1
                                                    Text {
                                                        visible: bigRowItem.isChecked
                                                        anchors.centerIn: parent
                                                        text: "x"
                                                        color: "#FFFFFF"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                    }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    enabled: bigRowItem.isChanged
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: snapRoot.toggleChangeId(bigRowItem.cid)
                                                }
                                            }

                                            // LEFT HALF (wraps long lines so nothing is hidden!)
                                            Rectangle {
                                                width: bigRowItem.halfW
                                                height: bigRowItem.height
                                                color: bigRowItem.isChecked ? "#243D2E"
                                                     : (modelData.leftKind === "removed" ? "#2D1318"
                                                     : (modelData.leftKind === "empty" ? "#0D1017" : "transparent"))
                                                Row {
                                                    anchors.fill: parent
                                                    anchors.topMargin: 4
                                                    anchors.bottomMargin: 4
                                                    spacing: 8
                                                    Text {
                                                        width: 38
                                                        horizontalAlignment: Text.AlignRight
                                                        text: modelData.leftLine > 0 ? String(modelData.leftLine) : ""
                                                        color: modelData.leftKind === "removed" ? "#E07D89" : "#4E576B"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 11
                                                    }
                                                    Text {
                                                        width: 12
                                                        text: modelData.leftKind === "removed" ? "-" : " "
                                                        color: "#FF7B89"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                    }
                                                    Text {
                                                        id: bigLeftTxt
                                                        width: Math.max(20, parent.width - 68)
                                                        text: modelData.leftText || ""
                                                        color: modelData.leftKind === "removed" ? "#FFC2C9" : "#BCC4D6"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WrapAnywhere
                                                    }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    enabled: snapRoot.canRevertIndividualOptions && bigRowItem.isChanged
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: snapRoot.toggleChangeId(bigRowItem.cid)
                                                }
                                            }

                                            Rectangle { width: 1; height: bigRowItem.height; color: "#252C3D" }

                                            // RIGHT HALF (wraps long lines so nothing is hidden!)
                                            Rectangle {
                                                width: bigRowItem.halfW
                                                height: bigRowItem.height
                                                color: bigRowItem.isChecked ? "#243D2E"
                                                     : (modelData.rightKind === "added" ? "#112B1C"
                                                     : (modelData.rightKind === "empty" ? "#0D1017" : "transparent"))
                                                Row {
                                                    anchors.fill: parent
                                                    anchors.topMargin: 4
                                                    anchors.bottomMargin: 4
                                                    spacing: 8
                                                    Text {
                                                        width: 38
                                                        horizontalAlignment: Text.AlignRight
                                                        text: modelData.rightLine > 0 ? String(modelData.rightLine) : ""
                                                        color: modelData.rightKind === "added" ? "#67D890" : "#4E576B"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 11
                                                    }
                                                    Text {
                                                        width: 12
                                                        text: modelData.rightKind === "added" ? "+" : " "
                                                        color: "#67D890"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                    }
                                                    Text {
                                                        id: bigRightTxt
                                                        width: Math.max(20, parent.width - 68)
                                                        text: modelData.rightText || ""
                                                        color: modelData.rightKind === "added" ? "#B8F7CE" : "#BCC4D6"
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WrapAnywhere
                                                    }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    enabled: snapRoot.canRevertIndividualOptions && bigRowItem.isChanged
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: snapRoot.toggleChangeId(bigRowItem.cid)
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
}
