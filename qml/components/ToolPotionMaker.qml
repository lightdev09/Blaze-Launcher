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

    // Create Ponder-style smooth drop + brew arrow fill + liquid color transition + pulse
    SequentialAnimation {
        id: singleBrewAnim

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
                duration: 540
                easing.type: Easing.InOutQuad
            }
        }

        ScriptAction {
            script: {
                if (potionRoot.pendingBrewResult) {
                    potionRoot.displayState = Potions.cloneState(potionRoot.pendingBrewResult)
                }
            }
        }

        SequentialAnimation {
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.0; to: 1.16; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: potionRoot; property: "bottlePulse"; from: 1.16; to: 1.0; duration: 150; easing.type: Easing.OutBack }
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
        interval: 620
        onTriggered: potionRoot.runNextPonderStep()
    }

    Timer {
        id: captionFadeTimer
        interval: 1800
        onTriggered: if (!potionRoot.ponderPlaying) potionRoot.ponderCaption = ""
    }

    Timer {
        id: recipeCopyTimer
        interval: 1500
        onTriggered: potionRoot.copiedFlash = false
    }

    // Reusable JEI-styled sunken Minecraft inventory slot
    component JeiSlot: Rectangle {
        id: jslot
        property bool highlighted: false
        property color glowColor: blaze.accentBright
        color: "#0C0F16"
        radius: 2

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.leftMargin: 1
            color: "#2E3548"
            radius: 2
            Rectangle {
                anchors.fill: parent
                anchors.rightMargin: 1
                anchors.bottomMargin: 1
                color: jslot.highlighted ? blaze.accentTint : "#171B26"
                border.color: jslot.highlighted ? jslot.glowColor : "transparent"
                border.width: jslot.highlighted ? 1 : 0
            }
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

                // Animated Brewing Stand Canvas + JEI Slots
                Rectangle {
                    id: standViewport
                    Layout.fillWidth: true
                    Layout.preferredHeight: 148
                    radius: blaze.themeRadiusControl
                    color: "#0E121B"
                    border.color: blaze.themeBorderSubtle
                    border.width: 1
                    clip: true

                    // Animated Brass Stand Pipes, Blaze Fuel Bar, Rising Bubbles & Filling Arrow
                    Canvas {
                        id: standCanvas
                        anchors.fill: parent
                        property real arrowP: potionRoot.brewArrowProgress
                        property real bubP: potionRoot.bubblePhase
                        property color liqCol: potionRoot.info.color
                        property bool activeBrew: singleBrewAnim.running || potionRoot.ponderPlaying

                        onArrowPChanged: requestPaint()
                        onBubPChanged: requestPaint()
                        onLiqColChanged: requestPaint()
                        onActiveBrewChanged: requestPaint()
                        onWidthChanged: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            var cx = Math.round(width * 0.5)

                            // Subtle radial warm studio spotlight behind stand (Create Ponder feel)
                            var grad = ctx.createRadialGradient(cx, 78, 8, cx, 78, 120)
                            grad.addColorStop(0.0, activeBrew ? "rgba(255, 166, 43, 0.16)" : "rgba(92, 130, 210, 0.08)")
                            grad.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                            ctx.fillStyle = grad
                            ctx.fillRect(0, 0, width, height)

                            // Blaze Fuel Gauge Bar (left side, connecting fuel slot to stand)
                            var fuelX = 48
                            var fuelY = 44
                            ctx.fillStyle = "#181D29"
                            ctx.fillRect(fuelX, fuelY, 34, 6)
                            ctx.fillStyle = "#FFAE19"
                            ctx.fillRect(fuelX + 1, fuelY + 1, 32, 4)
                            ctx.fillStyle = "#FFE680"
                            ctx.fillRect(fuelX + 1, fuelY + 1, 32, 2)

                            // Brass Brewing Stand Pipes (authentic JEI T-branch geometry)
                            var pipeColor = activeBrew ? "#F5B841" : "#6F788F"
                            var pipeDark = "#2B3142"
                            // Central stem from ingredient slot down to center bottle
                            ctx.fillStyle = pipeDark
                            ctx.fillRect(cx - 3, 46, 6, 42)
                            ctx.fillStyle = pipeColor
                            ctx.fillRect(cx - 2, 46, 4, 42)

                            // Left & right branches to side bottle slots
                            ctx.fillStyle = pipeDark
                            ctx.fillRect(cx - 64, 64, 128, 5)
                            ctx.fillRect(cx - 64, 64, 5, 22)
                            ctx.fillRect(cx + 59, 64, 5, 22)
                            ctx.fillStyle = pipeColor
                            ctx.fillRect(cx - 63, 65, 126, 3)
                            ctx.fillRect(cx - 63, 65, 3, 20)
                            ctx.fillRect(cx + 60, 65, 3, 20)

                            // Left-Side Rising Pixel Bubbles (JEI brewing animation)
                            var bx = cx - 44
                            for (var b = 0; b < 5; ++b) {
                                var t = (bubP + b * 0.2) % 1.0
                                var by = 58 - t * 38
                                var bSize = (b % 2 === 0) ? 4 : 3
                                var bxOff = Math.round(Math.sin(t * Math.PI * 2 + b) * 4)
                                ctx.globalAlpha = Math.sin(t * Math.PI) * (activeBrew ? 0.95 : 0.45)
                                ctx.fillStyle = activeBrew ? liqCol : "#A8BDD8"
                                ctx.fillRect(Math.round(bx + bxOff), Math.round(by), bSize, bSize)
                            }
                            ctx.globalAlpha = 1.0

                            // Right-Side JEI Downward Filling Progress Arrow
                            var ax = cx + 32
                            var ay = 20
                            var ah = 36
                            // Empty arrow track
                            ctx.fillStyle = "#1E2433"
                            ctx.fillRect(ax + 3, ay, 6, ah - 8)
                            ctx.fillRect(ax, ay + ah - 10, 12, 3)
                            ctx.fillRect(ax + 2, ay + ah - 7, 8, 3)
                            ctx.fillRect(ax + 4, ay + ah - 4, 4, 3)

                            // Animated filled portion
                            var fillH = Math.round(ah * arrowP)
                            if (fillH > 0) {
                                ctx.save()
                                ctx.beginPath()
                                ctx.rect(ax, ay, 12, fillH)
                                ctx.clip()
                                ctx.fillStyle = "#FFAE19"
                                ctx.fillRect(ax + 3, ay, 6, ah - 8)
                                ctx.fillRect(ax, ay + ah - 10, 12, 3)
                                ctx.fillRect(ax + 2, ay + ah - 7, 8, 3)
                                ctx.fillRect(ax + 4, ay + ah - 4, 4, 3)
                                ctx.restore()
                            }
                        }
                    }

                    // Top-Left: Blaze Fuel Slot
                    JeiSlot {
                        x: 12
                        y: 28
                        width: 32
                        height: 32
                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "blaze_powder"
                            implicitWidth: 22
                            implicitHeight: 22
                        }
                        ToolTip.visible: fuelHov.hovered
                        ToolTip.delay: 250
                        ToolTip.text: "Blaze Powder Fuel (20 brews per powder)"
                        HoverHandler { id: fuelHov }
                    }

                    // Top-Center: Active Brewing Ingredient Slot (with Ponder drop animation!)
                    JeiSlot {
                        id: ingSlotBox
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 12
                        width: 36
                        height: 36
                        highlighted: potionRoot.activeIngredientId.length > 0
                        glowColor: "#FFAE19"

                        ToolsIcon {
                            visible: potionRoot.activeIngredientId.length > 0
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (parent.height - height) * 0.5 + potionRoot.dropOffsetY
                            kind: potionRoot.activeIngredientId.length > 0 ? potionRoot.activeIngredientId : "nether_wart"
                            implicitWidth: 24
                            implicitHeight: 24
                        }

                        Text {
                            visible: potionRoot.activeIngredientId.length === 0
                            anchors.centerIn: parent
                            text: "+"
                            color: blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 14
                        }
                    }

                    // Bottom-Left: Previous / Input Bottle Slot
                    JeiSlot {
                        x: Math.round(parent.width * 0.5) - 80
                        y: 84
                        width: 34
                        height: 34
                        opacity: 0.78
                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "potion"
                            liquidColor: potionRoot.prevBottleColor
                            bottleForm: potionRoot.prevBottleForm
                            implicitWidth: 22
                            implicitHeight: 22
                        }
                    }

                    // Bottom-Center: Main Brewed Result Bottle Slot (with smooth color & pulse!)
                    JeiSlot {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 92
                        width: 42
                        height: 42
                        highlighted: !potionRoot.info.isBase
                        glowColor: potionRoot.info.color

                        ToolsIcon {
                            anchors.centerIn: parent
                            scale: potionRoot.bottlePulse
                            kind: "potion"
                            liquidColor: potionRoot.info.color
                            bottleForm: potionRoot.displayState.form
                            implicitWidth: 28
                            implicitHeight: 28
                            Behavior on liquidColor { ColorAnimation { duration: 240 } }
                        }
                    }

                    // Bottom-Right: Echo Bottle Slot (3-bottle Brewing Stand yield)
                    JeiSlot {
                        x: Math.round(parent.width * 0.5) + 46
                        y: 84
                        width: 34
                        height: 34
                        opacity: 0.78
                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "potion"
                            liquidColor: potionRoot.info.color
                            bottleForm: potionRoot.displayState.form
                            implicitWidth: 22
                            implicitHeight: 22
                            Behavior on liquidColor { ColorAnimation { duration: 240 } }
                        }
                    }

                    // Top-Right Ponder Replay Icon Button
                    Rectangle {
                        visible: (potionRoot.brewState.steps || []).length > 0
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 8
                        width: 28
                        height: 28
                        radius: blaze.themeRadiusControl
                        color: playHov.hovered ? blaze.accentTint : "#CC141925"
                        border.color: potionRoot.ponderPlaying ? blaze.accentBright : blaze.themeBorderStrong
                        border.width: 1

                        HoverHandler { id: playHov }

                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "play"
                            ink: (potionRoot.ponderPlaying || playHov.hovered) ? blaze.accentSoft : blaze.themeTextPrimary
                            implicitWidth: 14
                            implicitHeight: 14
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
                        ToolTip.delay: 250
                        ToolTip.text: potionRoot.ponderPlaying ? "Stop step playback" : "Replay brewing animation"
                    }

                    // Floating Create-Ponder-style Step Caption Banner
                    Rectangle {
                        visible: potionRoot.ponderCaption.length > 0
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 6
                        height: 20
                        radius: 3
                        color: "#E0090D16"
                        border.color: blaze.accentBorderMuted
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 12
                            horizontalAlignment: Text.AlignHCenter
                            text: potionRoot.ponderCaption
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            elide: Text.ElideRight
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
