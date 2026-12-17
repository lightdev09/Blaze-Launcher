import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolPotionsData.js" as Potions

// Animated JEI-style Brewing Stand + Create Ponder-style step-by-step Potion Maker
Item {
    id: potionRoot

    property var brewState: Potions.makeInitialState()
    property var displayState: Potions.makeInitialState() // animated state shown inside the stand
    property string activeIngredientId: ""
    property string prevBottleColor: "#385DC6"
    property string prevBottleForm: "normal"
    property string ponderCaption: ""
    property bool ponderPlaying: false
    property int ponderIndex: 0
    property var ponderFullSteps: []

    property real brewArrowProgress: 0.0
    property real bubblePhase: 0.0
    property real bottlePulse: 1.0
    property real dropOffsetY: 0.0
    property string ponderFocus: "" // "" | "ingredient" | "result"

    readonly property string mcVer: {
        var v = String((blaze.activeBarInstance && blaze.activeBarInstance.mcVersion) || blaze.selectedVersion || "")
        return v.length > 0 ? v : "default"
    }

    // Authentic Minecraft BrewingStandScreen.BUBBLELENGTHS = [29, 24, 20, 16, 11, 6, 0]
    readonly property int mcBubbleHeight: {
        var lengths = [0, 6, 11, 16, 20, 24, 29]
        var active = singleBrewAnim.running || ponderPlaying
        if (!active) return 0
        var idx = Math.floor(bubblePhase * lengths.length) % lengths.length
        return lengths[idx]
    }

    property string viewMode: "brew" // "brew" | "catalog"
    property string searchQuery: ""
    property bool copiedFlash: false

    readonly property var info: Potions.describeState(displayState)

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

    function ingredientsInGroup(groupName) {
        var out = []
        for (var i = 0; i < Potions.INGREDIENTS.length; ++i) {
            if (Potions.INGREDIENTS[i].group === groupName) {
                out.push(Potions.INGREDIENTS[i])
            }
        }
        return out
    }

    function stopPonder(snapFinal) {
        ponderTimer.stop()
        ponderPlaying = false
        ponderCaption = ""
        ponderFocus = ""
        if (snapFinal) {
            displayState = Potions.cloneState(brewState)
            var st = brewState.steps || []
            activeIngredientId = st.length > 0 ? st[st.length - 1] : ""
            updatePrevBottleFromState(brewState)
        }
    }

    function updatePrevBottleFromState(st) {
        var steps = st.steps || []
        if (steps.length <= 1) {
            prevBottleColor = "#385DC6"
            prevBottleForm = "normal"
            return
        }
        var prev = Potions.makeInitialState()
        for (var i = 0; i < steps.length - 1; ++i) {
            var n = Potions.applyIngredient(prev, steps[i])
            if (n) prev = n
        }
        var pi = Potions.describeState(prev)
        prevBottleColor = pi.color
        prevBottleForm = prev.form
    }

    function triggerSingleBrewAnimation(prevSt, nextSt, ingId, captionText) {
        var pi = Potions.describeState(prevSt)
        prevBottleColor = pi.color
        prevBottleForm = prevSt.form
        activeIngredientId = ingId
        ponderCaption = captionText || ""
        displayState = Potions.cloneState(prevSt)
        pendingBrewResult = Potions.cloneState(nextSt)
        singleBrewAnim.restart()
    }

    property var pendingBrewResult: null

    function addIngredient(ingId) {
        stopPonder(true)
        var next = Potions.applyIngredient(brewState, ingId)
        if (!next) return
        var prev = Potions.cloneState(brewState)
        brewState = next
        var ingObj = Potions.INGREDIENT_MAP[ingId]
        var nextInfo = Potions.describeState(next)
        triggerSingleBrewAnimation(prev, next, ingId,
            "Brewing " + (ingObj ? ingObj.name : ingId) + " -> " + nextInfo.title)
    }

    function jumpToStep(stepCount) {
        stopPonder(false)
        var steps = (brewState.steps || []).slice(0, Math.max(0, stepCount))
        var rebuilt = Potions.makeInitialState()
        for (var i = 0; i < steps.length; ++i) {
            var n = Potions.applyIngredient(rebuilt, steps[i])
            if (n) rebuilt = n
        }
        brewState = rebuilt
        displayState = Potions.cloneState(rebuilt)
        activeIngredientId = steps.length > 0 ? steps[steps.length - 1] : ""
        updatePrevBottleFromState(rebuilt)
        brewArrowProgress = steps.length > 0 ? 1.0 : 0.0
    }

    function resetBottle() {
        stopPonder(false)
        singleBrewAnim.stop()
        brewState = Potions.makeInitialState()
        displayState = Potions.makeInitialState()
        activeIngredientId = ""
        prevBottleColor = "#385DC6"
        prevBottleForm = "normal"
        brewArrowProgress = 0.0
        ponderCaption = ""
    }

    function startPonderPlayback() {
        var steps = (brewState.steps || []).slice()
        if (steps.length === 0) return
        singleBrewAnim.stop()
        ponderTimer.stop()
        ponderFullSteps = steps
        ponderIndex = 0
        ponderPlaying = true
        displayState = Potions.makeInitialState()
        prevBottleColor = "#385DC6"
        prevBottleForm = "normal"
        runNextPonderStep()
    }

    function runNextPonderStep() {
        if (!ponderPlaying || ponderIndex >= ponderFullSteps.length) {
            ponderPlaying = false
            ponderCaption = ""
            displayState = Potions.cloneState(brewState)
            return
        }
        var ingId = ponderFullSteps[ponderIndex]
        var cur = Potions.cloneState(displayState)
        var next = Potions.applyIngredient(cur, ingId)
        if (!next) {
            stopPonder(true)
            return
        }
        var ingObj = Potions.INGREDIENT_MAP[ingId]
        var nextInfo = Potions.describeState(next)
        var cap = "Step " + (ponderIndex + 1) + "/" + ponderFullSteps.length + ": " +
                  (ingObj ? ingObj.name : ingId) + " -> " + nextInfo.title
        triggerSingleBrewAnimation(cur, next, ingId, cap)
        ponderIndex += 1
    }

    function loadPotionPreset(potionId) {
        brewState = Potions.buildStateForPotion(potionId)
        viewMode = "brew"
        startPonderPlayback()
    }

    // Continuous subtle rising bubble animation when stand has an active brew or is animating
    NumberAnimation on bubblePhase {
        running: potionRoot.visible && (singleBrewAnim.running || potionRoot.ponderPlaying || potionRoot.activeIngredientId.length > 0)
        from: 0.0
        to: 1.0
        duration: 1400
        loops: Animation.Infinite
    }

    // Create Ponder-style smooth drop + vanilla brew arrow fill + liquid color transition + pulse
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
                duration: 220
                easing.type: Easing.OutBounce
            }
            NumberAnimation {
                target: potionRoot
                property: "brewArrowProgress"
                from: 0.0
                to: 1.0
                duration: 620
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
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.0; to: 1.18; duration: 115; easing.type: Easing.OutQuad }
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.18; to: 1.0; duration: 165; easing.type: Easing.OutBack }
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
        interval: 1800
        onTriggered: {
            if (!potionRoot.ponderPlaying) {
                potionRoot.ponderCaption = ""
                potionRoot.ponderFocus = ""
            }
        }
    }

    Timer {
        id: recipeCopyTimer
        interval: 1500
        onTriggered: potionRoot.copiedFlash = false
    }

    // Authentic Minecraft 18x18 GUI inventory slot (falls back to sunken dark bevel if no JAR is installed)
    component JeiSlot: Item {
        id: jslot
        property bool highlighted: false
        property color glowColor: blaze.accentBright

        Image {
            id: slotTex
            anchors.fill: parent
            source: "image://mcasset/gui/" + encodeURIComponent(potionRoot.mcVer) + "/slot"
            smooth: false
            mipmap: false
            fillMode: Image.Stretch
        }

        Rectangle {
            anchors.fill: parent
            visible: slotTex.status !== Image.Ready
            color: "#373737"
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 1
                anchors.leftMargin: 1
                color: "#FFFFFF"
                Rectangle {
                    anchors.fill: parent
                    anchors.rightMargin: 1
                    anchors.bottomMargin: 1
                    color: "#8B8B8B"
                }
            }
        }

        // Authentic Minecraft slot hover / Ponder selection highlight
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: jslot.highlighted
            color: "#55FFFFFF"
            border.color: jslot.glowColor
            border.width: 1
        }
    }

    component IngredientSlotTile: Rectangle {
        id: ingTile
        required property var ingData
        readonly property bool canUse: Potions.canBrewIngredient(potionRoot.brewState, ingData.id)

        Layout.fillWidth: true
        implicitHeight: 36
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl
        opacity: canUse ? 1.0 : 0.34
        Behavior on opacity { NumberAnimation { duration: 110 } }

        HoverHandler { id: ingHov }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: (ingTile.canUse && ingHov.hovered)
                   ? blaze.accentTint
                   : (ingTile.canUse ? blaze.themeBgCardAlt : blaze.themeBgInput)
            border.color: (ingTile.canUse && ingHov.hovered)
                          ? blaze.accentBright
                          : (ingTile.canUse ? blaze.themeBorderStrong : blaze.themeBorderSubtle)
            border.width: 1
            Behavior on color { ColorAnimation { duration: 90 } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 8
            spacing: 7

            JeiSlot {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                highlighted: ingTile.canUse && ingHov.hovered
                ToolsIcon {
                    anchors.centerIn: parent
                    kind: ingTile.ingData.id
                    liquidColor: ingTile.ingData.color
                    implicitWidth: 18
                    implicitHeight: 18
                }
            }

            Text {
                text: ingTile.ingData.name
                color: ingTile.canUse ? blaze.themeTextPrimary : blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                font.weight: ingTile.canUse ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: ingTile.canUse
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: potionRoot.addIngredient(ingTile.ingData.id)
        }

        ToolTip.visible: ingHov.hovered && Boolean(ingTile.ingData.hint)
        ToolTip.delay: 280
        ToolTip.text: ingTile.ingData.hint || ""
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // =====================================================================
        // 1. ANIMATED JEI BREWING STAND + CREATE PONDER STAGE
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: standCardCol.implicitHeight + 20
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: potionRoot.info.isBase ? blaze.themeBorder : potionRoot.info.color
                border.width: 1
                Behavior on border.color { ColorAnimation { duration: 220 } }
            }

            ColumnLayout {
                id: standCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                // Real Minecraft Brewing Stand GUI + Create Ponder Animated Stage
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Item {
                        id: standViewport
                        Layout.fillWidth: true
                        readonly property real guiScale: Math.min(2.0, Math.max(1.5, Math.floor((width / 176.0) * 4) / 4))
                        readonly property real guiW: Math.round(176 * guiScale)
                        readonly property real guiH: Math.round(84 * guiScale)
                        Layout.preferredHeight: guiH

                        // Centered 1:1 pixel-crisp Minecraft Brewing Stand panel (176x84 native -> 352x168 @ 2x)
                        Item {
                            id: mcGui
                            anchors.centerIn: parent
                            width: standViewport.guiW
                            height: standViewport.guiH
                            readonly property real s: standViewport.guiScale

                            // Authentic vanilla Brewing Stand GUI texture (cropped cleanly to 176x84 with beveled edges)
                            Image {
                                id: brewBgImg
                                anchors.fill: parent
                                source: "image://mcasset/gui/" + encodeURIComponent(potionRoot.mcVer) + "/brewing_bg"
                                smooth: false
                                mipmap: false
                                fillMode: Image.Stretch
                            }

                            // Fallback vanilla gray beveled panel if no Minecraft JAR is installed yet
                            Rectangle {
                                anchors.fill: parent
                                visible: brewBgImg.status !== Image.Ready
                                color: "#C6C6C6"
                                border.color: "#373737"
                                border.width: 2
                            }

                            // Authentic Minecraft container title ("Brewing Stand" centered at y=6 in #404040)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Math.round(5 * mcGui.s)
                                text: "Brewing Stand"
                                color: "#404040"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: Math.max(8, Math.round(7.5 * mcGui.s))
                            }

                            // 1. REAL Fuel Length Bar (18x4 sprite at 60, 44)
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

                            // 2. REAL Rising Bubbles Sprite (12x29 at 63, 14 — clipped bottom-up using vanilla BUBBLELENGTHS)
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
                                    color: "#80FFFFFF"
                                }
                                HoverHandler { id: fuelHov }
                                ToolTip.visible: fuelHov.hovered
                                ToolTip.delay: 180
                                ToolTip.text: "Blaze Powder (Fuel: 20 brews)"
                            }

                            // 5. Top Ingredient Input Slot (16x16 at 79, 17) with Ponder drop & callout ring
                            Item {
                                id: ingSlotHit
                                x: Math.round(79 * mcGui.s)
                                y: Math.round(17 * mcGui.s)
                                width: Math.round(16 * mcGui.s)
                                height: Math.round(16 * mcGui.s)

                                // Create Ponder pulsing callout ring when highlighting the ingredient step
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -3
                                    visible: potionRoot.ponderFocus === "ingredient"
                                    color: "transparent"
                                    border.color: "#FFB830"
                                    border.width: 2
                                    radius: 2
                                    SequentialAnimation on opacity {
                                        running: potionRoot.ponderFocus === "ingredient"
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 1.0; to: 0.35; duration: 360 }
                                        NumberAnimation { from: 0.35; to: 1.0; duration: 360 }
                                    }
                                }

                                ToolsIcon {
                                    visible: potionRoot.activeIngredientId.length > 0
                                    x: 0
                                    y: potionRoot.dropOffsetY
                                    width: parent.width
                                    height: parent.height
                                    kind: potionRoot.activeIngredientId.length > 0 ? potionRoot.activeIngredientId : "nether_wart"
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: ingSlotHov.hovered
                                    color: "#80FFFFFF"
                                }
                                HoverHandler { id: ingSlotHov }
                                ToolTip.visible: ingSlotHov.hovered
                                ToolTip.delay: 180
                                ToolTip.text: {
                                    if (potionRoot.activeIngredientId.length === 0) return "Ingredient Slot (pick an ingredient below)"
                                    var o = Potions.INGREDIENT_MAP[potionRoot.activeIngredientId]
                                    return o ? (o.name + " — " + o.hint) : potionRoot.activeIngredientId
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
                                    color: "#80FFFFFF"
                                }
                                HoverHandler { id: bLeftHov }
                                ToolTip.visible: bLeftHov.hovered
                                ToolTip.delay: 180
                                ToolTip.text: potionRoot.info.title + " (" + potionRoot.info.duration + ")"
                            }

                            // 7. Center Potion Slot (16x16 at 79, 58) with Ponder result callout ring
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
                                    color: "#80FFFFFF"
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
                                    color: "#80FFFFFF"
                                }
                                HoverHandler { id: bRightHov }
                                ToolTip.visible: bRightHov.hovered
                                ToolTip.delay: 180
                                ToolTip.text: potionRoot.info.title + " (" + potionRoot.info.duration + ")"
                            }

                            // Top-Right Create Ponder Replay Icon Button (overlaid cleanly on right margin of GUI)
                            Rectangle {
                                visible: (potionRoot.brewState.steps || []).length > 0
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: Math.round(5 * mcGui.s)
                                width: 24
                                height: 24
                                radius: 3
                                color: playHov.hovered ? "#E61B2335" : "#CC121622"
                                border.color: potionRoot.ponderPlaying ? blaze.accentBright : "#5A6278"
                                border.width: 1

                                HoverHandler { id: playHov }

                                ToolsIcon {
                                    anchors.centerIn: parent
                                    kind: "play"
                                    ink: (potionRoot.ponderPlaying || playHov.hovered) ? blaze.accentSoft : "#FFFFFF"
                                    implicitWidth: 13
                                    implicitHeight: 13
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (potionRoot.ponderPlaying) potionRoot.stopPonder(true)
                                        else potionRoot.startPonderPlayback()
                                    }
                                }

                                ToolTip.visible: playHov.hovered
                                ToolTip.delay: 200
                                ToolTip.text: potionRoot.ponderPlaying ? "Stop Ponder playback" : "Ponder step-by-step animation"
                            }
                        }
                    }

                    // Create Ponder Narration + Step Progress Bar (appears during Ponder or brewing)
                    Rectangle {
                        visible: potionRoot.ponderCaption.length > 0 || potionRoot.ponderPlaying
                        Layout.fillWidth: true
                        implicitHeight: ponderBarCol.implicitHeight + 10
                        radius: blaze.themeRadiusControl
                        color: "#E8100018"
                        border.color: potionRoot.ponderFocus === "result" ? potionRoot.info.color : "#7B3FE4"
                        border.width: 1

                        ColumnLayout {
                            id: ponderBarCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 4

                            Text {
                                text: potionRoot.ponderCaption
                                color: "#F2E9FF"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            // Create Ponder step timeline bar
                            RowLayout {
                                visible: potionRoot.ponderFullSteps.length > 1 && potionRoot.ponderPlaying
                                Layout.fillWidth: true
                                spacing: 4
                                Repeater {
                                    model: potionRoot.ponderFullSteps.length
                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        height: 3
                                        radius: 1
                                        color: "#2E2545"
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            radius: 1
                                            color: blaze.accentBright
                                            width: {
                                                if (index < potionRoot.ponderIndex - 1) return parent.width
                                                if (index === potionRoot.ponderIndex - 1) return Math.round(parent.width * potionRoot.brewArrowProgress)
                                                return 0
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Result Name + Duration + Effect Summary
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
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                // Clickable JEI Recipe Chain + Compact Copy/Reset Icons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Flickable {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        contentWidth: chainRow.implicitWidth
                        contentHeight: 28
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        RowLayout {
                            id: chainRow
                            spacing: 4

                            // Water Bottle base slot (click to reset to water)
                            JeiSlot {
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                highlighted: (potionRoot.brewState.steps || []).length === 0
                                ToolsIcon {
                                    anchors.centerIn: parent
                                    kind: "potion"
                                    liquidColor: "#385DC6"
                                    implicitWidth: 18
                                    implicitHeight: 18
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: potionRoot.resetBottle()
                                }
                                ToolTip.visible: wHov.hovered
                                ToolTip.delay: 250
                                ToolTip.text: "Water Bottle (click to reset)"
                                HoverHandler { id: wHov }
                            }

                            Repeater {
                                model: potionRoot.brewState.steps || []
                                delegate: RowLayout {
                                    spacing: 4
                                    Text {
                                        text: ">"
                                        color: blaze.themeTextDim
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                    }
                                    JeiSlot {
                                        readonly property var ingObj: Potions.INGREDIENT_MAP[modelData]
                                        Layout.preferredWidth: 26
                                        Layout.preferredHeight: 26
                                        highlighted: index === ((potionRoot.brewState.steps || []).length - 1)
                                        ToolsIcon {
                                            anchors.centerIn: parent
                                            kind: modelData
                                            implicitWidth: 18
                                            implicitHeight: 18
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: potionRoot.jumpToStep(index + 1)
                                        }
                                        ToolTip.visible: sHov.hovered
                                        ToolTip.delay: 250
                                        ToolTip.text: (ingObj ? ingObj.name : modelData) + " (click to rewind here)"
                                        HoverHandler { id: sHov }
                                    }
                                }
                            }
                        }
                    }

                    // Single Copy Recipe Icon Button
                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 28
                        radius: blaze.themeRadiusControl
                        opacity: !potionRoot.info.isBase ? 1.0 : 0.4
                        color: potionRoot.copiedFlash ? "#10281B" : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: potionRoot.copiedFlash ? "#2D8A56" : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: cpHov }
                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "copy"
                            ink: potionRoot.copiedFlash ? "#6CF5A8" : blaze.themeTextPrimary
                            implicitWidth: 15
                            implicitHeight: 15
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
                        ToolTip.delay: 250
                        ToolTip.text: potionRoot.copiedFlash ? "Copied!" : "Copy brewing recipe"
                    }

                    // Single Reset Bottle Icon Button
                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 28
                        radius: blaze.themeRadiusControl
                        opacity: (potionRoot.brewState.steps || []).length > 0 ? 1.0 : 0.4
                        color: rsHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: rsHov }
                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "reset"
                            ink: blaze.themeTextPrimary
                            implicitWidth: 15
                            implicitHeight: 15
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: (potionRoot.brewState.steps || []).length > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: potionRoot.resetBottle()
                        }
                        ToolTip.visible: rsHov.hovered
                        ToolTip.delay: 250
                        ToolTip.text: "Clear stand back to Water Bottle"
                    }
                }
            }
        }

        // =====================================================================
        // 2. MODE SWITCHER (INGREDIENTS SHELF vs ALL POTIONS CATALOG)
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
                    ToolsIcon { kind: "brewing"; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "Ingredients"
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
                    ToolsIcon { kind: "potion"; liquidColor: "#33EBFF"; implicitWidth: 14; implicitHeight: 14 }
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
        // 3A. INTERACTIVE INGREDIENT SHELF (JEI SLOTS WITH REAL PIXEL ART)
        // =====================================================================
        ScrollView {
            visible: potionRoot.viewMode === "brew"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            background: Item {}

            ColumnLayout {
                width: parent.width
                spacing: 8

                Text {
                    text: "BASE & CORRUPTION"
                    color: blaze.themeTextMuted
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 9
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 6
                    rowSpacing: 6
                    Repeater {
                        model: potionRoot.ingredientsInGroup("catalyst")
                        delegate: IngredientSlotTile { ingData: modelData }
                    }
                }

                Text {
                    text: "MODIFIERS"
                    color: blaze.themeTextMuted
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 9
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 6
                    rowSpacing: 6
                    Repeater {
                        model: potionRoot.ingredientsInGroup("modifier")
                        delegate: IngredientSlotTile { ingData: modelData }
                    }
                }

                Text {
                    text: "EFFECT INGREDIENTS"
                    color: blaze.themeTextMuted
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 9
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 6
                    rowSpacing: 6
                    Repeater {
                        model: potionRoot.ingredientsInGroup("effect")
                        delegate: IngredientSlotTile { ingData: modelData }
                    }
                }

                Item { Layout.preferredHeight: 6 }
            }
        }

        // =====================================================================
        // 3B. SEARCHABLE ALL-POTIONS CATALOG (CLICK TO PONDER-PLAY RECIPE!)
        // =====================================================================
        ColumnLayout {
            visible: potionRoot.viewMode === "catalog"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            TextField {
                id: potionSearchField
                Layout.fillWidth: true
                implicitHeight: 32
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
                                kind: "potion"
                                liquidColor: modelData.color
                                implicitWidth: 22
                                implicitHeight: 22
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
}
