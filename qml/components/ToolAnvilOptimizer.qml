import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolAnvilData.js" as Anvil

// Minimal, game-native Minecraft Anvil Enchantment Workbench
Item {
    id: anvilRoot

    property string selectedItemId: "boots"
    property var manualBooks: []          // [ { enchId, level }, ... ] in user's order
    property var bookLevels: ({})         // user-selected level per book (defaults to maxLevel)
    property string viewPlanMode: "manual" // "manual" (Your Order) | "optimal" (Best Order)
    property string bottomTab: "books"     // "books" | "order"
    property bool showAllBooks: false
    property string bookSearch: ""

    property int currentStepIdx: -1
    property real sacrificeDropY: 0.0
    property real outputPulse: 1.0
    property real slotShakeX: 0.0
    property bool copiedFlash: false

    // Free drag-and-drop state
    property bool draggingBook: false
    property var draggedBook: null
    property real dragX: 0
    property real dragY: 0
    property bool dropTargetHot: false

    // Calm inline feedback when an incompatible / conflicting book is tested
    property bool rejectFlash: false
    property string hintText: ""
    property string hintBtnText: ""
    property string hintKind: ""          // "" | "swap" | "suggest"
    property string hintTargetId: ""
    property var hintConflictIds: []

    readonly property var currentItem: Anvil.getItem(selectedItemId)

    readonly property var selectedMap: {
        var m = {}
        for (var i = 0; i < manualBooks.length; ++i) {
            m[manualBooks[i].enchId] = manualBooks[i].level
        }
        return m
    }

    readonly property var manualPlan: Anvil.evaluateManualOrder(selectedItemId, manualBooks)
    readonly property var bestPlan: Anvil.optimizeAnvilOrder(selectedItemId, selectedMap, "xp")
    readonly property var activePlan: (viewPlanMode === "optimal") ? bestPlan : manualPlan
    readonly property int stepCount: (activePlan && activePlan.steps) ? activePlan.steps.length : 0
    readonly property var activeStep: (stepCount > 0 && currentStepIdx >= 0 && currentStepIdx < stepCount)
                                      ? activePlan.steps[currentStepIdx]
                                      : null

    readonly property int levelSavings: Math.max(0, manualPlan.totalLevels - bestPlan.totalLevels)
    readonly property bool hasBetterOrder: manualBooks.length >= 2 &&
                                           ((manualPlan.anyTooExpensive && !bestPlan.anyTooExpensive) || levelSavings > 0)

    readonly property string mcVer: {
        var v = String((blaze.activeBarInstance && blaze.activeBarInstance.mcVersion) || blaze.selectedVersion || "")
        return v.length > 0 ? v : "default"
    }

    function stripHex(colVal, fallback) {
        var s = String(colVal || fallback || "1A202D")
        if (s.charAt(0) === "#") s = s.substring(1)
        if (s.length === 8) s = s.substring(2)
        return s.length === 6 ? s : (fallback || "1A202D")
    }

    readonly property string guiThemePath: {
        var pHex  = stripHex(blaze.themeBgCard, "1B202C")
        var sHex  = stripHex(blaze.themeBgInput, "10141E")
        var hiHex = stripHex(blaze.themeBorderStrong, "3B455C")
        var loHex = stripHex(blaze.themeBgFrame, "090C12")
        return pHex + "/" + sHex + "/" + hiHex + "/" + loHex + "/" + (blaze.isLightTheme ? "1" : "0")
    }

    readonly property string anvilBgUrl:    "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/anvil_bg/" + guiThemePath
    readonly property string anvilFieldUrl: "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/anvil_field/" + guiThemePath
    readonly property string anvilErrorUrl: "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/anvil_error"
    readonly property string guiSlotUrl:    "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/slot/" + guiThemePath

    readonly property var visibleBookIds: {
        var src = showAllBooks ? Anvil.ALL_ENCHANT_IDS : (currentItem ? currentItem.enchants : [])
        var q = bookSearch.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var eid = src[i]
            var meta = Anvil.ENCHANTS[eid]
            if (!meta) continue
            if (meta.name.toLowerCase().indexOf(q) >= 0 || eid.indexOf(q) >= 0 || meta.sourceLabel.toLowerCase().indexOf(q) >= 0) {
                out.push(eid)
            }
        }
        return out
    }

    function clearHint() {
        rejectFlash = false
        hintText = ""
        hintBtnText = ""
        hintKind = ""
        hintTargetId = ""
        hintConflictIds = []
    }

    function selectItem(itemId) {
        clearHint()
        selectedItemId = itemId
        manualBooks = []
        viewPlanMode = "manual"
        bottomTab = "books"
        currentStepIdx = -1
    }

    function clearAll() {
        clearHint()
        manualBooks = []
        viewPlanMode = "manual"
        bottomTab = "books"
        currentStepIdx = -1
    }

    function removeBook(enchId) {
        clearHint()
        var out = []
        for (var i = 0; i < manualBooks.length; ++i) {
            if (manualBooks[i].enchId !== enchId) out.push(manualBooks[i])
        }
        manualBooks = out
        if (out.length === 0) {
            viewPlanMode = "manual"
            currentStepIdx = -1
        } else if (currentStepIdx >= activePlan.steps.length) {
            currentStepIdx = activePlan.steps.length - 1
        }
    }

    function levelFor(enchId) {
        if (bookLevels && bookLevels[enchId] > 0) return bookLevels[enchId]
        var m = Anvil.ENCHANTS[enchId]
        return m ? m.maxLevel : 1
    }

    function cycleLevel(enchId) {
        var m = Anvil.ENCHANTS[enchId]
        if (!m || m.maxLevel <= 1) return
        var cur = levelFor(enchId)
        var nextLvl = (cur > 1) ? (cur - 1) : m.maxLevel
        var copy = {}
        for (var k in bookLevels) copy[k] = bookLevels[k]
        copy[enchId] = nextLvl
        bookLevels = copy

        // If already applied on the item, update its level live so costs recalculate immediately
        var changed = false
        var updated = []
        for (var i = 0; i < manualBooks.length; ++i) {
            if (manualBooks[i].enchId === enchId) {
                updated.push({ enchId: enchId, level: nextLvl })
                changed = true
            } else {
                updated.push(manualBooks[i])
            }
        }
        if (changed) manualBooks = updated
    }

    function applyBook(enchId) {
        var meta = Anvil.ENCHANTS[enchId]
        if (!meta) return
        var lvl = levelFor(enchId)
        var label = Anvil.formatEnchLabel(enchId, lvl)

        // 1. Wrong gear type
        if (!Anvil.itemSupportsEnchant(selectedItemId, enchId)) {
            var fits = Anvil.compatibleItemsForEnchant(enchId)
            var sugg = Anvil.suggestCompatibleEnchant(selectedItemId, selectedMap)
            rejectFlash = true
            hintText = label + " doesn't go on " + currentItem.name +
                       (fits.length > 0 ? (" (use on " + fits.slice(0, 2).join(" or ") + ")") : "")
            if (sugg.length > 0 && Anvil.ENCHANTS[sugg]) {
                hintKind = "suggest"
                hintTargetId = sugg
                hintBtnText = "Add " + Anvil.formatEnchLabel(sugg, Anvil.ENCHANTS[sugg].maxLevel)
            } else {
                hintKind = ""
                hintBtnText = ""
            }
            rejectShakeAnim.restart()
            return
        }

        // 2. Conflicts with an enchantment already on this item
        var conflicts = Anvil.conflictsWithSelected(enchId, selectedMap)
        if (conflicts.length > 0) {
            var cNames = []
            for (var c = 0; c < conflicts.length; ++c) {
                var cm = Anvil.ENCHANTS[conflicts[c]]
                cNames.push(cm ? cm.name : conflicts[c])
            }
            rejectFlash = true
            hintText = "Can't mix " + label + " with " + cNames.join(" & ")
            hintKind = "swap"
            hintTargetId = enchId
            hintConflictIds = conflicts
            hintBtnText = "Switch"
            rejectShakeAnim.restart()
            return
        }

        // 3. Already applied -> remove cleanly
        for (var j = 0; j < manualBooks.length; ++j) {
            if (manualBooks[j].enchId === enchId) {
                removeBook(enchId)
                return
            }
        }

        // 4. Add to user's order and animate on the Anvil
        clearHint()
        var nextList = manualBooks.slice()
        nextList.push({ enchId: enchId, level: lvl })
        viewPlanMode = "manual"
        manualBooks = nextList
        currentStepIdx = nextList.length - 1
        combineAnim.restart()
    }

    function runHintAction() {
        if (hintKind === "swap" && hintTargetId.length > 0) {
            var kept = []
            for (var i = 0; i < manualBooks.length; ++i) {
                if (hintConflictIds.indexOf(manualBooks[i].enchId) < 0) kept.push(manualBooks[i])
            }
            var tid = hintTargetId
            var meta = Anvil.ENCHANTS[tid]
            clearHint()
            if (meta) kept.push({ enchId: tid, level: levelFor(tid) })
            viewPlanMode = "manual"
            manualBooks = kept
            currentStepIdx = kept.length - 1
            combineAnim.restart()
        } else if (hintKind === "suggest" && hintTargetId.length > 0) {
            var sid = hintTargetId
            clearHint()
            applyBook(sid)
        }
    }

    function showBestOrder() {
        if (manualBooks.length === 0) return
        clearHint()
        viewPlanMode = "optimal"
        bottomTab = "order"
        currentStepIdx = 0
        combineAnim.restart()
    }

    function selectStep(idx) {
        rejectFlash = false
        if (stepCount <= 0) return
        var clamped = Math.max(0, Math.min(idx, stepCount - 1))
        var forward = clamped > currentStepIdx
        currentStepIdx = clamped
        if (forward) combineAnim.restart()
    }

    function isPointInAnvil(px, py) {
        var pt = anvilCard.mapFromItem(anvilRoot, px, py)
        return pt.x >= -10 && pt.x <= anvilCard.width + 10 &&
               pt.y >= -10 && pt.y <= anvilCard.height + 10
    }

    SequentialAnimation {
        id: combineAnim
        NumberAnimation { target: anvilRoot; property: "sacrificeDropY"; from: -12; to: 0; duration: 180; easing.type: Easing.OutBounce }
        SequentialAnimation {
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.0; to: 1.16; duration: 100; easing.type: Easing.OutQuad }
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.16; to: 1.0; duration: 140; easing.type: Easing.OutBack }
        }
    }

    SequentialAnimation {
        id: rejectShakeAnim
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: -5; duration: 45 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: 5;  duration: 45 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: -3; duration: 40 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: 0;  duration: 35 }
    }

    Timer {
        id: copyTimer
        interval: 1400
        onTriggered: anvilRoot.copiedFlash = false
    }

    // Theme-matched Minecraft 18x18 inventory slot
    component McSlot: Item {
        id: mslot
        property bool active: false
        Image {
            id: sImg
            anchors.fill: parent
            source: anvilRoot.guiSlotUrl
            smooth: false
            mipmap: false
            fillMode: Image.Stretch
        }
        Rectangle {
            anchors.fill: parent
            visible: sImg.status !== Image.Ready
            color: blaze.themeBgInput
            border.color: blaze.themeBorder
            border.width: 1
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: mslot.active
            color: blaze.isLightTheme ? "#40FFFFFF" : "#26FFFFFF"
            border.color: blaze.accentBright
            border.width: 1
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // =====================================================================
        // ZONE 1: SLIM GEAR PICKER + CLEAR
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                contentWidth: gearRow.implicitWidth
                contentHeight: 34
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: gearRow
                    height: 34
                    spacing: 4
                    Repeater {
                        model: Anvil.ITEMS
                        delegate: McSlot {
                            id: gSlot
                            required property var modelData
                            width: 32
                            height: 32
                            anchors.verticalCenter: parent.verticalCenter
                            active: anvilRoot.selectedItemId === modelData.id || gHov.hovered

                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                kind: gSlot.modelData.icon
                            }
                            HoverHandler { id: gHov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: anvilRoot.selectItem(gSlot.modelData.id)
                            }
                            ToolTip.visible: gHov.hovered
                            ToolTip.delay: 140
                            ToolTip.text: gSlot.modelData.name
                        }
                    }
                }
            }

            // Single Clear Icon Button
            Rectangle {
                implicitWidth: 32
                implicitHeight: 32
                radius: blaze.themeRadiusControl
                opacity: anvilRoot.manualBooks.length > 0 ? 1.0 : 0.35
                color: clrHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
                HoverHandler { id: clrHov }
                ToolsIcon { anchors.centerIn: parent; width: 14; height: 14; kind: "reset"; ink: blaze.themeTextPrimary }
                MouseArea {
                    anchors.fill: parent
                    enabled: anvilRoot.manualBooks.length > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: anvilRoot.clearAll()
                }
                ToolTip.visible: clrHov.hovered; ToolTip.delay: 180; ToolTip.text: "Clear " + anvilRoot.currentItem.name
            }
        }

        // =====================================================================
        // ZONE 2: REAL MINECRAFT ANVIL + PLAIN-ENGLISH STEP LINE + CALM ADVICE
        // =====================================================================
        Rectangle {
            id: anvilCard
            Layout.fillWidth: true
            implicitHeight: anvilCol.implicitHeight + 16
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: anvilRoot.dropTargetHot
                              ? blaze.accentBright
                              : ((anvilRoot.rejectFlash || (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive))
                                 ? blaze.themeDangerBorder
                                 : blaze.themeBorder)
                border.width: anvilRoot.dropTargetHot ? 2 : 1
            }

            ColumnLayout {
                id: anvilCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6

                // Real Theme-Skinned Minecraft Anvil GUI (176x84 -> 352x168 @ 2x)
                Item {
                    id: anvilStage
                    Layout.fillWidth: true
                    readonly property real s: Math.min(2.0, Math.max(1.5, Math.floor((width / 176.0) * 4) / 4))
                    Layout.preferredHeight: Math.round(84 * s)

                    Item {
                        anchors.centerIn: parent
                        width: Math.round(176 * anvilStage.s)
                        height: Math.round(84 * anvilStage.s)
                        readonly property real s: anvilStage.s

                        Image {
                            id: bgImg
                            anchors.fill: parent
                            source: anvilRoot.anvilBgUrl
                            smooth: false
                            mipmap: false
                            fillMode: Image.Stretch
                        }

                        // Container title ("Repair & Name")
                        Text {
                            x: Math.round(60 * parent.s)
                            y: Math.round(6 * parent.s)
                            text: anvilRoot.viewPlanMode === "optimal" ? "Best Order" : "Repair & Name"
                            color: anvilRoot.viewPlanMode === "optimal" ? blaze.themeSuccessFg : blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: Math.max(8, Math.round(7.5 * parent.s))
                        }

                        // Vanilla Name Field
                        Item {
                            x: Math.round(59 * parent.s)
                            y: Math.round(20 * parent.s)
                            width: Math.round(110 * parent.s)
                            height: Math.round(16 * parent.s)

                            Image {
                                anchors.fill: parent
                                source: anvilRoot.anvilFieldUrl
                                smooth: false
                                mipmap: false
                                fillMode: Image.Stretch
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Math.round(4 * parent.parent.s)
                                anchors.rightMargin: Math.round(4 * parent.parent.s)
                                text: {
                                    if (anvilRoot.draggingBook && anvilRoot.draggedBook) return anvilRoot.draggedBook.name
                                    if (anvilRoot.activeStep) return "Step " + anvilRoot.activeStep.stepNum + " of " + anvilRoot.stepCount
                                    return anvilRoot.currentItem.name
                                }
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: Math.max(8, Math.round(6.5 * parent.parent.s))
                                elide: Text.ElideRight
                            }
                        }

                        // Left Slot (16x16 at 27, 47)
                        Item {
                            x: Math.round(27 * parent.s)
                            y: Math.round(47 * parent.s)
                            width: Math.round(16 * parent.s)
                            height: Math.round(16 * parent.s)
                            ToolsIcon {
                                anchors.fill: parent
                                kind: (!anvilRoot.activeStep || anvilRoot.activeStep.leftIsItem)
                                      ? anvilRoot.currentItem.icon
                                      : "enchanted_book"
                            }
                            Rectangle { anchors.fill: parent; visible: lHov.hovered; color: "#55FFFFFF" }
                            HoverHandler { id: lHov }
                            ToolTip.visible: lHov.hovered; ToolTip.delay: 140
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return anvilRoot.currentItem.name
                                var en = anvilRoot.activeStep.leftEnchs
                                return anvilRoot.activeStep.leftLabel + (en.length > 0 ? ("\n" + en.join("\n")) : "")
                            }
                        }

                        // Right Slot (16x16 at 76, 47) — Drop Target
                        Item {
                            x: Math.round(76 * parent.s) + anvilRoot.slotShakeX
                            y: Math.round(47 * parent.s)
                            width: Math.round(16 * parent.s)
                            height: Math.round(16 * parent.s)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -3
                                visible: anvilRoot.draggingBook
                                color: anvilRoot.dropTargetHot ? blaze.accentTint : "transparent"
                                border.color: blaze.accentBright
                                border.width: 2
                                radius: 2
                            }
                            ToolsIcon {
                                visible: anvilRoot.activeStep !== null
                                x: 0
                                y: anvilRoot.sacrificeDropY
                                width: parent.width
                                height: parent.height
                                kind: "enchanted_book"
                            }
                            Rectangle { anchors.fill: parent; visible: rHov.hovered; color: "#55FFFFFF" }
                            HoverHandler { id: rHov }
                            ToolTip.visible: rHov.hovered && anvilRoot.activeStep !== null; ToolTip.delay: 140
                            ToolTip.text: anvilRoot.activeStep ? anvilRoot.activeStep.rightEnchs.join("\n") : ""
                        }

                        // Red X sprite (28x21 at 99, 45) on Too Expensive or incompatible book
                        Image {
                            visible: anvilRoot.rejectFlash || (anvilRoot.activeStep !== null && anvilRoot.activeStep.tooExpensive)
                            x: Math.round(99 * parent.s)
                            y: Math.round(45 * parent.s)
                            width: Math.round(28 * parent.s)
                            height: Math.round(21 * parent.s)
                            source: anvilRoot.anvilErrorUrl
                            smooth: false
                            mipmap: false
                            fillMode: Image.Stretch
                        }

                        // Output Slot (16x16 at 134, 47)
                        Item {
                            x: Math.round(134 * parent.s)
                            y: Math.round(47 * parent.s)
                            width: Math.round(16 * parent.s)
                            height: Math.round(16 * parent.s)
                            ToolsIcon {
                                visible: anvilRoot.activeStep !== null && !anvilRoot.activeStep.tooExpensive
                                anchors.fill: parent
                                scale: anvilRoot.outputPulse
                                kind: (anvilRoot.activeStep && anvilRoot.activeStep.resultIsItem)
                                      ? anvilRoot.currentItem.icon
                                      : "enchanted_book"
                            }
                            Rectangle { anchors.fill: parent; visible: oHov.hovered; color: "#55FFFFFF" }
                            HoverHandler { id: oHov }
                            ToolTip.visible: oHov.hovered && anvilRoot.activeStep !== null; ToolTip.delay: 140
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return ""
                                if (anvilRoot.activeStep.tooExpensive) return "Too Expensive! (" + anvilRoot.activeStep.stepLevels + " levels)"
                                return anvilRoot.activeStep.resultLabel + "\n" + anvilRoot.activeStep.resultEnchs.join("\n")
                            }
                        }

                        // Vanilla Cost Text
                        Text {
                            visible: anvilRoot.activeStep !== null
                            anchors.right: parent.right
                            anchors.rightMargin: Math.round(8 * parent.s)
                            y: Math.round(68 * parent.s)
                            text: {
                                if (!anvilRoot.activeStep) return ""
                                if (anvilRoot.activeStep.tooExpensive) return "Too Expensive!"
                                return "Enchantment Cost: " + anvilRoot.activeStep.stepLevels
                            }
                            color: (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive) ? "#FF6060" : "#80FF20"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: Math.max(8, Math.round(6.8 * parent.s))
                        }
                    }
                }

                // ONE Plain-English Line describing exactly what is happening on this step
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: {
                            if (anvilRoot.draggingBook && anvilRoot.draggedBook) {
                                return "Drop " + anvilRoot.draggedBook.name + " onto your " + anvilRoot.currentItem.name
                            }
                            if (anvilRoot.activeStep) {
                                return anvilRoot.activeStep.stepNum + ". " + anvilRoot.activeStep.plainAction
                            }
                            return "Drag or click books below to enchant your " + anvilRoot.currentItem.name
                        }
                        color: anvilRoot.activeStep ? blaze.themeTextPrimary : blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        font.weight: anvilRoot.activeStep ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: anvilRoot.stepCount > 0
                        text: anvilRoot.activePlan.totalLevels + " lvls total"
                        color: anvilRoot.activePlan.anyTooExpensive ? blaze.themeDangerFg : "#80FF20"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }

                // ONE Calm Suggestion Bar (ONLY visible when there is a problem or a cheaper order!)
                Rectangle {
                    id: adviceBar
                    readonly property bool showHint: anvilRoot.hintText.length > 0
                    readonly property bool showSavings: !showHint && anvilRoot.viewPlanMode === "manual" && anvilRoot.hasBetterOrder
                    visible: showHint || showSavings
                    Layout.fillWidth: true
                    implicitHeight: adviceRow.implicitHeight + 10
                    radius: blaze.themeRadiusControl
                    color: (showHint || anvilRoot.manualPlan.anyTooExpensive) ? blaze.themeDangerBg : blaze.accentTint
                    border.color: (showHint || anvilRoot.manualPlan.anyTooExpensive) ? blaze.themeDangerBorder : blaze.accentBright
                    border.width: 1

                    RowLayout {
                        id: adviceRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: (adviceBar.showHint || anvilRoot.manualPlan.anyTooExpensive) ? blaze.themeDangerFg : blaze.accentSoft
                            text: {
                                if (adviceBar.showHint) return anvilRoot.hintText
                                if (anvilRoot.manualPlan.anyTooExpensive && !anvilRoot.bestPlan.anyTooExpensive) {
                                    return "Too Expensive in this order — reorder to drop it to " + anvilRoot.bestPlan.totalLevels + " levels total"
                                }
                                return "Cheaper order saves " + anvilRoot.levelSavings + " levels (" + anvilRoot.bestPlan.totalLevels + " instead of " + anvilRoot.manualPlan.totalLevels + ")"
                            }
                        }

                        Rectangle {
                            visible: (adviceBar.showHint && anvilRoot.hintBtnText.length > 0) || adviceBar.showSavings
                            implicitWidth: advBtnTxt.implicitWidth + 14
                            implicitHeight: 22
                            radius: blaze.themeRadiusSmall
                            color: advBtnHov.hovered ? blaze.accentBright : blaze.themeBgCard
                            border.color: blaze.accentBright
                            border.width: 1
                            HoverHandler { id: advBtnHov }
                            Text {
                                id: advBtnTxt
                                anchors.centerIn: parent
                                text: {
                                    if (adviceBar.showHint) return anvilRoot.hintBtnText
                                    return anvilRoot.manualPlan.anyTooExpensive ? "Fix Order" : "Show Best Order"
                                }
                                color: advBtnHov.hovered ? "#0B0E14" : blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (adviceBar.showHint) anvilRoot.runHintAction()
                                    else anvilRoot.showBestOrder()
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // ZONE 3: MINIMAL BOOKS SHELF  <->  CRYSTAL-CLEAR NUMBERED ORDER LIST
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            // Simple 2-way switcher: Books vs Order Steps
            Rectangle {
                implicitWidth: bkTabTxt.implicitWidth + 18
                implicitHeight: 26
                radius: blaze.themeRadiusControl
                color: anvilRoot.bottomTab === "books" ? blaze.accentTint : blaze.themeBgInput
                border.color: anvilRoot.bottomTab === "books" ? blaze.accentBright : blaze.themeBorder
                border.width: 1
                Text {
                    id: bkTabTxt
                    anchors.centerIn: parent
                    text: "Books"
                    color: anvilRoot.bottomTab === "books" ? blaze.accentSoft : blaze.themeTextSecondary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 9
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.bottomTab = "books"
                }
            }

            Rectangle {
                implicitWidth: ordTabTxt.implicitWidth + 18
                implicitHeight: 26
                radius: blaze.themeRadiusControl
                opacity: anvilRoot.stepCount > 0 ? 1.0 : 0.4
                color: anvilRoot.bottomTab === "order" ? blaze.accentTint : blaze.themeBgInput
                border.color: anvilRoot.bottomTab === "order" ? blaze.accentBright : blaze.themeBorder
                border.width: 1
                Text {
                    id: ordTabTxt
                    anchors.centerIn: parent
                    text: (anvilRoot.viewPlanMode === "optimal" ? "Best Order (" : "Steps (") + anvilRoot.stepCount + ")"
                    color: anvilRoot.bottomTab === "order" ? blaze.accentSoft : blaze.themeTextSecondary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 9
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: anvilRoot.stepCount > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: anvilRoot.bottomTab = "order"
                }
            }

            Item { Layout.fillWidth: true }

            // Contextual right-side control: search/All toggle in Books view, or Prev/Next/Copy in Order view
            Rectangle {
                visible: anvilRoot.bottomTab === "books"
                implicitWidth: allTogTxt.implicitWidth + 12
                implicitHeight: 26
                radius: blaze.themeRadiusControl
                color: anvilRoot.showAllBooks ? blaze.accentTint : blaze.themeBgInput
                border.color: anvilRoot.showAllBooks ? blaze.accentBright : blaze.themeBorder
                border.width: 1
                HoverHandler { id: allHov }
                Text {
                    id: allTogTxt
                    anchors.centerIn: parent
                    text: anvilRoot.showAllBooks ? "All Books" : anvilRoot.currentItem.name + " Only"
                    color: anvilRoot.showAllBooks ? blaze.accentSoft : blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 8
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.showAllBooks = !anvilRoot.showAllBooks
                }
                ToolTip.visible: allHov.hovered; ToolTip.delay: 200
                ToolTip.text: "Toggle between books for " + anvilRoot.currentItem.name + " or all 40 Minecraft books"
            }

            Row {
                visible: anvilRoot.bottomTab === "order" && anvilRoot.stepCount > 0
                spacing: 4

                Rectangle {
                    width: 26; height: 26; radius: blaze.themeRadiusControl
                    opacity: anvilRoot.currentStepIdx > 0 ? 1.0 : 0.35
                    color: pHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                    border.color: blaze.themeBorder; border.width: 1
                    HoverHandler { id: pHov }
                    ToolsIcon { anchors.centerIn: parent; width: 12; height: 12; kind: "prev"; ink: blaze.themeTextPrimary }
                    MouseArea {
                        anchors.fill: parent; enabled: anvilRoot.currentStepIdx > 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: anvilRoot.selectStep(anvilRoot.currentStepIdx - 1)
                    }
                    ToolTip.visible: pHov.hovered; ToolTip.delay: 180; ToolTip.text: "Previous step"
                }

                Rectangle {
                    width: 26; height: 26; radius: blaze.themeRadiusControl
                    opacity: anvilRoot.currentStepIdx < anvilRoot.stepCount - 1 ? 1.0 : 0.35
                    color: nHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                    border.color: blaze.themeBorder; border.width: 1
                    HoverHandler { id: nHov }
                    ToolsIcon { anchors.centerIn: parent; width: 12; height: 12; kind: "next"; ink: blaze.themeTextPrimary }
                    MouseArea {
                        anchors.fill: parent; enabled: anvilRoot.currentStepIdx < anvilRoot.stepCount - 1
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: anvilRoot.selectStep(anvilRoot.currentStepIdx + 1)
                    }
                    ToolTip.visible: nHov.hovered; ToolTip.delay: 180; ToolTip.text: "Next step"
                }

                Rectangle {
                    width: 26; height: 26; radius: blaze.themeRadiusControl
                    color: anvilRoot.copiedFlash ? blaze.themeSuccessBg : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: anvilRoot.copiedFlash ? blaze.themeSuccessBorder : blaze.themeBorder; border.width: 1
                    HoverHandler { id: cpHov }
                    ToolsIcon {
                        anchors.centerIn: parent; width: 13; height: 13; kind: "copy"
                        ink: anvilRoot.copiedFlash ? blaze.themeSuccessFg : blaze.themeTextPrimary
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var heading = anvilRoot.viewPlanMode === "optimal" ? "Best Order" : "Your Order"
                            blaze.copyToClipboard(Anvil.buildCopySummary(anvilRoot.selectedItemId, anvilRoot.activePlan, heading))
                            anvilRoot.copiedFlash = true
                            copyTimer.restart()
                        }
                    }
                    ToolTip.visible: cpHov.hovered; ToolTip.delay: 180; ToolTip.text: anvilRoot.copiedFlash ? "Copied!" : "Copy steps"
                }
            }
        }

        // ---------------------------------------------------------------------
        // 3A. CLEAN 2-COLUMN ENCHANTED BOOKS GRID (DRAG OR CLICK TO APPLY)
        // ---------------------------------------------------------------------
        ColumnLayout {
            visible: anvilRoot.bottomTab === "books"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6

            TextField {
                id: searchBox
                Layout.fillWidth: true
                implicitHeight: 26
                text: anvilRoot.bookSearch
                onTextChanged: anvilRoot.bookSearch = text
                placeholderText: "Search books..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 10
                leftPadding: 8
                background: Rectangle {
                    color: blaze.themeBgInput
                    radius: blaze.themeRadiusControl
                    border.color: searchBox.activeFocus ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
            }

            GridView {
                id: bookGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                interactive: !anvilRoot.draggingBook
                cellWidth: Math.floor(width / 2)
                cellHeight: 40
                boundsBehavior: Flickable.StopAtBounds
                model: anvilRoot.visibleBookIds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: bCell
                    required property var modelData
                    width: bookGrid.cellWidth
                    height: bookGrid.cellHeight

                    readonly property var meta: Anvil.ENCHANTS[modelData]
                    readonly property bool isOn: Boolean(anvilRoot.selectedMap && anvilRoot.selectedMap[modelData] > 0)
                    readonly property int curLvl: isOn ? anvilRoot.selectedMap[modelData] : anvilRoot.levelFor(modelData)
                    readonly property bool multiLvl: meta !== undefined && meta.maxLevel > 1
                    readonly property bool fits: Anvil.itemSupportsEnchant(anvilRoot.selectedItemId, modelData)
                    readonly property var confs: Anvil.conflictsWithSelected(modelData, anvilRoot.selectedMap)
                    readonly property bool bad: !isOn && (!fits || confs.length > 0)
                    readonly property string lbl: meta ? Anvil.formatEnchLabel(modelData, curLvl) : modelData

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: blaze.themeRadiusControl
                        color: bCell.isOn
                               ? blaze.accentTint
                               : (bCell.bad
                                  ? blaze.themeDangerBg
                                  : (bHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt))
                        border.color: bCell.isOn
                                      ? blaze.accentBright
                                      : (bCell.bad
                                         ? blaze.themeDangerBorder
                                         : (bHov.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 5
                            anchors.rightMargin: 5
                            spacing: 5

                            ToolsIcon {
                                width: 18
                                height: 18
                                implicitWidth: 18
                                implicitHeight: 18
                                kind: "enchanted_book"
                            }

                            Text {
                                Layout.fillWidth: true
                                text: bCell.meta ? bCell.meta.name : bCell.modelData
                                color: bCell.bad ? blaze.themeDangerFg : blaze.themeTextPrimary
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 10
                                font.weight: bCell.isOn ? Font.Bold : Font.Normal
                                elide: Text.ElideRight
                            }

                            // Tiny Treasure dot ONLY on treasure-only books
                            Rectangle {
                                visible: bCell.meta && bCell.meta.source === "treasure_only" && !bCell.isOn
                                width: 5
                                height: 5
                                radius: 2.5
                                color: "#B57CFF"
                            }

                            // Minimal clickable Roman numeral pill (click to cycle V -> IV -> III -> II -> I)
                            Rectangle {
                                visible: bCell.multiLvl
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 20
                                radius: 3
                                z: 3
                                color: lvlPillHov.hovered
                                       ? blaze.accentBright
                                       : (bCell.isOn ? blaze.themeBgCard : blaze.themeBgInput)
                                border.color: (lvlPillHov.hovered || bCell.isOn) ? blaze.accentBright : blaze.themeBorder
                                border.width: 1
                                HoverHandler { id: lvlPillHov }
                                Text {
                                    anchors.centerIn: parent
                                    text: Anvil.roman(bCell.curLvl)
                                    color: lvlPillHov.hovered
                                           ? "#0B0E14"
                                           : (bCell.isOn ? blaze.accentSoft : blaze.themeTextSecondary)
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 8
                                    font.weight: Font.Bold
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: anvilRoot.cycleLevel(bCell.modelData)
                                }
                                ToolTip.visible: lvlPillHov.hovered && !anvilRoot.draggingBook
                                ToolTip.delay: 160
                                ToolTip.text: "Level " + Anvil.roman(bCell.curLvl) + " (click to cycle I–" + Anvil.roman(bCell.meta ? bCell.meta.maxLevel : 1) + ")"
                            }

                            Text {
                                visible: bCell.isOn || bCell.bad
                                text: bCell.isOn ? "✓" : "!"
                                color: bCell.isOn ? blaze.accentSoft : blaze.themeDangerFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        HoverHandler { id: bHov }

                        MouseArea {
                            id: bDrag
                            anchors.fill: parent
                            anchors.rightMargin: bCell.multiLvl ? (bCell.isOn || bCell.bad ? 38 : 28) : 0
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: anvilRoot.draggingBook ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            preventStealing: true

                            property real px: 0
                            property real py: 0
                            property bool moved: false

                            onPressed: function(mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    anvilRoot.cycleLevel(bCell.modelData)
                                    return
                                }
                                px = mouse.x
                                py = mouse.y
                                moved = false
                            }
                            onPositionChanged: function(mouse) {
                                if (!(mouse.buttons & Qt.LeftButton)) return
                                var dx = mouse.x - px
                                var dy = mouse.y - py
                                if (!moved && (dx * dx + dy * dy) > 36) {
                                    moved = true
                                    anvilRoot.draggingBook = true
                                    anvilRoot.draggedBook = { enchId: bCell.modelData, name: bCell.lbl }
                                }
                                if (moved) {
                                    var pt = bDrag.mapToItem(anvilRoot, mouse.x, mouse.y)
                                    anvilRoot.dragX = pt.x
                                    anvilRoot.dragY = pt.y
                                    anvilRoot.dropTargetHot = anvilRoot.isPointInAnvil(pt.x, pt.y)
                                }
                            }
                            onReleased: function(mouse) {
                                if (mouse.button !== Qt.LeftButton) return
                                if (moved) {
                                    var pt = bDrag.mapToItem(anvilRoot, mouse.x, mouse.y)
                                    var ok = anvilRoot.isPointInAnvil(pt.x, pt.y)
                                    var picked = anvilRoot.draggedBook
                                    anvilRoot.draggingBook = false
                                    anvilRoot.draggedBook = null
                                    anvilRoot.dropTargetHot = false
                                    if (ok && picked) anvilRoot.applyBook(picked.enchId)
                                } else {
                                    anvilRoot.applyBook(bCell.modelData)
                                }
                                moved = false
                            }
                            onCanceled: {
                                anvilRoot.draggingBook = false
                                anvilRoot.draggedBook = null
                                anvilRoot.dropTargetHot = false
                                moved = false
                            }
                        }

                        ToolTip.visible: bHov.hovered && !lvlPillHov.hovered && !anvilRoot.draggingBook && bCell.meta !== undefined
                        ToolTip.delay: 180
                        ToolTip.text: {
                            if (!bCell.meta) return ""
                            var line1 = bCell.lbl + "  (" + bCell.meta.sourceLabel + ")"
                            if (!bCell.fits) return line1 + "\nDoesn't fit on " + anvilRoot.currentItem.name
                            if (bCell.confs.length > 0) {
                                var cn = Anvil.ENCHANTS[bCell.confs[0]] ? Anvil.ENCHANTS[bCell.confs[0]].name : bCell.confs[0]
                                return line1 + "\nConflicts with " + cn
                            }
                            var extra = bCell.multiLvl ? " · Right-click to change level" : ""
                            return line1 + (bCell.isOn ? ("\nClick to remove" + extra) : ("\nDrag onto Anvil or click to add" + extra))
                        }
                    }
                }
            }
        }

        // ---------------------------------------------------------------------
        // 3B. CRYSTAL-CLEAR NUMBERED ANVIL STEPS LIST (CLICK ANY STEP TO SEE IT!)
        // ---------------------------------------------------------------------
        ListView {
            visible: anvilRoot.bottomTab === "order"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 5
            boundsBehavior: Flickable.StopAtBounds
            model: anvilRoot.activePlan ? anvilRoot.activePlan.steps : []
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Rectangle {
                id: sCard
                required property var modelData
                required property int index
                readonly property bool isCur: index === anvilRoot.currentStepIdx

                width: parent ? (parent.width - 4) : 340
                height: 44
                radius: blaze.themeRadiusControl
                color: isCur
                       ? blaze.accentTint
                       : (scHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                border.color: modelData.tooExpensive
                              ? blaze.themeDangerBorder
                              : (isCur ? blaze.accentBright : blaze.themeBorderSubtle)
                border.width: 1

                HoverHandler { id: scHov }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 10
                    spacing: 8

                    // Step number circle
                    Rectangle {
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        radius: 10
                        color: isCur ? blaze.accentBright : blaze.themeBgInput
                        border.color: isCur ? blaze.accentSoft : blaze.themeBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: String(sCard.modelData.stepNum)
                            color: isCur ? "#0B0E14" : blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    // Plain-English instruction ("Combine Protection IV + Soul Speed III" or "Put ... on Boots")
                    Text {
                        Layout.fillWidth: true
                        text: sCard.modelData.plainAction
                        color: blaze.themeTextPrimary
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 11
                        font.weight: isCur ? Font.Bold : Font.Normal
                        elide: Text.ElideRight
                    }

                    // Simple level cost
                    Text {
                        text: sCard.modelData.tooExpensive ? "Too Exp!" : (sCard.modelData.stepLevels + " lvls")
                        color: sCard.modelData.tooExpensive ? blaze.themeDangerFg : "#80FF20"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.selectStep(sCard.index)
                }

                ToolTip.visible: scHov.hovered
                ToolTip.delay: 200
                ToolTip.text: "Left slot: " + sCard.modelData.leftLabel +
                              "\nRight slot: " + sCard.modelData.rightLabel +
                              "\nCost: " + sCard.modelData.stepLevels + " levels"
            }
        }
    }

    // Floating dragged Enchanted Book
    Item {
        visible: anvilRoot.draggingBook && anvilRoot.draggedBook !== null
        z: 999
        x: anvilRoot.dragX - 16
        y: anvilRoot.dragY - 16
        width: 32
        height: 32
        ToolsIcon {
            anchors.centerIn: parent
            width: 28
            height: 28
            scale: anvilRoot.dropTargetHot ? 1.15 : 1.0
            Behavior on scale { NumberAnimation { duration: 80 } }
            kind: "enchanted_book"
        }
    }
}
