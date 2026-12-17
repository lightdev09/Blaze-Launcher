import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolAnvilData.js" as Anvil

// Real Theme-Skinned Minecraft Anvil GUI + Free Drag-and-Drop Enchanted Books + Live Order & Conflict Advisor
Item {
    id: anvilRoot

    property string selectedItemId: "boots"
    // User's exact applied book sequence: [ { enchId, level }, ... ]
    property var manualBooks: []
    // Preferred level chosen for each book in the shelf before dragging (defaults to maxLevel)
    property var shelfLevels: ({})

    // "manual" = user's own drag/click order | "optimal" = DP binary-tree optimal order
    property string viewPlanMode: "manual"
    property string optMode: "xp"        // "xp" (min total XP) | "levels" (min peak step)
    property string subTab: "books"      // "books" | "steps"
    property bool showAllBooks: false    // false = item-compatible books | true = all 40 MC books (to test incompatibles!)
    property string bookSearch: ""

    property int currentStepIdx: -1      // -1 = empty base item | 0..stepCount-1 = active combine step
    property bool stepPlaying: false
    property real sacrificeDropY: 0.0
    property real outputPulse: 1.0
    property real slotShakeX: 0.0
    property bool copiedFlash: false

    // Free drag-and-drop state
    property bool draggingBook: false
    property var draggedBook: null       // { enchId, level, name }
    property real dragX: 0
    property real dragY: 0
    property bool dropTargetHot: false

    // Live incompatibility / advisor feedback state
    property bool rejectFlash: false
    property string advisorBannerText: ""
    property string advisorActionLabel: ""
    property string advisorActionKind: ""   // "" | "swap" | "suggest_book" | "use_optimal"
    property string advisorTargetEnchId: ""
    property var advisorConflictIds: []

    readonly property var currentItem: Anvil.getItem(selectedItemId)

    // Selected map derived from manualBooks up to full sequence
    readonly property var selectedMap: {
        var m = {}
        for (var i = 0; i < manualBooks.length; ++i) {
            m[manualBooks[i].enchId] = manualBooks[i].level
        }
        return m
    }

    readonly property var manualPlan: Anvil.evaluateManualOrder(selectedItemId, manualBooks)
    readonly property var optimalPlan: Anvil.optimizeAnvilOrder(selectedItemId, selectedMap, optMode)
    readonly property var activePlan: (viewPlanMode === "optimal") ? optimalPlan : manualPlan
    readonly property int stepCount: (activePlan && activePlan.steps) ? activePlan.steps.length : 0
    readonly property var activeStep: (stepCount > 0 && currentStepIdx >= 0 && currentStepIdx < stepCount)
                                      ? activePlan.steps[currentStepIdx]
                                      : null

    // Savings calculation comparing user's order against optimal binary-tree order
    readonly property int levelSavings: Math.max(0, manualPlan.totalLevels - optimalPlan.totalLevels)
    readonly property int xpSavings: Math.max(0, manualPlan.totalXp - optimalPlan.totalXp)
    readonly property bool manualSuboptimal: manualBooks.length >= 2 &&
                                             (manualPlan.anyTooExpensive && !optimalPlan.anyTooExpensive ||
                                              levelSavings > 0 || xpSavings > 0)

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
            if (meta.name.toLowerCase().indexOf(q) >= 0 ||
                eid.indexOf(q) >= 0 ||
                meta.sourceLabel.toLowerCase().indexOf(q) >= 0) {
                out.push(eid)
            }
        }
        return out
    }

    function bookLevelFor(enchId) {
        if (shelfLevels && shelfLevels[enchId] > 0) return shelfLevels[enchId]
        var e = Anvil.ENCHANTS[enchId]
        return e ? e.maxLevel : 1
    }

    function setShelfLevel(enchId, lvl) {
        var next = {}
        for (var k in shelfLevels) next[k] = shelfLevels[k]
        next[enchId] = lvl
        shelfLevels = next
        // If already applied on the item, update its level live as well
        var found = false
        var list = []
        for (var i = 0; i < manualBooks.length; ++i) {
            if (manualBooks[i].enchId === enchId) {
                list.push({ enchId: enchId, level: lvl })
                found = true
            } else {
                list.push(manualBooks[i])
            }
        }
        if (found) manualBooks = list
    }

    function clearAdvisorBanner() {
        rejectFlash = false
        advisorBannerText = ""
        advisorActionLabel = ""
        advisorActionKind = ""
        advisorTargetEnchId = ""
        advisorConflictIds = []
    }

    function selectItem(itemId) {
        stopPlayback()
        clearAdvisorBanner()
        selectedItemId = itemId
        manualBooks = []
        viewPlanMode = "manual"
        currentStepIdx = -1
    }

    function clearAll() {
        stopPlayback()
        clearAdvisorBanner()
        manualBooks = []
        viewPlanMode = "manual"
        currentStepIdx = -1
    }

    function removeBookById(enchId) {
        stopPlayback()
        clearAdvisorBanner()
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

    // Core free-experimentation handler: applies ANY dragged/clicked book onto the Anvil
    // and runs live compatibility, conflict, "Too Expensive!", and optimal-order checks!
    function tryApplyBook(enchId, level) {
        stopPlayback()
        var meta = Anvil.ENCHANTS[enchId]
        if (!meta) return
        var lvl = (level && level > 0) ? level : bookLevelFor(enchId)
        var bookTitle = Anvil.formatEnchLabel(enchId, lvl)

        // 1. Check if this book is incompatible with the chosen gear item
        if (!Anvil.itemSupportsEnchant(selectedItemId, enchId)) {
            var fits = Anvil.compatibleItemsForEnchant(enchId)
            var sugg = Anvil.suggestCompatibleEnchant(selectedItemId, selectedMap)
            rejectFlash = true
            advisorBannerText = bookTitle + " cannot be applied to " + currentItem.name +
                                (fits.length > 0 ? (" (fits: " + fits.slice(0, 3).join(", ") + ")") : "")
            if (sugg.length > 0 && Anvil.ENCHANTS[sugg]) {
                advisorActionKind = "suggest_book"
                advisorTargetEnchId = sugg
                advisorActionLabel = "Try " + Anvil.formatEnchLabel(sugg, Anvil.ENCHANTS[sugg].maxLevel)
            } else {
                advisorActionKind = ""
                advisorActionLabel = ""
            }
            rejectShakeAnim.restart()
            return
        }

        // 2. Check if this book conflicts with an already-applied enchantment (e.g. Mending vs Infinity)
        var conflicts = Anvil.conflictsWithSelected(enchId, selectedMap)
        if (conflicts.length > 0) {
            var conflictNames = []
            for (var c = 0; c < conflicts.length; ++c) {
                var cm = Anvil.ENCHANTS[conflicts[c]]
                conflictNames.push(cm ? cm.name : conflicts[c])
            }
            rejectFlash = true
            advisorBannerText = bookTitle + " conflicts with " + conflictNames.join(" & ") + " on " + currentItem.name
            advisorActionKind = "swap"
            advisorTargetEnchId = enchId
            advisorConflictIds = conflicts
            advisorActionLabel = "Swap to " + bookTitle
            rejectShakeAnim.restart()
            return
        }

        // 3. Check if already applied (upgrade level if higher, or toggle/remove info if identical)
        for (var j = 0; j < manualBooks.length; ++j) {
            if (manualBooks[j].enchId === enchId) {
                if (manualBooks[j].level !== lvl) {
                    setShelfLevel(enchId, lvl)
                    clearAdvisorBanner()
                    combineAnim.restart()
                } else {
                    rejectFlash = true
                    advisorBannerText = bookTitle + " is already applied on " + currentItem.name + " (click again on shelf to remove)"
                    advisorActionKind = ""
                    advisorActionLabel = ""
                    rejectShakeAnim.restart()
                }
                return
            }
        }

        // 4. Valid book! Append to user's manual order (branching if user stepped back in manual mode)
        clearAdvisorBanner()
        var baseList = (viewPlanMode === "manual" && currentStepIdx >= 0 && currentStepIdx < manualBooks.length - 1)
                       ? manualBooks.slice(0, currentStepIdx + 1)
                       : manualBooks.slice()
        baseList.push({ enchId: enchId, level: lvl })
        viewPlanMode = "manual"
        manualBooks = baseList
        currentStepIdx = baseList.length - 1
        combineAnim.restart()
    }

    function executeAdvisorAction() {
        if (advisorActionKind === "swap" && advisorTargetEnchId.length > 0) {
            var cleaned = []
            for (var i = 0; i < manualBooks.length; ++i) {
                if (advisorConflictIds.indexOf(manualBooks[i].enchId) < 0) {
                    cleaned.push(manualBooks[i])
                }
            }
            var targetId = advisorTargetEnchId
            var targetLvl = bookLevelFor(targetId)
            clearAdvisorBanner()
            cleaned.push({ enchId: targetId, level: targetLvl })
            viewPlanMode = "manual"
            manualBooks = cleaned
            currentStepIdx = cleaned.length - 1
            combineAnim.restart()
        } else if (advisorActionKind === "suggest_book" && advisorTargetEnchId.length > 0) {
            var sid = advisorTargetEnchId
            clearAdvisorBanner()
            tryApplyBook(sid, bookLevelFor(sid))
        } else if (advisorActionKind === "use_optimal") {
            switchToOptimalOrder(true)
        }
    }

    function switchToOptimalOrder(autoPlay) {
        if (manualBooks.length === 0) return
        stopPlayback()
        clearAdvisorBanner()
        viewPlanMode = "optimal"
        currentStepIdx = 0
        if (autoPlay && optimalPlan.steps.length > 0) {
            stepPlaying = true
            combineAnim.restart()
            stepPlayTimer.restart()
        } else {
            combineAnim.restart()
        }
    }

    function switchToManualOrder() {
        stopPlayback()
        clearAdvisorBanner()
        viewPlanMode = "manual"
        currentStepIdx = Math.max(-1, manualBooks.length - 1)
    }

    function jumpToStep(idx, animate) {
        stopPlayback()
        rejectFlash = false
        if (stepCount <= 0) return
        currentStepIdx = Math.max(0, Math.min(idx, stepCount - 1))
        if (animate) combineAnim.restart()
    }

    function stepBack() {
        if (currentStepIdx > 0) jumpToStep(currentStepIdx - 1, false)
    }

    function stepForward() {
        if (currentStepIdx < stepCount - 1) jumpToStep(currentStepIdx + 1, true)
    }

    function stopPlayback() {
        stepPlayTimer.stop()
        stepPlaying = false
    }

    function togglePlayback() {
        if (stepCount <= 0) return
        if (stepPlaying) {
            stopPlayback()
            return
        }
        if (currentStepIdx >= stepCount - 1) currentStepIdx = 0
        stepPlaying = true
        combineAnim.restart()
        stepPlayTimer.restart()
    }

    function isPointInAnvilDropZone(px, py) {
        var pt = anvilCard.mapFromItem(anvilRoot, px, py)
        return pt.x >= -12 && pt.x <= anvilCard.width + 12 &&
               pt.y >= -12 && pt.y <= anvilCard.height + 12
    }

    SequentialAnimation {
        id: combineAnim
        NumberAnimation { target: anvilRoot; property: "sacrificeDropY"; from: -12; to: 0; duration: 190; easing.type: Easing.OutBounce }
        SequentialAnimation {
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.0; to: 1.18; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.18; to: 1.0; duration: 150; easing.type: Easing.OutBack }
        }
    }

    SequentialAnimation {
        id: rejectShakeAnim
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: -5; duration: 45 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: 5;  duration: 45 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: -3; duration: 40 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: 3;  duration: 40 }
        NumberAnimation { target: anvilRoot; property: "slotShakeX"; to: 0;  duration: 35 }
    }

    Timer {
        id: stepPlayTimer
        interval: 1200
        repeat: true
        onTriggered: {
            if (!anvilRoot.stepPlaying || anvilRoot.currentStepIdx >= anvilRoot.stepCount - 1) {
                anvilRoot.stopPlayback()
                return
            }
            anvilRoot.currentStepIdx += 1
            combineAnim.restart()
        }
    }

    Timer {
        id: copyTimer
        interval: 1500
        onTriggered: anvilRoot.copiedFlash = false
    }

    // Theme-skinned Minecraft 18x18 inventory slot
    component AnvilSlot: Item {
        id: aslot
        property bool highlighted: false
        property color glowColor: blaze.accentBright

        Image {
            id: slTex
            anchors.fill: parent
            source: anvilRoot.guiSlotUrl
            smooth: false
            mipmap: false
            fillMode: Image.Stretch
        }
        Rectangle {
            anchors.fill: parent
            visible: slTex.status !== Image.Ready
            color: blaze.themeBgInput
            border.color: blaze.themeBorder
            border.width: 1
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: aslot.highlighted
            color: blaze.isLightTheme ? "#44FFFFFF" : "#30FFFFFF"
            border.color: aslot.glowColor
            border.width: 1
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // =====================================================================
        // 1. REAL THEME-SKINNED MINECRAFT ANVIL GUI + LIVE SMART ORDER ADVISOR
        // =====================================================================
        Rectangle {
            id: anvilCard
            Layout.fillWidth: true
            implicitHeight: anvilCardCol.implicitHeight + 16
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
                                 : (anvilRoot.viewPlanMode === "optimal" ? blaze.themeSuccessBorder : blaze.themeBorder))
                border.width: anvilRoot.dropTargetHot ? 2 : 1
                Behavior on border.color { ColorAnimation { duration: 150 } }
            }

            ColumnLayout {
                id: anvilCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6

                // Real Theme-Skinned Minecraft Anvil GUI (176x84 @ crisp 2x -> 352x168)
                Item {
                    id: anvilViewport
                    Layout.fillWidth: true
                    readonly property real guiScale: Math.min(2.0, Math.max(1.5, Math.floor((width / 176.0) * 4) / 4))
                    readonly property real guiW: Math.round(176 * guiScale)
                    readonly property real guiH: Math.round(84 * guiScale)
                    Layout.preferredHeight: guiH

                    Item {
                        id: mcAnvil
                        anchors.centerIn: parent
                        width: anvilViewport.guiW
                        height: anvilViewport.guiH
                        readonly property real s: anvilViewport.guiScale

                        Image {
                            id: anvilBgImg
                            anchors.fill: parent
                            source: anvilRoot.anvilBgUrl
                            smooth: false
                            mipmap: false
                            fillMode: Image.Stretch
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: anvilBgImg.status !== Image.Ready
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorder
                            border.width: 2
                        }

                        // Vanilla Anvil Title ("Repair & Name" + Order badge)
                        Text {
                            x: Math.round(60 * mcAnvil.s)
                            y: Math.round(6 * mcAnvil.s)
                            text: anvilRoot.viewPlanMode === "optimal" ? "Optimal Anvil" : "Repair & Name"
                            color: anvilRoot.viewPlanMode === "optimal" ? blaze.themeSuccessFg : blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: Math.max(8, Math.round(7.5 * mcAnvil.s))
                        }

                        // Vanilla Name Field Sprite (110x16 at x=59, y=20)
                        Item {
                            x: Math.round(59 * mcAnvil.s)
                            y: Math.round(20 * mcAnvil.s)
                            width: Math.round(110 * mcAnvil.s)
                            height: Math.round(16 * mcAnvil.s)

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
                                anchors.leftMargin: Math.round(4 * mcAnvil.s)
                                anchors.rightMargin: Math.round(4 * mcAnvil.s)
                                text: {
                                    if (anvilRoot.draggingBook && anvilRoot.draggedBook) {
                                        return "Drop " + anvilRoot.draggedBook.name
                                    }
                                    if (anvilRoot.activeStep) {
                                        return "Step " + anvilRoot.activeStep.stepNum + ": " +
                                               (anvilRoot.activeStep.resultIsItem ? anvilRoot.currentItem.name : "Merge Books")
                                    }
                                    return anvilRoot.currentItem.name + " (Drop books)"
                                }
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: Math.max(8, Math.round(6.5 * mcAnvil.s))
                                elide: Text.ElideRight
                            }
                        }

                        // Left Target Slot (16x16 at x=27, y=47)
                        Item {
                            x: Math.round(27 * mcAnvil.s)
                            y: Math.round(47 * mcAnvil.s)
                            width: Math.round(16 * mcAnvil.s)
                            height: Math.round(16 * mcAnvil.s)

                            ToolsIcon {
                                anchors.fill: parent
                                kind: (!anvilRoot.activeStep || anvilRoot.activeStep.leftIsItem)
                                      ? anvilRoot.currentItem.icon
                                      : "enchanted_book"
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: lSlotHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: lSlotHov }
                            ToolTip.visible: lSlotHov.hovered
                            ToolTip.delay: 160
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return anvilRoot.currentItem.name + " (Base item — drag books below)"
                                var s = anvilRoot.activeStep
                                var en = s.leftEnchs.length > 0 ? ("\n" + s.leftEnchs.join(", ")) : "\n(Unenchanted)"
                                return "Target: " + s.leftLabel + en + "\nPrior Work Penalty: +" + s.targetPenalty + " lvls"
                            }
                        }

                        // Right Sacrifice Slot (16x16 at x=76, y=47) — Drag Drop Zone!
                        Item {
                            x: Math.round(76 * mcAnvil.s) + anvilRoot.slotShakeX
                            y: Math.round(47 * mcAnvil.s)
                            width: Math.round(16 * mcAnvil.s)
                            height: Math.round(16 * mcAnvil.s)

                            // Pulsing drop target ring when dragging a book
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -3
                                visible: anvilRoot.draggingBook
                                color: anvilRoot.dropTargetHot ? blaze.accentTint : "transparent"
                                border.color: blaze.accentBright
                                border.width: 2
                                radius: 2
                                SequentialAnimation on opacity {
                                    running: anvilRoot.draggingBook
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 1.0; to: 0.35; duration: 340 }
                                    NumberAnimation { from: 0.35; to: 1.0; duration: 340 }
                                }
                            }

                            ToolsIcon {
                                visible: anvilRoot.activeStep !== null
                                x: 0
                                y: anvilRoot.sacrificeDropY
                                width: parent.width
                                height: parent.height
                                kind: "enchanted_book"
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: rSlotHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: rSlotHov }
                            ToolTip.visible: rSlotHov.hovered
                            ToolTip.delay: 160
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return "Sacrifice Slot — drag or click any enchanted book below"
                                var s = anvilRoot.activeStep
                                return "Sacrifice: " + s.rightLabel + "\n" + s.rightEnchs.join(", ") +
                                       "\nEnchant Cost: +" + s.enchantCost + " | PWP: +" + s.sacrificePenalty
                            }
                        }

                        // Real Red X Error Sprite (28x21 at x=99, y=45) when incompatible OR Too Expensive! (40+ lvls)
                        Image {
                            visible: anvilRoot.rejectFlash || (anvilRoot.activeStep !== null && anvilRoot.activeStep.tooExpensive)
                            x: Math.round(99 * mcAnvil.s)
                            y: Math.round(45 * mcAnvil.s)
                            width: Math.round(28 * mcAnvil.s)
                            height: Math.round(21 * mcAnvil.s)
                            source: anvilRoot.anvilErrorUrl
                            smooth: false
                            mipmap: false
                            fillMode: Image.Stretch
                        }

                        // Output Result Slot (16x16 at x=134, y=47)
                        Item {
                            x: Math.round(134 * mcAnvil.s)
                            y: Math.round(47 * mcAnvil.s)
                            width: Math.round(16 * mcAnvil.s)
                            height: Math.round(16 * mcAnvil.s)

                            ToolsIcon {
                                visible: anvilRoot.activeStep !== null && !anvilRoot.activeStep.tooExpensive
                                anchors.fill: parent
                                scale: anvilRoot.outputPulse
                                kind: (anvilRoot.activeStep && anvilRoot.activeStep.resultIsItem)
                                      ? anvilRoot.currentItem.icon
                                      : "enchanted_book"
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: oSlotHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: oSlotHov }
                            ToolTip.visible: oSlotHov.hovered && anvilRoot.activeStep !== null
                            ToolTip.delay: 160
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return ""
                                var s = anvilRoot.activeStep
                                if (s.tooExpensive) return "Too Expensive! (" + s.stepLevels + " lvls >= 40)\nUse Optimal Order to fix this!"
                                return "Result: " + s.resultLabel + "\n" + s.resultEnchs.join(", ") +
                                       "\nNew Prior Work Uses: " + s.resultWork
                            }
                        }

                        // Authentic Vanilla Bottom-Right Cost Line
                        Text {
                            visible: anvilRoot.activeStep !== null
                            anchors.right: parent.right
                            anchors.rightMargin: Math.round(8 * mcAnvil.s)
                            y: Math.round(68 * mcAnvil.s)
                            text: {
                                if (!anvilRoot.activeStep) return ""
                                if (anvilRoot.activeStep.tooExpensive) {
                                    return "Too Expensive! (" + anvilRoot.activeStep.stepLevels + ")"
                                }
                                return "Enchantment Cost: " + anvilRoot.activeStep.stepLevels
                            }
                            color: (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive) ? "#FF6060" : "#80FF20"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: Math.max(8, Math.round(6.8 * mcAnvil.s))
                        }
                    }
                }

                // =============================================================
                // LIVE SMART ADVISOR BANNER (INCOMPATIBLE / TOO EXPENSIVE / BETTER ORDER)
                // =============================================================
                Rectangle {
                    id: advisorCard
                    readonly property bool showReject: anvilRoot.advisorBannerText.length > 0
                    readonly property bool showManualWarn: !showReject && anvilRoot.viewPlanMode === "manual" && anvilRoot.manualSuboptimal
                    readonly property bool showOptimalActive: !showReject && anvilRoot.viewPlanMode === "optimal" && anvilRoot.manualSuboptimal
                    readonly property bool showAlreadyOptimal: !showReject && anvilRoot.viewPlanMode === "manual" && anvilRoot.manualBooks.length >= 2 && !anvilRoot.manualSuboptimal
                    visible: showReject || showManualWarn || showOptimalActive || showAlreadyOptimal || anvilRoot.draggingBook

                    Layout.fillWidth: true
                    implicitHeight: advRow.implicitHeight + 10
                    radius: blaze.themeRadiusControl
                    color: {
                        if (anvilRoot.draggingBook) return blaze.themeBgInput
                        if (showReject || (showManualWarn && anvilRoot.manualPlan.anyTooExpensive)) return blaze.themeDangerBg
                        if (showManualWarn) return blaze.accentTint
                        return blaze.themeSuccessBg
                    }
                    border.color: {
                        if (anvilRoot.draggingBook) return anvilRoot.dropTargetHot ? blaze.accentBright : blaze.accentBorderMuted
                        if (showReject || (showManualWarn && anvilRoot.manualPlan.anyTooExpensive)) return blaze.themeDangerBorder
                        if (showManualWarn) return blaze.accentBright
                        return blaze.themeSuccessBorder
                    }
                    border.width: 1

                    RowLayout {
                        id: advRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: {
                                if (anvilRoot.draggingBook) return blaze.themeTextPrimary
                                if (advisorCard.showReject || (advisorCard.showManualWarn && anvilRoot.manualPlan.anyTooExpensive)) return blaze.themeDangerFg
                                if (advisorCard.showManualWarn) return blaze.accentSoft
                                return blaze.themeSuccessFg
                            }
                            text: {
                                if (anvilRoot.draggingBook && anvilRoot.draggedBook) {
                                    return anvilRoot.dropTargetHot
                                           ? ("Release to apply " + anvilRoot.draggedBook.name + " onto " + anvilRoot.currentItem.name + "!")
                                           : ("Drag " + anvilRoot.draggedBook.name + " onto the Anvil")
                                }
                                if (advisorCard.showReject) return anvilRoot.advisorBannerText
                                if (advisorCard.showManualWarn) {
                                    if (anvilRoot.manualPlan.anyTooExpensive && !anvilRoot.optimalPlan.anyTooExpensive) {
                                        return "Can't apply in this order (hits " + anvilRoot.manualPlan.maxStepLevels +
                                               " lvls >= 40)! Better order drops peak to " + anvilRoot.optimalPlan.maxStepLevels +
                                               " lvls (saves " + anvilRoot.levelSavings + " lvls)."
                                    }
                                    return "Better order saves " + anvilRoot.levelSavings + " lvls (" + anvilRoot.xpSavings +
                                           " XP) — Optimal: " + anvilRoot.optimalPlan.totalLevels + "L vs Yours: " + anvilRoot.manualPlan.totalLevels + "L"
                                }
                                if (advisorCard.showOptimalActive) {
                                    return "Optimal binary-tree order: " + anvilRoot.optimalPlan.totalLevels +
                                           " lvls (peak " + anvilRoot.optimalPlan.maxStepLevels + "L · saved " + anvilRoot.levelSavings + " lvls!)"
                                }
                                return "Your order is already optimal (" + anvilRoot.manualPlan.totalLevels + " lvls · peak " + anvilRoot.manualPlan.maxStepLevels + "L)"
                            }
                        }

                        // Single context-sensitive action button (Swap / Try Suggested / Use Optimal / Your Order)
                        Rectangle {
                            visible: !anvilRoot.draggingBook &&
                                     ((advisorCard.showReject && anvilRoot.advisorActionLabel.length > 0) ||
                                      advisorCard.showManualWarn || advisorCard.showOptimalActive)
                            implicitWidth: actBtnTxt.implicitWidth + 12
                            implicitHeight: 22
                            radius: blaze.themeRadiusSmall
                            color: actHov.hovered ? blaze.accentBright : blaze.themeBgCard
                            border.color: blaze.accentBright
                            border.width: 1
                            HoverHandler { id: actHov }
                            Text {
                                id: actBtnTxt
                                anchors.centerIn: parent
                                text: {
                                    if (advisorCard.showReject) return anvilRoot.advisorActionLabel
                                    if (advisorCard.showManualWarn) return "Use Better Order"
                                    return "Your Order"
                                }
                                color: actHov.hovered ? "#0B0E14" : blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (advisorCard.showReject) anvilRoot.executeAdvisorAction()
                                    else if (advisorCard.showManualWarn) anvilRoot.switchToOptimalOrder(true)
                                    else anvilRoot.switchToManualOrder()
                                }
                            }
                        }
                    }
                }

                // Compact Summary Metrics Row (Your Order vs Optimal Cost Readout)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        implicitWidth: totLbl.implicitWidth + 10
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorder
                        border.width: 1
                        Text {
                            id: totLbl
                            anchors.centerIn: parent
                            text: anvilRoot.stepCount > 0
                                  ? ((anvilRoot.viewPlanMode === "optimal" ? "Optimal: " : "Yours: ") +
                                     anvilRoot.activePlan.totalLevels + "L (" + anvilRoot.activePlan.totalXp + " XP)")
                                  : (anvilRoot.currentItem.name + " · 0 books")
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Rectangle {
                        visible: anvilRoot.stepCount > 0
                        implicitWidth: pkLbl.implicitWidth + 10
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: anvilRoot.activePlan.anyTooExpensive ? blaze.themeDangerBg : blaze.themeSuccessBg
                        border.color: anvilRoot.activePlan.anyTooExpensive ? blaze.themeDangerBorder : blaze.themeSuccessBorder
                        border.width: 1
                        Text {
                            id: pkLbl
                            anchors.centerIn: parent
                            text: anvilRoot.activePlan.anyTooExpensive
                                  ? ("Peak: " + anvilRoot.activePlan.maxStepLevels + "L!")
                                  : ("Peak: " + anvilRoot.activePlan.maxStepLevels + "L")
                            color: anvilRoot.activePlan.anyTooExpensive ? blaze.themeDangerFg : blaze.themeSuccessFg
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Optimization preference chip (Min XP vs Min Peak Step)
                    Rectangle {
                        visible: anvilRoot.manualBooks.length >= 2
                        implicitWidth: modeLbl.implicitWidth + 10
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: mHov.hovered ? blaze.accentTint : blaze.themeBgInput
                        border.color: mHov.hovered ? blaze.accentBright : blaze.themeBorderStrong
                        border.width: 1
                        HoverHandler { id: mHov }
                        Text {
                            id: modeLbl
                            anchors.centerIn: parent
                            text: anvilRoot.optMode === "xp" ? "Min XP" : "Min Peak"
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 8
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                anvilRoot.optMode = (anvilRoot.optMode === "xp") ? "levels" : "xp"
                                if (anvilRoot.viewPlanMode === "optimal") anvilRoot.currentStepIdx = 0
                            }
                        }
                        ToolTip.visible: mHov.hovered; ToolTip.delay: 200
                        ToolTip.text: anvilRoot.optMode === "xp"
                                      ? "Optimizer targets lowest total XP (click for lowest peak step)"
                                      : "Optimizer targets lowest peak step (click for lowest total XP)"
                    }
                }

                // Interactive Step Scrubber Segments (Click ANY step #1..N to inspect on the Anvil!)
                RowLayout {
                    visible: anvilRoot.stepCount > 0
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: anvilRoot.activePlan ? anvilRoot.activePlan.steps : []
                        delegate: Rectangle {
                            id: segItem
                            required property var modelData
                            required property int index
                            readonly property bool isCur: index === anvilRoot.currentStepIdx
                            readonly property bool isDone: index <= anvilRoot.currentStepIdx

                            Layout.fillWidth: true
                            implicitHeight: 26
                            radius: blaze.themeRadiusSmall
                            color: isCur
                                   ? blaze.accentTint
                                   : (segHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                            border.color: modelData.tooExpensive
                                          ? blaze.themeDangerBorder
                                          : (isCur ? blaze.accentBright : blaze.themeBorderSubtle)
                            border.width: 1
                            opacity: isDone || segHov.hovered ? 1.0 : 0.55

                            HoverHandler { id: segHov }

                            Text {
                                anchors.centerIn: parent
                                text: "#" + modelData.stepNum + " · " + modelData.stepLevels + "L"
                                color: modelData.tooExpensive
                                       ? blaze.themeDangerFg
                                       : (isCur ? blaze.accentSoft : blaze.themeTextPrimary)
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: anvilRoot.jumpToStep(segItem.index, segItem.index > anvilRoot.currentStepIdx)
                            }

                            ToolTip.visible: segHov.hovered
                            ToolTip.delay: 140
                            ToolTip.text: "Step " + modelData.stepNum + ": " + modelData.leftLabel + " + " + modelData.rightLabel +
                                          "\nCost: " + modelData.stepLevels + " lvls (" + modelData.stepXp + " XP)" +
                                          (modelData.tooExpensive ? "\nTOO EXPENSIVE! (40+ lvls)" : "")
                        }
                    }
                }

                // Compact Transport Bar (< Prev | Play/Pause | Next > | Step X/N | Copy | Clear)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
                        radius: blaze.themeRadiusControl
                        opacity: anvilRoot.currentStepIdx > 0 ? 1.0 : 0.35
                        color: pHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: pHov.hovered && anvilRoot.currentStepIdx > 0 ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: pHov }
                        ToolsIcon { anchors.centerIn: parent; width: 13; height: 13; kind: "prev"; ink: blaze.themeTextPrimary }
                        MouseArea {
                            anchors.fill: parent
                            enabled: anvilRoot.currentStepIdx > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: anvilRoot.stepBack()
                        }
                        ToolTip.visible: pHov.hovered; ToolTip.delay: 180; ToolTip.text: "Go back 1 step"
                    }

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
                        radius: blaze.themeRadiusControl
                        opacity: anvilRoot.stepCount > 0 ? 1.0 : 0.35
                        color: anvilRoot.stepPlaying ? blaze.accentTint : (plHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: (anvilRoot.stepPlaying || (plHov.hovered && anvilRoot.stepCount > 0)) ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: plHov }
                        ToolsIcon {
                            anchors.centerIn: parent; width: 13; height: 13
                            kind: anvilRoot.stepPlaying ? "pause" : "play"
                            ink: anvilRoot.stepPlaying ? blaze.accentSoft : blaze.themeTextPrimary
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: anvilRoot.stepCount > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: anvilRoot.togglePlayback()
                        }
                        ToolTip.visible: plHov.hovered; ToolTip.delay: 180
                        ToolTip.text: anvilRoot.stepPlaying ? "Pause step walkthrough" : "Play step-by-step combine order"
                    }

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
                        radius: blaze.themeRadiusControl
                        opacity: anvilRoot.currentStepIdx < anvilRoot.stepCount - 1 ? 1.0 : 0.35
                        color: nHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: nHov.hovered && anvilRoot.currentStepIdx < anvilRoot.stepCount - 1 ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: nHov }
                        ToolsIcon { anchors.centerIn: parent; width: 13; height: 13; kind: "next"; ink: blaze.themeTextPrimary }
                        MouseArea {
                            anchors.fill: parent
                            enabled: anvilRoot.currentStepIdx < anvilRoot.stepCount - 1
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: anvilRoot.stepForward()
                        }
                        ToolTip.visible: nHov.hovered; ToolTip.delay: 180; ToolTip.text: "Go forward 1 step"
                    }

                    Text {
                        text: anvilRoot.stepCount > 0
                              ? ("Step " + (anvilRoot.currentStepIdx + 1) + " / " + anvilRoot.stepCount)
                              : "Drag books onto Anvil"
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
                        radius: blaze.themeRadiusControl
                        opacity: anvilRoot.stepCount > 0 ? 1.0 : 0.35
                        color: anvilRoot.copiedFlash ? blaze.themeSuccessBg : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: anvilRoot.copiedFlash ? blaze.themeSuccessBorder : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: cpHov }
                        ToolsIcon {
                            anchors.centerIn: parent; width: 14; height: 14; kind: "copy"
                            ink: anvilRoot.copiedFlash ? blaze.themeSuccessFg : blaze.themeTextPrimary
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: anvilRoot.stepCount > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                var label = anvilRoot.viewPlanMode === "optimal" ? "Optimal Anvil Order" : "Custom Anvil Order"
                                blaze.copyToClipboard(Anvil.buildCopySummary(anvilRoot.selectedItemId, anvilRoot.activePlan, label))
                                anvilRoot.copiedFlash = true
                                copyTimer.restart()
                            }
                        }
                        ToolTip.visible: cpHov.hovered; ToolTip.delay: 180
                        ToolTip.text: anvilRoot.copiedFlash ? "Copied!" : "Copy combine steps"
                    }

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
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
                        ToolTip.visible: clrHov.hovered; ToolTip.delay: 180; ToolTip.text: "Clear item & books"
                    }
                }
            }
        }

        // =====================================================================
        // 2. SUB-VIEW SWITCHER (DRAG BOOKS SHELF vs COMBINE STEPS LIST)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 28
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                HoverHandler { id: etHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: anvilRoot.subTab === "books"
                           ? blaze.accentTint
                           : (etHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: anvilRoot.subTab === "books" ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ToolsIcon { kind: "enchanted_book"; width: 14; height: 14; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "Books (" + anvilRoot.visibleBookIds.length + ")"
                        color: anvilRoot.subTab === "books" ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.subTab = "books"
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 28
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                HoverHandler { id: stHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: anvilRoot.subTab === "steps"
                           ? blaze.accentTint
                           : (stHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: anvilRoot.subTab === "steps" ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ToolsIcon { kind: "experience_bottle"; width: 14; height: 14; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "Steps (" + anvilRoot.stepCount + ")"
                        color: anvilRoot.subTab === "steps" ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.subTab = "steps"
                }
            }
        }

        // =====================================================================
        // 3A. GEAR PICKER + FREE DRAG-AND-DROP ENCHANTED BOOKS SHELF
        // =====================================================================
        ColumnLayout {
            visible: anvilRoot.subTab === "books"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6

            // Horizontal Gear Picker Strip (Real Minecraft Textures)
            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                contentWidth: gearRow.implicitWidth
                contentHeight: 38
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: gearRow
                    height: 38
                    spacing: 4
                    Repeater {
                        model: Anvil.ITEMS
                        delegate: AnvilSlot {
                            id: gSlot
                            required property var modelData
                            width: 34
                            height: 34
                            anchors.verticalCenter: parent.verticalCenter
                            highlighted: anvilRoot.selectedItemId === modelData.id || gHov.hovered
                            glowColor: anvilRoot.selectedItemId === modelData.id ? blaze.accentBright : blaze.themeBorderStrong

                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                kind: gSlot.modelData.icon
                            }
                            HoverHandler { id: gHov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: anvilRoot.selectItem(gSlot.modelData.id)
                            }
                            ToolTip.visible: gHov.hovered
                            ToolTip.delay: 150
                            ToolTip.text: gSlot.modelData.name
                        }
                    }
                }
            }

            // Search bar + Item-Only vs All 40 Books Toggle
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                TextField {
                    id: bookSearchField
                    Layout.fillWidth: true
                    implicitHeight: 28
                    text: anvilRoot.bookSearch
                    onTextChanged: anvilRoot.bookSearch = text
                    placeholderText: "Drag or click any book onto the Anvil..."
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                    leftPadding: 8
                    background: Rectangle {
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusControl
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: blaze.themeBgInput
                            border.color: bookSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                        }
                    }
                }

                Rectangle {
                    implicitWidth: scopeLbl.implicitWidth + 12
                    implicitHeight: 28
                    radius: blaze.themeRadiusControl
                    color: anvilRoot.showAllBooks ? blaze.accentTint : (scHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: anvilRoot.showAllBooks ? blaze.accentBright : blaze.themeBorderStrong
                    border.width: 1
                    HoverHandler { id: scHov }
                    Text {
                        id: scopeLbl
                        anchors.centerIn: parent
                        text: anvilRoot.showAllBooks ? "All (40)" : anvilRoot.currentItem.name
                        color: anvilRoot.showAllBooks ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: anvilRoot.showAllBooks = !anvilRoot.showAllBooks
                    }
                    ToolTip.visible: scHov.hovered; ToolTip.delay: 180
                    ToolTip.text: anvilRoot.showAllBooks
                                  ? "Showing all 40 Minecraft books (click to filter to " + anvilRoot.currentItem.name + ")"
                                  : "Showing books for " + anvilRoot.currentItem.name + " (click to show all 40 books)"
                }
            }

            // Free Draggable Enchanted Books List
            ListView {
                id: bookList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                interactive: !anvilRoot.draggingBook
                spacing: 5
                boundsBehavior: Flickable.StopAtBounds
                model: anvilRoot.visibleBookIds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    id: bookRow
                    required property var modelData
                    readonly property var eMeta: Anvil.ENCHANTS[modelData]
                    readonly property int appliedLvl: (anvilRoot.selectedMap && anvilRoot.selectedMap[modelData]) ? anvilRoot.selectedMap[modelData] : 0
                    readonly property bool isApplied: appliedLvl > 0
                    readonly property int pickLvl: isApplied ? appliedLvl : anvilRoot.bookLevelFor(modelData)
                    readonly property bool fitsItem: Anvil.itemSupportsEnchant(anvilRoot.selectedItemId, modelData)
                    readonly property var conflicts: Anvil.conflictsWithSelected(modelData, anvilRoot.selectedMap)
                    readonly property bool hasConflict: !isApplied && conflicts.length > 0

                    width: bookList.width - (bookList.ScrollBar.vertical.visible ? 10 : 0)
                    height: 46
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusControl

                    HoverHandler { id: bHov }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: bookRow.isApplied
                               ? blaze.accentTint
                               : ((bookRow.hasConflict || !bookRow.fitsItem)
                                  ? blaze.themeDangerBg
                                  : (bHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt))
                        border.color: bookRow.isApplied
                                      ? blaze.accentBright
                                      : ((bookRow.hasConflict || !bookRow.fitsItem)
                                         ? blaze.themeDangerBorder
                                         : (bHov.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                        border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 8
                        spacing: 7

                        // Real Enchanted Book slot icon
                        AnvilSlot {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            highlighted: bookRow.isApplied || bHov.hovered
                            glowColor: bookRow.isApplied ? blaze.accentBright : blaze.themeBorderStrong
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                kind: "enchanted_book"
                            }
                        }

                        // Name + Source Tag + Conflict / Incompatible hint
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Text {
                                    text: bookRow.eMeta ? Anvil.formatEnchLabel(bookRow.modelData, bookRow.pickLvl) : bookRow.modelData
                                    color: (bookRow.hasConflict || !bookRow.fitsItem) ? blaze.themeDangerFg : blaze.themeTextPrimary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    font.weight: bookRow.isApplied ? Font.Bold : Font.Medium
                                    elide: Text.ElideRight
                                }

                                // Treasure-Only vs Treasure/Librarian vs Librarian tag
                                Rectangle {
                                    visible: bookRow.eMeta !== undefined
                                    implicitWidth: srcTxt.implicitWidth + 8
                                    implicitHeight: 15
                                    radius: 3
                                    color: {
                                        if (!bookRow.eMeta) return blaze.themeBgInput
                                        if (bookRow.eMeta.source === "treasure_only") return "#2B1842"
                                        if (bookRow.eMeta.source === "treasure_librarian") return "#1A2B3C"
                                        return blaze.themeBgInput
                                    }
                                    border.color: {
                                        if (!bookRow.eMeta) return blaze.themeBorder
                                        if (bookRow.eMeta.source === "treasure_only") return "#9E5CFF"
                                        if (bookRow.eMeta.source === "treasure_librarian") return "#3DA5D9"
                                        return blaze.themeBorderSubtle
                                    }
                                    border.width: 1
                                    Text {
                                        id: srcTxt
                                        anchors.centerIn: parent
                                        text: {
                                            if (!bookRow.eMeta) return ""
                                            if (bookRow.eMeta.source === "treasure_only") return "TREASURE ONLY"
                                            if (bookRow.eMeta.source === "treasure_librarian") return "TREASURE / LIB"
                                            return "LIBRARIAN"
                                        }
                                        color: {
                                            if (!bookRow.eMeta) return blaze.themeTextMuted
                                            if (bookRow.eMeta.source === "treasure_only") return "#D4A8FF"
                                            if (bookRow.eMeta.source === "treasure_librarian") return "#7DD3FC"
                                            return blaze.themeTextMuted
                                        }
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 7
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            Text {
                                text: {
                                    if (!bookRow.fitsItem) return "Incompatible with " + anvilRoot.currentItem.name + " (drag to test)"
                                    if (bookRow.hasConflict) {
                                        var cn = Anvil.ENCHANTS[bookRow.conflicts[0]] ? Anvil.ENCHANTS[bookRow.conflicts[0]].name : bookRow.conflicts[0]
                                        return "Conflicts with " + cn + " (drag/click to swap)"
                                    }
                                    if (bookRow.isApplied) return "Applied — click to remove"
                                    return bookRow.eMeta ? (bookRow.eMeta.sourceLabel + " · ×" + bookRow.eMeta.weight + " cost") : ""
                                }
                                color: (!bookRow.fitsItem || bookRow.hasConflict)
                                       ? blaze.themeDangerFg
                                       : (bookRow.isApplied ? blaze.accentSoft : blaze.themeTextMuted)
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Compact Level Picker Pills (I..V) on right side
                        Row {
                            visible: bookRow.eMeta && bookRow.eMeta.maxLevel > 1
                            spacing: 2
                            z: 3
                            Repeater {
                                model: bookRow.eMeta ? bookRow.eMeta.maxLevel : 0
                                delegate: Rectangle {
                                    required property int index
                                    readonly property int lv: index + 1
                                    readonly property bool lvOn: bookRow.pickLvl === lv
                                    width: 17
                                    height: 20
                                    radius: 3
                                    color: lvOn ? blaze.accentBright : blaze.themeBgInput
                                    border.color: lvOn ? blaze.accentSoft : blaze.themeBorder
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: Anvil.roman(lv)
                                        color: lvOn ? "#0B0E14" : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: anvilRoot.setShelfLevel(bookRow.modelData, lv)
                                    }
                                }
                            }
                        }
                    }

                    // Drag-and-Drop OR Click MouseArea covering row left of level pills
                    MouseArea {
                        id: bookDragArea
                        anchors.fill: parent
                        anchors.rightMargin: (bookRow.eMeta && bookRow.eMeta.maxLevel > 1)
                                             ? (bookRow.eMeta.maxLevel * 19 + 10) : 0
                        cursorShape: anvilRoot.draggingBook ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        preventStealing: true

                        property real pressX: 0
                        property real pressY: 0
                        property bool dragged: false

                        onPressed: function(mouse) {
                            pressX = mouse.x
                            pressY = mouse.y
                            dragged = false
                        }

                        onPositionChanged: function(mouse) {
                            var dx = mouse.x - pressX
                            var dy = mouse.y - pressY
                            if (!dragged && (dx * dx + dy * dy) > 36) {
                                dragged = true
                                anvilRoot.draggingBook = true
                                anvilRoot.draggedBook = {
                                    enchId: bookRow.modelData,
                                    level: bookRow.pickLvl,
                                    name: Anvil.formatEnchLabel(bookRow.modelData, bookRow.pickLvl)
                                }
                            }
                            if (dragged) {
                                var pt = bookDragArea.mapToItem(anvilRoot, mouse.x, mouse.y)
                                anvilRoot.dragX = pt.x
                                anvilRoot.dragY = pt.y
                                anvilRoot.dropTargetHot = anvilRoot.isPointInAnvilDropZone(pt.x, pt.y)
                            }
                        }

                        onReleased: function(mouse) {
                            if (dragged) {
                                var pt = bookDragArea.mapToItem(anvilRoot, mouse.x, mouse.y)
                                var dropped = anvilRoot.isPointInAnvilDropZone(pt.x, pt.y)
                                var picked = anvilRoot.draggedBook
                                anvilRoot.draggingBook = false
                                anvilRoot.draggedBook = null
                                anvilRoot.dropTargetHot = false
                                if (dropped && picked) {
                                    anvilRoot.tryApplyBook(picked.enchId, picked.level)
                                }
                            } else {
                                if (bookRow.isApplied) {
                                    anvilRoot.removeBookById(bookRow.modelData)
                                } else {
                                    anvilRoot.tryApplyBook(bookRow.modelData, bookRow.pickLvl)
                                }
                            }
                            dragged = false
                        }

                        onCanceled: {
                            anvilRoot.draggingBook = false
                            anvilRoot.draggedBook = null
                            anvilRoot.dropTargetHot = false
                            dragged = false
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 3B. COMPLETE COMBINE STEPS LIST (CLICK ANY STEP TO INSPECT ON ANVIL)
        // =====================================================================
        ListView {
            visible: anvilRoot.subTab === "steps"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: anvilRoot.activePlan ? anvilRoot.activePlan.steps : []
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Rectangle {
                id: stepCard
                required property var modelData
                required property int index
                readonly property bool isCur: index === anvilRoot.currentStepIdx

                width: parent ? (parent.width - 6) : 340
                height: 54
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                HoverHandler { id: scHov }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: isCur
                           ? blaze.accentTint
                           : (scHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                    border.color: modelData.tooExpensive
                                  ? blaze.themeDangerBorder
                                  : (isCur ? blaze.accentBright : blaze.themeBorderSubtle)
                    border.width: 1
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 7

                    Rectangle {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        radius: 4
                        color: isCur ? blaze.accentBright : blaze.themeBgInput
                        border.color: isCur ? blaze.accentSoft : blaze.themeBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: String(stepCard.modelData.stepNum)
                            color: isCur ? "#0B0E14" : blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }

                    AnvilSlot {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        ToolsIcon {
                            anchors.centerIn: parent; width: 18; height: 18
                            kind: stepCard.modelData.leftIsItem ? anvilRoot.currentItem.icon : "enchanted_book"
                        }
                    }
                    Text { text: "+"; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                    AnvilSlot {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        ToolsIcon {
                            anchors.centerIn: parent; width: 18; height: 18
                            kind: "enchanted_book"
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            text: stepCard.modelData.leftLabel + " + " + stepCard.modelData.rightLabel
                            color: blaze.themeTextPrimary
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "Ench +" + stepCard.modelData.enchantCost +
                                  " · PWP +" + (stepCard.modelData.targetPenalty + stepCard.modelData.sacrificePenalty) +
                                  " (" + stepCard.modelData.stepXp + " XP)"
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 8
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Rectangle {
                        implicitWidth: costBadgeTxt.implicitWidth + 10
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: stepCard.modelData.tooExpensive ? blaze.themeDangerBg : blaze.themeBgInput
                        border.color: stepCard.modelData.tooExpensive ? blaze.themeDangerBorder : blaze.themeBorderStrong
                        border.width: 1
                        Text {
                            id: costBadgeTxt
                            anchors.centerIn: parent
                            text: stepCard.modelData.stepLevels + " L"
                            color: stepCard.modelData.tooExpensive ? blaze.themeDangerFg : "#80FF20"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.jumpToStep(stepCard.index, true)
                }
            }
        }
    }

    // =========================================================================
    // FLOATING DRAGGED ENCHANTED BOOK GHOST
    // =========================================================================
    Item {
        visible: anvilRoot.draggingBook && anvilRoot.draggedBook !== null
        z: 999
        x: anvilRoot.dragX - 18
        y: anvilRoot.dragY - 18
        width: 36
        height: 36

        ToolsIcon {
            anchors.centerIn: parent
            width: 32
            height: 32
            scale: anvilRoot.dropTargetHot ? 1.16 : 1.0
            Behavior on scale { NumberAnimation { duration: 90 } }
            kind: "enchanted_book"
        }
    }
}
