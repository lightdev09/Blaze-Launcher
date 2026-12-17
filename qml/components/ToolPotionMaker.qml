import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolPotionsData.js" as Potions

// Real Theme-Skinned Minecraft Brewing Stand + Create Ponder Playback + Free Drag-and-Drop Experiment Workbench
Item {
    id: potionRoot

    // Full non-destructive step history: index 0 = Water Bottle, index k = result after step k
    property var stepSnapshots: [({
        state: Potions.makeInitialState(),
        ingId: "",
        ingName: "Water Bottle",
        texUrl: ""
    })]
    property int currentStepIndex: 0
    property var brewState: Potions.makeInitialState()
    property var displayState: Potions.makeInitialState()
    property string activeIngredientId: ""
    property string activeIngredientTexUrl: ""
    property string ponderCaption: ""
    property bool ponderCaptionError: false
    property bool ponderPlaying: false
    property int ponderTargetIndex: 0

    readonly property int totalBrewSteps: Math.max(0, (stepSnapshots ? stepSnapshots.length : 1) - 1)

    property real brewArrowProgress: 0.0
    property real bubblePhase: 0.0
    property real bottlePulse: 1.0
    property real dropOffsetY: 0.0
    property real slotShakeX: 0.0
    property string ponderFocus: "" // "" | "ingredient" | "result"

    property string viewMode: "brew" // "brew" | "catalog"
    property string ingSearchQuery: ""
    property string searchQuery: ""
    property bool copiedFlash: false
    property var pendingBrewResult: null

    // Free drag-and-drop state
    property bool draggingItem: false
    property var draggedIng: null
    property real dragX: 0
    property real dragY: 0
    property bool dropTargetHot: false

    // Modded brewing scan cache for active instance
    property var moddedIngredients: []
    property var moddedRecipes: []

    readonly property string mcVer: {
        var v = String((blaze.activeBarInstance && blaze.activeBarInstance.mcVersion) || blaze.selectedVersion || "")
        return v.length > 0 ? v : "default"
    }

    readonly property string activeGameDir: {
        var inst = blaze.activeBarInstance || ({})
        return String(inst.gameDir || inst.path || "")
    }

    onActiveGameDirChanged: refreshModdedBrewing()
    Component.onCompleted: refreshModdedBrewing()

    function refreshModdedBrewing() {
        if (typeof blazeTools === "undefined" || !blazeTools || activeGameDir.length === 0) {
            moddedIngredients = []
            moddedRecipes = []
            return
        }
        var res = blazeTools.scanInstanceBrewing(activeGameDir)
        moddedIngredients = (res && res.ingredients) ? res.ingredients : []
        moddedRecipes = (res && res.recipes) ? res.recipes : []
    }

    function stripHex(colVal, fallback) {
        var s = String(colVal || fallback || "1A202D")
        if (s.charAt(0) === "#") s = s.substring(1)
        if (s.length === 8) s = s.substring(2)
        return s.length === 6 ? s : (fallback || "1A202D")
    }

    // Dynamic resource-pack theme colors passed straight into image://mcasset/gui/...
    readonly property string guiThemePath: {
        var pHex  = stripHex(blaze.themeBgCard, "1B202C")
        var sHex  = stripHex(blaze.themeBgInput, "10141E")
        var hiHex = stripHex(blaze.themeBorderStrong, "3B455C")
        var loHex = stripHex(blaze.themeBgFrame, "090C12")
        return pHex + "/" + sHex + "/" + hiHex + "/" + loHex + "/" + (blaze.isLightTheme ? "1" : "0")
    }

    readonly property string brewingBgUrl: "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/brewing_bg/" + guiThemePath
    readonly property string guiSlotUrl:   "image://mcasset/gui/" + encodeURIComponent(mcVer) + "/slot/" + guiThemePath

    // Authentic Minecraft BrewingStandScreen.BUBBLELENGTHS = [29, 24, 20, 16, 11, 6, 0]
    readonly property int mcBubbleHeight: {
        var lengths = [0, 6, 11, 16, 20, 24, 29]
        if (!(singleBrewAnim.running || ponderPlaying)) return 0
        var idx = Math.floor(bubblePhase * lengths.length) % lengths.length
        return lengths[idx]
    }

    readonly property var info: {
        if (displayState && displayState.modOutputName) {
            return {
                title: displayState.modOutputName,
                color: displayState.modOutputColor || "#B57CFF",
                effect: "Modded potion (" + (displayState.modId || "mod") + ")",
                duration: "Modded",
                isBase: false
            }
        }
        return Potions.describeState(displayState)
    }

    // Combined list of ALL vanilla + discovered modded brewing ingredients
    readonly property var allIngredients: {
        var list = []
        for (var i = 0; i < Potions.INGREDIENTS.length; ++i) {
            list.push(Potions.INGREDIENTS[i])
        }
        for (var j = 0; j < moddedIngredients.length; ++j) {
            list.push(moddedIngredients[j])
        }
        return list
    }

    readonly property var filteredIngredients: {
        var q = ingSearchQuery.trim().toLowerCase()
        var src = allIngredients
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var it = src[i]
            if (String(it.name || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.id || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.hint || "").toLowerCase().indexOf(q) >= 0 ||
                String(it.modId || "").toLowerCase().indexOf(q) >= 0) {
                out.push(it)
            }
        }
        return out
    }

    readonly property var filteredPotions: {
        var q = searchQuery.trim().toLowerCase()
        var out = []
        for (var i = 0; i < Potions.ALL_BREWABLE_IDS.length; ++i) {
            var id = Potions.ALL_BREWABLE_IDS[i]
            var p = Potions.POTIONS[id]
            if (!p) continue
            if (q.length === 0 ||
                p.name.toLowerCase().indexOf(q) >= 0 ||
                p.effect.toLowerCase().indexOf(q) >= 0 ||
                id.indexOf(q) >= 0) {
                out.push(p)
            }
        }
        return out
    }

    function findIngredientMeta(ingId) {
        if (Potions.INGREDIENT_MAP[ingId]) return Potions.INGREDIENT_MAP[ingId]
        for (var i = 0; i < moddedIngredients.length; ++i) {
            if (moddedIngredients[i].id === ingId) return moddedIngredients[i]
        }
        return null
    }

    function canBrewAny(st, ingId) {
        if (Potions.canBrewIngredient(st, ingId)) return true
        for (var i = 0; i < moddedRecipes.length; ++i) {
            var r = moddedRecipes[i]
            if (r.ingredientId === ingId && (r.inputPotion === st.potionId || r.inputPotion === "awkward" && st.potionId === "awkward")) {
                return true
            }
        }
        return false
    }

    function describeAnyState(st) {
        if (st && st.modOutputName) {
            return {
                title: st.modOutputName,
                color: st.modOutputColor || "#B57CFF",
                effect: "Modded potion (" + (st.modId || "mod") + ")",
                duration: "Modded",
                isBase: false
            }
        }
        return Potions.describeState(st || Potions.makeInitialState())
    }

    function pausePonder(snapToCurrent) {
        ponderTimer.stop()
        singleBrewAnim.stop()
        ponderPlaying = false
        if (snapToCurrent) {
            var snap = stepSnapshots[Math.max(0, Math.min(currentStepIndex, stepSnapshots.length - 1))]
            if (snap) {
                brewState = Potions.cloneState(snap.state)
                displayState = Potions.cloneState(snap.state)
                activeIngredientId = snap.ingId || ""
                activeIngredientTexUrl = snap.texUrl || ""
                brewArrowProgress = currentStepIndex > 0 ? 1.0 : 0.0
            }
            ponderFocus = ""
            ponderCaptionError = false
        }
    }

    function triggerSingleBrewAnimation(prevSt, nextSt, ingId, texUrl, captionText) {
        activeIngredientId = ingId
        activeIngredientTexUrl = texUrl || ""
        ponderCaption = captionText || ""
        ponderCaptionError = false
        displayState = Potions.cloneState(prevSt)
        pendingBrewResult = Potions.cloneState(nextSt)
        singleBrewAnim.restart()
    }

    function hintForInvalidReaction(st, ingItem) {
        var name = ingItem ? ingItem.name : "That item"
        if (st.potionId === "water") {
            if (ingItem && ingItem.group === "modifier") {
                return name + " modifies brewed potions — try Nether Wart on Water Bottle first!"
            }
            if (ingItem && ingItem.group === "effect") {
                return name + " needs Awkward Potion — drop Nether Wart on Water Bottle first!"
            }
            return name + " has no reaction with Water Bottle."
        }
        if (st.potionId === "awkward") {
            if (ingItem && ingItem.id === "nether_wart") return "Already an Awkward Potion — drop an effect ingredient next!"
            if (ingItem && ingItem.group === "modifier") return name + " needs an effect potion first (e.g. Sugar, Blaze Powder, Golden Carrot)!"
            return name + " cannot brew directly into Awkward Potion."
        }
        if (ingItem && ingItem.id === "redstone") return "This potion cannot be extended with Redstone Dust."
        if (ingItem && ingItem.id === "glowstone") return "This potion cannot be amplified with Glowstone Dust."
        if (ingItem && ingItem.id === "dragons_breath") return "Convert to Splash Potion with Gunpowder before adding Dragon's Breath!"
        if (ingItem && ingItem.id === "gunpowder") return "Already a Splash or Lingering potion."
        return name + " has no brewing reaction with " + describeAnyState(st).title + "."
    }

    // Free experimentation handler — works for BOTH drag-and-drop AND click!
    // If currently inspecting an earlier step, branches cleanly from that step.
    function experimentIngredient(ingItem) {
        if (!ingItem) return
        pausePonder(true)
        var ingId = ingItem.id
        var texUrl = ingItem.textureUrl || ""

        var prev = Potions.cloneState(brewState)
        var next = Potions.applyIngredient(prev, ingId)
        var outTitle = ""

        if (next) {
            outTitle = describeAnyState(next).title
        } else {
            // Check discovered modded recipes
            for (var i = 0; i < moddedRecipes.length; ++i) {
                var r = moddedRecipes[i]
                if (r.ingredientId === ingId && r.inputPotion === prev.potionId) {
                    next = Potions.cloneState(prev)
                    next.modOutputName = r.outputName
                    next.modOutputColor = r.outputColor || "#B57CFF"
                    next.modId = r.modId || "mod"
                    next.steps.push(ingId)
                    outTitle = r.outputName
                    break
                }
            }
        }

        if (next) {
            var baseHist = stepSnapshots.slice(0, currentStepIndex + 1)
            baseHist.push({
                state: Potions.cloneState(next),
                ingId: ingId,
                ingName: ingItem.name,
                texUrl: texUrl
            })
            stepSnapshots = baseHist
            currentStepIndex = baseHist.length - 1
            brewState = Potions.cloneState(next)
            triggerSingleBrewAnimation(prev, next, ingId, texUrl,
                "Step " + currentStepIndex + "/" + (baseHist.length - 1) + ": " + ingItem.name + " -> " + outTitle)
            return
        }

        // Free experimentation feedback: gentle shake + helpful reaction hint
        singleBrewAnim.stop()
        activeIngredientId = ingId
        activeIngredientTexUrl = texUrl
        brewArrowProgress = 0.0
        ponderFocus = "ingredient"
        ponderCaptionError = true
        ponderCaption = hintForInvalidReaction(prev, ingItem)
        rejectShakeAnim.restart()
        captionFadeTimer.restart()
    }

    // Jump non-destructively to ANY step (0 .. totalBrewSteps) to inspect what you get at that step!
    function goToStep(targetIdx, animateStep) {
        pausePonder(false)
        rejectShakeAnim.stop()
        if (!stepSnapshots || stepSnapshots.length === 0) return
        var clamped = Math.max(0, Math.min(targetIdx, stepSnapshots.length - 1))
        var snap = stepSnapshots[clamped]
        var total = stepSnapshots.length - 1
        currentStepIndex = clamped
        brewState = Potions.cloneState(snap.state)
        ponderCaptionError = false

        var snapInfo = describeAnyState(snap.state)
        if (clamped === 0) {
            displayState = Potions.cloneState(snap.state)
            activeIngredientId = ""
            activeIngredientTexUrl = ""
            brewArrowProgress = 0.0
            ponderFocus = "result"
            ponderCaption = total > 0 ? ("Step 0/" + total + ": Water Bottle (Starting Base)") : ""
            return
        }

        var cap = "Step " + clamped + "/" + total + ": " + snap.ingName + " -> " + snapInfo.title
        if (animateStep && clamped > 0) {
            var prevSnap = stepSnapshots[clamped - 1]
            triggerSingleBrewAnimation(prevSnap.state, snap.state, snap.ingId, snap.texUrl, cap)
        } else {
            displayState = Potions.cloneState(snap.state)
            activeIngredientId = snap.ingId
            activeIngredientTexUrl = snap.texUrl || ""
            brewArrowProgress = 1.0
            ponderFocus = "result"
            ponderCaption = cap
        }
    }

    function stepBack() {
        if (currentStepIndex > 0) {
            goToStep(currentStepIndex - 1, false)
        }
    }

    function stepForward() {
        if (currentStepIndex < totalBrewSteps) {
            goToStep(currentStepIndex + 1, true)
        }
    }

    function resetBottle() {
        pausePonder(false)
        rejectShakeAnim.stop()
        var initSt = Potions.makeInitialState()
        stepSnapshots = [{
            state: initSt,
            ingId: "",
            ingName: "Water Bottle",
            texUrl: ""
        }]
        currentStepIndex = 0
        brewState = Potions.cloneState(initSt)
        displayState = Potions.cloneState(initSt)
        activeIngredientId = ""
        activeIngredientTexUrl = ""
        brewArrowProgress = 0.0
        ponderCaption = ""
        ponderCaptionError = false
        ponderFocus = ""
    }

    function togglePonderPlayback() {
        if (totalBrewSteps <= 0) return
        if (ponderPlaying) {
            pausePonder(true)
            return
        }
        startPonderPlayback(currentStepIndex >= totalBrewSteps ? 0 : currentStepIndex)
    }

    function startPonderPlayback(fromStep) {
        if (totalBrewSteps <= 0) return
        singleBrewAnim.stop()
        rejectShakeAnim.stop()
        ponderTimer.stop()
        var startIdx = (fromStep !== undefined) ? Math.max(0, Math.min(fromStep, totalBrewSteps - 1)) : 0
        currentStepIndex = startIdx
        var startSnap = stepSnapshots[startIdx]
        brewState = Potions.cloneState(startSnap.state)
        displayState = Potions.cloneState(startSnap.state)
        ponderTargetIndex = startIdx + 1
        ponderPlaying = true
        ponderCaptionError = false
        runNextPonderStep()
    }

    function runNextPonderStep() {
        if (!ponderPlaying || ponderTargetIndex >= stepSnapshots.length) {
            ponderPlaying = false
            ponderFocus = "result"
            if (stepSnapshots.length > 0) {
                var lastIdx = stepSnapshots.length - 1
                currentStepIndex = lastIdx
                var lastSnap = stepSnapshots[lastIdx]
                brewState = Potions.cloneState(lastSnap.state)
                displayState = Potions.cloneState(lastSnap.state)
                ponderCaption = "Step " + lastIdx + "/" + totalBrewSteps + ": " +
                                lastSnap.ingName + " -> " + describeAnyState(lastSnap.state).title
            }
            return
        }
        var prevSnap = stepSnapshots[ponderTargetIndex - 1]
        var nextSnap = stepSnapshots[ponderTargetIndex]
        currentStepIndex = ponderTargetIndex
        brewState = Potions.cloneState(nextSnap.state)
        var cap = "Step " + ponderTargetIndex + "/" + totalBrewSteps + ": " +
                  nextSnap.ingName + " -> " + describeAnyState(nextSnap.state).title
        triggerSingleBrewAnimation(prevSnap.state, nextSnap.state, nextSnap.ingId, nextSnap.texUrl, cap)
        ponderTargetIndex += 1
    }

    function loadPotionPreset(potionId) {
        var finalState = Potions.buildStateForPotion(potionId)
        var steps = (finalState.steps || []).slice()
        var cur = Potions.makeInitialState()
        var snaps = [{
            state: Potions.cloneState(cur),
            ingId: "",
            ingName: "Water Bottle",
            texUrl: ""
        }]
        for (var i = 0; i < steps.length; ++i) {
            var n = Potions.applyIngredient(cur, steps[i])
            if (!n) break
            var meta = findIngredientMeta(steps[i])
            snaps.push({
                state: Potions.cloneState(n),
                ingId: steps[i],
                ingName: meta ? meta.name : steps[i],
                texUrl: (meta && meta.textureUrl) ? meta.textureUrl : ""
            })
            cur = n
        }
        stepSnapshots = snaps
        currentStepIndex = 0
        viewMode = "brew"
        startPonderPlayback(0)
    }

    function isPointInBrewDropZone(px, py) {
        var pt = standCard.mapFromItem(potionRoot, px, py)
        return pt.x >= -12 && pt.x <= standCard.width + 12 &&
               pt.y >= -12 && pt.y <= standCard.height + 12
    }

    // Continuous authentic Minecraft ticking bubbles while brewing or pondering
    NumberAnimation on bubblePhase {
        running: potionRoot.visible && (singleBrewAnim.running || potionRoot.ponderPlaying)
        from: 0.0
        to: 1.0
        duration: 1400
        loops: Animation.Infinite
    }

    // Gentle slot shake when experimenting with an incompatible ingredient
    SequentialAnimation {
        id: rejectShakeAnim
        NumberAnimation { target: potionRoot; property: "slotShakeX"; to: -5; duration: 45 }
        NumberAnimation { target: potionRoot; property: "slotShakeX"; to: 5;  duration: 45 }
        NumberAnimation { target: potionRoot; property: "slotShakeX"; to: -3; duration: 40 }
        NumberAnimation { target: potionRoot; property: "slotShakeX"; to: 3;  duration: 40 }
        NumberAnimation { target: potionRoot; property: "slotShakeX"; to: 0;  duration: 35 }
    }

    // Create Ponder-style smooth drop + vanilla brew arrow fill + bottle color morph & pulse
    SequentialAnimation {
        id: singleBrewAnim

        ScriptAction {
            script: potionRoot.ponderFocus = "ingredient"
        }

        ParallelAnimation {
            NumberAnimation {
                target: potionRoot
                property: "dropOffsetY"
                from: -14
                to: 0
                duration: 210
                easing.type: Easing.OutBounce
            }
            NumberAnimation {
                target: potionRoot
                property: "brewArrowProgress"
                from: 0.0
                to: 1.0
                duration: 600
                easing.type: Easing.Linear
            }
        }

        ScriptAction {
            script: {
                potionRoot.ponderFocus = "result"
                if (potionRoot.pendingBrewResult) {
                    potionRoot.displayState = Potions.cloneState(potionRoot.pendingBrewResult)
                }
            }
        }

        SequentialAnimation {
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.0; to: 1.18; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.18; to: 1.0; duration: 160; easing.type: Easing.OutBack }
        }

        ScriptAction {
            script: {
                if (potionRoot.ponderPlaying) {
                    ponderTimer.restart()
                } else {
                    captionFadeTimer.restart()
                }
            }
        }
    }

    Timer {
        id: ponderTimer
        interval: 680
        onTriggered: potionRoot.runNextPonderStep()
    }

    Timer {
        id: captionFadeTimer
        interval: 2600
        onTriggered: {
            if (!potionRoot.ponderPlaying) {
                potionRoot.ponderCaption = ""
                potionRoot.ponderCaptionError = false
                potionRoot.ponderFocus = ""
            }
        }
    }

    Timer {
        id: recipeCopyTimer
        interval: 1500
        onTriggered: potionRoot.copiedFlash = false
    }

    // Theme-skinned authentic Minecraft 18x18 inventory slot
    component JeiSlot: Item {
        id: jslot
        property bool highlighted: false
        property color glowColor: blaze.accentBright

        Image {
            id: slotTex
            anchors.fill: parent
            source: potionRoot.guiSlotUrl
            smooth: false
            mipmap: false
            fillMode: Image.Stretch
        }

        Rectangle {
            anchors.fill: parent
            visible: slotTex.status !== Image.Ready
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 1
                anchors.leftMargin: 1
                color: blaze.themeBorderStrong
                Rectangle {
                    anchors.fill: parent
                    anchors.rightMargin: 1
                    anchors.bottomMargin: 1
                    color: blaze.themeBgInput
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: jslot.highlighted
            color: blaze.isLightTheme ? "#44FFFFFF" : "#30FFFFFF"
            border.color: jslot.glowColor
            border.width: 1
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // =====================================================================
        // 1. REAL THEME-SKINNED MINECRAFT BREWING STAND + CREATE PONDER STAGE
        // =====================================================================
        Rectangle {
            id: standCard
            Layout.fillWidth: true
            implicitHeight: standCardCol.implicitHeight + 18
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: potionRoot.dropTargetHot
                              ? blaze.accentBright
                              : (potionRoot.info.isBase ? blaze.themeBorder : potionRoot.info.color)
                border.width: potionRoot.dropTargetHot ? 2 : 1
                Behavior on border.color { ColorAnimation { duration: 180 } }
            }

            ColumnLayout {
                id: standCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 7

                // Real Theme-Skinned Minecraft Brewing Stand GUI (176x84 @ crisp 2x -> 352x168)
                Item {
                    id: standViewport
                    Layout.fillWidth: true
                    readonly property real guiScale: Math.min(2.0, Math.max(1.5, Math.floor((width / 176.0) * 4) / 4))
                    readonly property real guiW: Math.round(176 * guiScale)
                    readonly property real guiH: Math.round(84 * guiScale)
                    Layout.preferredHeight: guiH

                    Item {
                        id: mcGui
                        anchors.centerIn: parent
                        width: standViewport.guiW
                        height: standViewport.guiH
                        readonly property real s: standViewport.guiScale

                        // Authentic Minecraft Brewing Stand GUI re-skinned dynamically to Blaze's active theme
                        Image {
                            id: brewBgImg
                            anchors.fill: parent
                            source: potionRoot.brewingBgUrl
                            smooth: false
                            mipmap: false
                            fillMode: Image.Stretch
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: brewBgImg.status !== Image.Ready
                            color: blaze.themeBgCardAlt
                            border.color: blaze.themeBorder
                            border.width: 2
                        }

                        // Container Title ("Brewing Stand") in active theme text tone
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Math.round(5 * mcGui.s)
                            text: "Brewing Stand"
                            color: blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: Math.max(8, Math.round(7.5 * mcGui.s))
                        }

                        // 1. REAL Fuel Length Bar (18x4 at 60, 44)
                        Item {
                            x: Math.round(60 * mcGui.s)
                            y: Math.round(44 * mcGui.s)
                            width: Math.round(18 * mcGui.s)
                            height: Math.round(4 * mcGui.s)
                            clip: true

                            Image {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                width: Math.round(18 * mcGui.s)
                                height: Math.round(4 * mcGui.s)
                                source: "image://mcasset/gui/" + encodeURIComponent(potionRoot.mcVer) + "/brewing_fuel"
                                smooth: false
                                mipmap: false
                                fillMode: Image.Stretch
                            }
                        }

                        // 2. REAL Rising Bubbles Sprite (12x29 at 63, 14 — clipped bottom-up)
                        Item {
                            readonly property int pixH: potionRoot.mcBubbleHeight
                            x: Math.round(63 * mcGui.s)
                            y: Math.round((14 + (29 - pixH)) * mcGui.s)
                            width: Math.round(12 * mcGui.s)
                            height: Math.round(pixH * mcGui.s)
                            clip: true
                            visible: pixH > 0

                            Image {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                width: Math.round(12 * mcGui.s)
                                height: Math.round(29 * mcGui.s)
                                source: "image://mcasset/gui/" + encodeURIComponent(potionRoot.mcVer) + "/brewing_bubbles"
                                smooth: false
                                mipmap: false
                                fillMode: Image.Stretch
                            }
                        }

                        // 3. REAL Downward Brew Progress Arrow Sprite (9x28 at 97, 16 — clipped top-down)
                        Item {
                            readonly property int pixH: Math.round(28 * potionRoot.brewArrowProgress)
                            x: Math.round(97 * mcGui.s)
                            y: Math.round(16 * mcGui.s)
                            width: Math.round(9 * mcGui.s)
                            height: Math.round(pixH * mcGui.s)
                            clip: true
                            visible: pixH > 0

                            Image {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                width: Math.round(9 * mcGui.s)
                                height: Math.round(28 * mcGui.s)
                                source: "image://mcasset/gui/" + encodeURIComponent(potionRoot.mcVer) + "/brewing_progress"
                                smooth: false
                                mipmap: false
                                fillMode: Image.Stretch
                            }
                        }

                        // 4. Blaze Powder Fuel Slot (16x16 at 17, 17)
                        Item {
                            x: Math.round(17 * mcGui.s)
                            y: Math.round(17 * mcGui.s)
                            width: Math.round(16 * mcGui.s)
                            height: Math.round(16 * mcGui.s)

                            ToolsIcon {
                                anchors.fill: parent
                                kind: "blaze_powder"
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: fuelHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: fuelHov }
                            ToolTip.visible: fuelHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: "Blaze Powder (Fuel: 20 brews)"
                        }

                        // 5. Top Ingredient Input Slot (16x16 at 79, 17) — Drag Drop Target + Ponder Focus Ring
                        Item {
                            id: ingSlotHit
                            x: Math.round(79 * mcGui.s) + potionRoot.slotShakeX
                            y: Math.round(17 * mcGui.s)
                            width: Math.round(16 * mcGui.s)
                            height: Math.round(16 * mcGui.s)

                            // Drop target / Ponder highlight ring
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -3
                                visible: potionRoot.draggingItem || potionRoot.ponderFocus === "ingredient"
                                color: potionRoot.dropTargetHot ? blaze.accentTint : "transparent"
                                border.color: potionRoot.ponderCaptionError ? "#FF5C6C" : blaze.accentBright
                                border.width: 2
                                radius: 2
                                SequentialAnimation on opacity {
                                    running: potionRoot.draggingItem || potionRoot.ponderFocus === "ingredient"
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 1.0; to: 0.35; duration: 340 }
                                    NumberAnimation { from: 0.35; to: 1.0; duration: 340 }
                                }
                            }

                            ToolsIcon {
                                visible: potionRoot.activeIngredientId.length > 0
                                x: 0
                                y: potionRoot.dropOffsetY
                                width: parent.width
                                height: parent.height
                                kind: potionRoot.activeIngredientId.length > 0 ? potionRoot.activeIngredientId : "nether_wart"
                                customTextureUrl: potionRoot.activeIngredientTexUrl
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: ingSlotHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: ingSlotHov }
                            ToolTip.visible: ingSlotHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: {
                                if (potionRoot.activeIngredientId.length === 0) return "Drop or click any ingredient below to brew"
                                var o = potionRoot.findIngredientMeta(potionRoot.activeIngredientId)
                                return o ? (o.name + (o.hint ? (" — " + o.hint) : "")) : potionRoot.activeIngredientId
                            }
                        }

                        // 6. Left Potion Slot (16x16 at 56, 51)
                        Item {
                            x: Math.round(56 * mcGui.s)
                            y: Math.round(51 * mcGui.s)
                            width: Math.round(16 * mcGui.s)
                            height: Math.round(16 * mcGui.s)

                            ToolsIcon {
                                anchors.fill: parent
                                scale: potionRoot.bottlePulse
                                kind: "potion"
                                liquidColor: potionRoot.info.color
                                bottleForm: potionRoot.displayState.form
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: bLeftHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: bLeftHov }
                            ToolTip.visible: bLeftHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: potionRoot.info.title + " (" + potionRoot.info.duration + ")"
                        }

                        // 7. Center Potion Slot (16x16 at 79, 58)
                        Item {
                            x: Math.round(79 * mcGui.s)
                            y: Math.round(58 * mcGui.s)
                            width: Math.round(16 * mcGui.s)
                            height: Math.round(16 * mcGui.s)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -3
                                visible: potionRoot.ponderFocus === "result"
                                color: "transparent"
                                border.color: potionRoot.info.color
                                border.width: 2
                                radius: 2
                            }

                            ToolsIcon {
                                anchors.fill: parent
                                scale: potionRoot.bottlePulse
                                kind: "potion"
                                liquidColor: potionRoot.info.color
                                bottleForm: potionRoot.displayState.form
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: bMidHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: bMidHov }
                            ToolTip.visible: bMidHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: potionRoot.info.title + "\n" + potionRoot.info.effect
                        }

                        // 8. Right Potion Slot (16x16 at 102, 51)
                        Item {
                            x: Math.round(102 * mcGui.s)
                            y: Math.round(51 * mcGui.s)
                            width: Math.round(16 * mcGui.s)
                            height: Math.round(16 * mcGui.s)

                            ToolsIcon {
                                anchors.fill: parent
                                scale: potionRoot.bottlePulse
                                kind: "potion"
                                liquidColor: potionRoot.info.color
                                bottleForm: potionRoot.displayState.form
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: bRightHov.hovered
                                color: "#60FFFFFF"
                            }
                            HoverHandler { id: bRightHov }
                            ToolTip.visible: bRightHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: potionRoot.info.title + " (" + potionRoot.info.duration + ")"
                        }
                    }
                }

                // Create Ponder Narration / Drag Prompt / Experiment Hint Bar
                Rectangle {
                    visible: potionRoot.draggingItem || potionRoot.ponderCaption.length > 0
                    Layout.fillWidth: true
                    implicitHeight: ponderCaptionTxt.implicitHeight + 10
                    radius: blaze.themeRadiusControl
                    color: potionRoot.ponderCaptionError ? blaze.themeDangerBg : blaze.themeBgInput
                    border.color: potionRoot.ponderCaptionError
                                  ? blaze.themeDangerBorder
                                  : (potionRoot.dropTargetHot ? blaze.accentBright : blaze.accentBorderMuted)
                    border.width: 1

                    Text {
                        id: ponderCaptionTxt
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        text: {
                            if (potionRoot.draggingItem && potionRoot.draggedIng) {
                                return potionRoot.dropTargetHot
                                       ? ("Release to brew " + potionRoot.draggedIng.name + "!")
                                       : ("Drag " + potionRoot.draggedIng.name + " onto the Brewing Stand")
                            }
                            return potionRoot.ponderCaption
                        }
                        color: potionRoot.ponderCaptionError ? blaze.themeDangerFg : blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                    }
                }

                // Result Name + Duration + Effect Summary (reflects the currently inspected step!)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: potionRoot.info.title
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        visible: !potionRoot.info.isBase
                        implicitWidth: durTxt.implicitWidth + 10
                        implicitHeight: 18
                        radius: blaze.themeRadiusSmall
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorderStrong
                        border.width: 1
                        Text {
                            id: durTxt
                            anchors.centerIn: parent
                            text: potionRoot.info.duration
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }
                }

                Text {
                    text: potionRoot.info.effect
                    color: blaze.themeTextSecondary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                // =============================================================
                // INTERACTIVE CREATE PONDER STEP SCRUBBER BAR (CLICK ANY STEP!)
                // =============================================================
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    // Clickable Step Timeline Segments (Step 0 Water Bottle .. Step N Final Potion)
                    RowLayout {
                        visible: potionRoot.totalBrewSteps > 0
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: potionRoot.stepSnapshots
                            delegate: Rectangle {
                                id: stepSeg
                                required property var modelData
                                required property int index

                                readonly property bool isCurrent: index === potionRoot.currentStepIndex
                                readonly property bool isReached: index <= potionRoot.currentStepIndex
                                readonly property var stepInfo: potionRoot.describeAnyState(modelData.state)

                                Layout.fillWidth: true
                                implicitHeight: 34
                                radius: blaze.themeRadiusSmall
                                color: isCurrent
                                       ? blaze.accentTint
                                       : (segHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                                border.color: isCurrent
                                              ? blaze.accentBright
                                              : (segHov.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle)
                                border.width: 1
                                opacity: isReached || segHov.hovered ? 1.0 : 0.52
                                Behavior on opacity { NumberAnimation { duration: 100 } }

                                HoverHandler { id: segHov }

                                // Real Minecraft icon for this step (Water Bottle at 0, Ingredient at 1..N)
                                ToolsIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 4
                                    width: 18
                                    height: 18
                                    kind: stepSeg.index === 0 ? "potion" : stepSeg.modelData.ingId
                                    liquidColor: stepSeg.index === 0 ? "#385DC6" : "#FFFFFF"
                                    customTextureUrl: stepSeg.modelData.texUrl || ""
                                }

                                // Create-style bottom timeline progress bar inside each segment
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 3
                                    height: 3
                                    radius: 1
                                    color: blaze.themeBorderSubtle
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        radius: 1
                                        color: stepSeg.isCurrent ? blaze.accentBright : blaze.accentSoft
                                        width: {
                                            if (stepSeg.index < potionRoot.currentStepIndex) return parent.width
                                            if (stepSeg.index === potionRoot.currentStepIndex) {
                                                return stepSeg.index === 0
                                                       ? parent.width
                                                       : Math.round(parent.width * Math.max(0.15, potionRoot.brewArrowProgress))
                                            }
                                            return 0
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        // Clicking forward animates into that step; clicking back jumps directly to inspect it
                                        potionRoot.goToStep(stepSeg.index, stepSeg.index > potionRoot.currentStepIndex)
                                    }
                                }

                                ToolTip.visible: segHov.hovered
                                ToolTip.delay: 160
                                ToolTip.text: {
                                    if (stepSeg.index === 0) return "Step 0: Water Bottle (click to inspect)"
                                    return "Step " + stepSeg.index + ": " + stepSeg.modelData.ingName +
                                           "\nResult: " + stepSeg.stepInfo.title + " (" + stepSeg.stepInfo.duration + ")"
                                }
                            }
                        }
                    }

                    // Compact Ponder Transport Bar (Step Back | Play/Pause | Step Forward | Step X/N | Copy | Reset)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        // Step Back (<|)
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 26
                            radius: blaze.themeRadiusControl
                            opacity: potionRoot.currentStepIndex > 0 ? 1.0 : 0.35
                            color: prevHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                            border.color: prevHov.hovered && potionRoot.currentStepIndex > 0 ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                            HoverHandler { id: prevHov }
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                kind: "prev"
                                ink: blaze.themeTextPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: potionRoot.currentStepIndex > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: potionRoot.stepBack()
                            }
                            ToolTip.visible: prevHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: "Go back 1 step"
                        }

                        // Play / Pause Ponder Animation (single place on page!)
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 26
                            radius: blaze.themeRadiusControl
                            opacity: potionRoot.totalBrewSteps > 0 ? 1.0 : 0.35
                            color: potionRoot.ponderPlaying
                                   ? blaze.accentTint
                                   : (playHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                            border.color: (potionRoot.ponderPlaying || (playHov.hovered && potionRoot.totalBrewSteps > 0))
                                          ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                            HoverHandler { id: playHov }
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                kind: potionRoot.ponderPlaying ? "pause" : "play"
                                ink: potionRoot.ponderPlaying ? blaze.accentSoft : blaze.themeTextPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: potionRoot.totalBrewSteps > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: potionRoot.togglePonderPlayback()
                            }
                            ToolTip.visible: playHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: potionRoot.ponderPlaying ? "Pause Ponder" : "Play Ponder step-by-step"
                        }

                        // Step Forward (|>)
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 26
                            radius: blaze.themeRadiusControl
                            opacity: potionRoot.currentStepIndex < potionRoot.totalBrewSteps ? 1.0 : 0.35
                            color: nextHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                            border.color: nextHov.hovered && potionRoot.currentStepIndex < potionRoot.totalBrewSteps ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                            HoverHandler { id: nextHov }
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                kind: "next"
                                ink: blaze.themeTextPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: potionRoot.currentStepIndex < potionRoot.totalBrewSteps
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: potionRoot.stepForward()
                            }
                            ToolTip.visible: nextHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: "Go forward 1 step"
                        }

                        // Step Readout
                        Text {
                            text: potionRoot.totalBrewSteps > 0
                                  ? ("Step " + potionRoot.currentStepIndex + " / " + potionRoot.totalBrewSteps)
                                  : "Ready to brew"
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                        }

                        // Single Copy Recipe Icon Button
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 26
                            radius: blaze.themeRadiusControl
                            opacity: !potionRoot.info.isBase ? 1.0 : 0.35
                            color: potionRoot.copiedFlash ? blaze.themeSuccessBg : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                            border.color: potionRoot.copiedFlash ? blaze.themeSuccessBorder : blaze.themeBorder
                            border.width: 1
                            HoverHandler { id: cpHov }
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                kind: "copy"
                                ink: potionRoot.copiedFlash ? blaze.themeSuccessFg : blaze.themeTextPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !potionRoot.info.isBase
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    blaze.copyToClipboard(Potions.recipeTextSummary(potionRoot.brewState))
                                    potionRoot.copiedFlash = true
                                    recipeCopyTimer.restart()
                                }
                            }
                            ToolTip.visible: cpHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: potionRoot.copiedFlash ? "Copied!" : "Copy brewing recipe"
                        }

                        // Single Reset Bottle Icon Button
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 26
                            radius: blaze.themeRadiusControl
                            opacity: potionRoot.totalBrewSteps > 0 ? 1.0 : 0.35
                            color: rsHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1
                            HoverHandler { id: rsHov }
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                kind: "reset"
                                ink: blaze.themeTextPrimary
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: potionRoot.totalBrewSteps > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: potionRoot.resetBottle()
                            }
                            ToolTip.visible: rsHov.hovered
                            ToolTip.delay: 180
                            ToolTip.text: "Clear stand back to Water Bottle"
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 2. MODE SWITCHER (DRAG INGREDIENTS SHELF vs ALL POTIONS CATALOG)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                HoverHandler { id: bmHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: potionRoot.viewMode === "brew"
                           ? blaze.accentTint
                           : (bmHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: potionRoot.viewMode === "brew" ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ToolsIcon { kind: "brewing"; width: 14; height: 14; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "Ingredients (" + potionRoot.allIngredients.length + ")"
                        color: potionRoot.viewMode === "brew" ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: potionRoot.viewMode = "brew"
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                HoverHandler { id: catHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: potionRoot.viewMode === "catalog"
                           ? blaze.accentTint
                           : (catHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: potionRoot.viewMode === "catalog" ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ToolsIcon { kind: "potion"; liquidColor: "#33EBFF"; width: 14; height: 14; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "All Potions (" + Potions.ALL_BREWABLE_IDS.length + ")"
                        color: potionRoot.viewMode === "catalog" ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: potionRoot.viewMode = "catalog"
                }
            }
        }

        // =====================================================================
        // 3A. FREE DRAG-AND-DROP INGREDIENT INVENTORY (VANILLA + MODDED)
        // =====================================================================
        ColumnLayout {
            visible: potionRoot.viewMode === "brew"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7

            // Search bar + Drag hint
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                TextField {
                    id: ingSearchField
                    Layout.fillWidth: true
                    implicitHeight: 28
                    text: potionRoot.ingSearchQuery
                    onTextChanged: potionRoot.ingSearchQuery = text
                    placeholderText: "Drag or click any ingredient to experiment..."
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
                            border.color: ingSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                            border.width: 1
                        }
                    }
                }

                Rectangle {
                    visible: potionRoot.moddedIngredients.length > 0
                    implicitWidth: modCntLbl.implicitWidth + 10
                    implicitHeight: 24
                    radius: blaze.themeRadiusSmall
                    color: blaze.accentTint
                    border.color: blaze.accentBorderMuted
                    border.width: 1
                    Text {
                        id: modCntLbl
                        anchors.centerIn: parent
                        text: "+" + potionRoot.moddedIngredients.length + " mod"
                        color: blaze.accentSoft
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }
            }

            // Crisp Minecraft-Inventory-Style Draggable Ingredient Grid (All items active & freely draggable!)
            GridView {
                id: ingGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                interactive: !potionRoot.draggingItem
                property int cols: Math.max(5, Math.floor(width / 54))
                cellWidth: Math.floor(width / cols)
                cellHeight: 54
                boundsBehavior: Flickable.StopAtBounds
                model: potionRoot.filteredIngredients
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: gridCell
                    required property var modelData
                    width: ingGrid.cellWidth
                    height: ingGrid.cellHeight

                    readonly property bool validNow: potionRoot.canBrewAny(potionRoot.brewState, modelData.id)
                    readonly property bool isModded: modelData.group === "modded"

                    JeiSlot {
                        id: invSlot
                        anchors.centerIn: parent
                        width: 44
                        height: 44
                        highlighted: slotHover.hovered
                        glowColor: gridCell.validNow ? blaze.accentBright : blaze.themeBorderStrong

                        ToolsIcon {
                            anchors.centerIn: parent
                            width: 28
                            height: 28
                            kind: gridCell.modelData.id
                            liquidColor: gridCell.modelData.color || "#FFFFFF"
                            customTextureUrl: gridCell.modelData.textureUrl || ""
                        }

                        // Subtle corner dot when this ingredient reacts with the current bottle
                        Rectangle {
                            visible: gridCell.validNow
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 4
                            width: 5
                            height: 5
                            radius: 2.5
                            color: blaze.accentBright
                        }

                        // Subtle modded badge dot at top-left
                        Rectangle {
                            visible: gridCell.isModded
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.margins: 4
                            width: 5
                            height: 5
                            radius: 2.5
                            color: "#B57CFF"
                        }

                        HoverHandler { id: slotHover }

                        MouseArea {
                            id: dragArea
                            anchors.fill: parent
                            cursorShape: potionRoot.draggingItem ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            preventStealing: true

                            property real pressX: 0
                            property real pressY: 0
                            property bool movedEnough: false

                            onPressed: function(mouse) {
                                pressX = mouse.x
                                pressY = mouse.y
                                movedEnough = false
                            }

                            onPositionChanged: function(mouse) {
                                var dx = mouse.x - pressX
                                var dy = mouse.y - pressY
                                if (!movedEnough && (dx * dx + dy * dy) > 36) {
                                    movedEnough = true
                                    potionRoot.draggingItem = true
                                    potionRoot.draggedIng = gridCell.modelData
                                }
                                if (movedEnough) {
                                    var pt = dragArea.mapToItem(potionRoot, mouse.x, mouse.y)
                                    potionRoot.dragX = pt.x
                                    potionRoot.dragY = pt.y
                                    potionRoot.dropTargetHot = potionRoot.isPointInBrewDropZone(pt.x, pt.y)
                                }
                            }

                            onReleased: function(mouse) {
                                if (movedEnough) {
                                    var pt = dragArea.mapToItem(potionRoot, mouse.x, mouse.y)
                                    var dropped = potionRoot.isPointInBrewDropZone(pt.x, pt.y)
                                    var picked = potionRoot.draggedIng
                                    potionRoot.draggingItem = false
                                    potionRoot.draggedIng = null
                                    potionRoot.dropTargetHot = false
                                    if (dropped && picked) {
                                        potionRoot.experimentIngredient(picked)
                                    }
                                } else {
                                    // Quick click also brews / experiments immediately
                                    potionRoot.experimentIngredient(gridCell.modelData)
                                }
                                movedEnough = false
                            }

                            onCanceled: {
                                potionRoot.draggingItem = false
                                potionRoot.draggedIng = null
                                potionRoot.dropTargetHot = false
                                movedEnough = false
                            }
                        }

                        ToolTip.visible: slotHover.hovered && !potionRoot.draggingItem
                        ToolTip.delay: 180
                        ToolTip.text: {
                            var nm = gridCell.modelData.name
                            var extra = gridCell.modelData.hint ? ("\n" + gridCell.modelData.hint) : ""
                            var status = gridCell.validNow ? "\n(Reacts with current bottle)" : "\n(Drag onto Brewing Stand to test)"
                            return nm + extra + status
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 3B. SEARCHABLE ALL-POTIONS CATALOG (CLICK TO PONDER-REPLAY RECIPE!)
        // =====================================================================
        ColumnLayout {
            visible: potionRoot.viewMode === "catalog"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            TextField {
                id: potionSearchField
                Layout.fillWidth: true
                implicitHeight: 30
                text: potionRoot.searchQuery
                onTextChanged: potionRoot.searchQuery = text
                placeholderText: "Search potions or effects..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                leftPadding: 10
                background: Rectangle {
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusControl
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgInput
                        border.color: potionSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                }
            }

            ListView {
                id: potionCatalogList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 5
                boundsBehavior: Flickable.StopAtBounds
                model: potionRoot.filteredPotions
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    required property var modelData
                    width: potionCatalogList.width - (potionCatalogList.ScrollBar.vertical.visible ? 10 : 0)
                    height: 50
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    HoverHandler { id: pRowHov }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: pRowHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                        border.color: pRowHov.hovered ? blaze.accentBright : blaze.themeBorderSubtle
                        border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 10
                        spacing: 8

                        JeiSlot {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            highlighted: pRowHov.hovered
                            glowColor: modelData.color
                            ToolsIcon {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                kind: "potion"
                                liquidColor: modelData.color
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: modelData.name
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: {
                                    var steps = []
                                    for (var j = 0; j < modelData.recipe.length; ++j) {
                                        var ing = Potions.INGREDIENT_MAP[modelData.recipe[j]]
                                        steps.push(ing ? ing.name : modelData.recipe[j])
                                    }
                                    return steps.join(" -> ")
                                }
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Text {
                            text: modelData.instant ? "Instant" : Potions.formatDuration(modelData.baseSec)
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: potionRoot.loadPotionPreset(modelData.id)
                    }
                }
            }
        }
    }

    // =========================================================================
    // FLOATING DRAGGED ITEM GHOST (FOLLOWS CURSOR FREELY DURING DRAG-AND-DROP)
    // =========================================================================
    Item {
        visible: potionRoot.draggingItem && potionRoot.draggedIng !== null
        z: 999
        x: potionRoot.dragX - 18
        y: potionRoot.dragY - 18
        width: 36
        height: 36

        ToolsIcon {
            anchors.centerIn: parent
            width: 32
            height: 32
            scale: potionRoot.dropTargetHot ? 1.15 : 1.0
            Behavior on scale { NumberAnimation { duration: 90 } }
            kind: potionRoot.draggedIng ? potionRoot.draggedIng.id : "nether_wart"
            liquidColor: (potionRoot.draggedIng && potionRoot.draggedIng.color) ? potionRoot.draggedIng.color : "#FFFFFF"
            customTextureUrl: (potionRoot.draggedIng && potionRoot.draggedIng.textureUrl) ? potionRoot.draggedIng.textureUrl : ""
        }
    }
}
