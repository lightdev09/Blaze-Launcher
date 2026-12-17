import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolAnvilData.js" as Anvil

// Real Theme-Skinned Minecraft Anvil GUI + Exact Binary-Tree Enchantment Order Optimizer
Item {
    id: anvilRoot

    property string selectedItemId: "sword"
    property var selectedEnchants: ({}) // map of { enchId: level }
    property string optMode: "xp"       // "xp" (min total XP) | "levels" (min peak single step)
    property string subTab: "enchants"  // "enchants" | "steps"
    property int currentStepIdx: 0      // 0 .. plan.steps.length - 1
    property bool stepPlaying: false
    property real sacrificeDropY: 0.0
    property real outputPulse: 1.0
    property bool copiedFlash: false

    readonly property var currentItem: Anvil.getItem(selectedItemId)
    readonly property var plan: Anvil.optimizeAnvilOrder(selectedItemId, selectedEnchants, optMode)
    readonly property int stepCount: (plan && plan.steps) ? plan.steps.length : 0
    readonly property var activeStep: (stepCount > 0 && currentStepIdx >= 0 && currentStepIdx < stepCount)
                                      ? plan.steps[currentStepIdx]
                                      : null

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

    Component.onCompleted: applyPresetForItem("sword")

    function cloneMap(m) {
        var out = {}
        if (!m) return out
        for (var k in m) {
            if (m[k] > 0) out[k] = m[k]
        }
        return out
    }

    function selectItem(itemId) {
        stopPlayback()
        selectedItemId = itemId
        applyPresetForItem(itemId)
    }

    function applyPresetForItem(itemId) {
        stopPlayback()
        var it = Anvil.getItem(itemId)
        selectedEnchants = cloneMap(it.preset)
        currentStepIdx = 0
    }

    function clearEnchants() {
        stopPlayback()
        selectedEnchants = ({})
        currentStepIdx = 0
    }

    function toggleEnchant(enchId) {
        stopPlayback()
        var next = cloneMap(selectedEnchants)
        var e = Anvil.ENCHANTS[enchId]
        if (!e) return
        if (next[enchId] && next[enchId] > 0) {
            delete next[enchId]
        } else {
            // Auto-resolve conflicts by disabling conflicting enchants when selecting this one
            for (var i = 0; i < e.conflicts.length; ++i) {
                delete next[e.conflicts[i]]
            }
            next[enchId] = e.maxLevel
        }
        selectedEnchants = next
        if (currentStepIdx >= stepCount) currentStepIdx = Math.max(0, stepCount - 1)
    }

    function setEnchantLevel(enchId, lvl) {
        stopPlayback()
        var next = cloneMap(selectedEnchants)
        var e = Anvil.ENCHANTS[enchId]
        if (!e) return
        for (var i = 0; i < e.conflicts.length; ++i) {
            delete next[e.conflicts[i]]
        }
        next[enchId] = Math.max(1, Math.min(e.maxLevel, lvl))
        selectedEnchants = next
        if (currentStepIdx >= stepCount) currentStepIdx = Math.max(0, stepCount - 1)
    }

    function jumpToStep(idx, animate) {
        stopPlayback()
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

    SequentialAnimation {
        id: combineAnim
        NumberAnimation { target: anvilRoot; property: "sacrificeDropY"; from: -12; to: 0; duration: 190; easing.type: Easing.OutBounce }
        SequentialAnimation {
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.0; to: 1.18; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: anvilRoot; property: "outputPulse"; from: 1.18; to: 1.0; duration: 150; easing.type: Easing.OutBack }
        }
    }

    Timer {
        id: stepPlayTimer
        interval: 1250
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
        spacing: 9

        // =====================================================================
        // 1. REAL THEME-SKINNED MINECRAFT ANVIL GUI + STEP SCRUBBER
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: anvilCardCol.implicitHeight + 18
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: (anvilRoot.plan && anvilRoot.plan.anyTooExpensive)
                              ? blaze.themeDangerBorder
                              : blaze.themeBorder
                border.width: 1
            }

            ColumnLayout {
                id: anvilCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 7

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

                        // Vanilla Anvil Title ("Repair & Name" at x=60, y=6)
                        Text {
                            x: Math.round(60 * mcAnvil.s)
                            y: Math.round(6 * mcAnvil.s)
                            text: "Repair & Name"
                            color: blaze.themeTextSecondary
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
                                text: anvilRoot.activeStep
                                      ? ("Step " + anvilRoot.activeStep.stepNum + ": " +
                                         (anvilRoot.activeStep.resultIsItem ? ("Apply to " + anvilRoot.currentItem.name) : "Merge Books"))
                                      : (anvilRoot.currentItem.name + " (Select enchants)")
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
                                if (!anvilRoot.activeStep) return anvilRoot.currentItem.name
                                var s = anvilRoot.activeStep
                                var en = s.leftEnchs.length > 0 ? ("\n" + s.leftEnchs.join(", ")) : "\n(Unenchanted)"
                                return "Target: " + s.leftLabel + en + "\nPrior Work Penalty: +" + s.targetPenalty + " lvls"
                            }
                        }

                        // Right Sacrifice Slot (16x16 at x=76, y=47)
                        Item {
                            x: Math.round(76 * mcAnvil.s)
                            y: Math.round(47 * mcAnvil.s)
                            width: Math.round(16 * mcAnvil.s)
                            height: Math.round(16 * mcAnvil.s)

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
                            ToolTip.visible: rSlotHov.hovered && anvilRoot.activeStep !== null
                            ToolTip.delay: 160
                            ToolTip.text: {
                                if (!anvilRoot.activeStep) return ""
                                var s = anvilRoot.activeStep
                                return "Sacrifice: " + s.rightLabel + "\n" + s.rightEnchs.join(", ") +
                                       "\nEnchant Cost: +" + s.enchantCost + " | PWP: +" + s.sacrificePenalty
                            }
                        }

                        // Real Red X Error Sprite (28x21 at x=99, y=45) when step >= 40 lvls ("Too Expensive!")
                        Image {
                            visible: anvilRoot.activeStep !== null && anvilRoot.activeStep.tooExpensive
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
                                visible: anvilRoot.activeStep !== null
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
                                return "Result: " + s.resultLabel + "\n" + s.resultEnchs.join(", ") +
                                       "\nNew Prior Work Uses: " + s.resultWork
                            }
                        }

                        // Authentic Vanilla Bottom-Right Cost Line (green #80FF20 or red #FF6060)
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

                // Active Step Formula Breakdown Banner
                Rectangle {
                    visible: anvilRoot.activeStep !== null
                    Layout.fillWidth: true
                    implicitHeight: stepFormulaTxt.implicitHeight + 10
                    radius: blaze.themeRadiusControl
                    color: (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive) ? blaze.themeDangerBg : blaze.themeBgInput
                    border.color: (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive) ? blaze.themeDangerBorder : blaze.accentBorderMuted
                    border.width: 1

                    Text {
                        id: stepFormulaTxt
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        text: {
                            if (!anvilRoot.activeStep) return ""
                            var s = anvilRoot.activeStep
                            return s.leftLabel + "  +  " + s.rightLabel + "  ->  " + s.stepLevels + " lvls (" + s.stepXp + " XP)"
                        }
                        color: (anvilRoot.activeStep && anvilRoot.activeStep.tooExpensive) ? blaze.themeDangerFg : blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                    }
                }

                // Compact Summary Metrics + Mode Toggle (Min XP vs Min Peak Step)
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
                                  ? ("Total: " + anvilRoot.plan.totalLevels + " lvls (" + anvilRoot.plan.totalXp + " XP)")
                                  : "0 enchants"
                            color: blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Rectangle {
                        visible: anvilRoot.stepCount > 0
                        implicitWidth: maxLbl.implicitWidth + 10
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: anvilRoot.plan.anyTooExpensive ? blaze.themeDangerBg : blaze.themeSuccessBg
                        border.color: anvilRoot.plan.anyTooExpensive ? blaze.themeDangerBorder : blaze.themeSuccessBorder
                        border.width: 1
                        Text {
                            id: maxLbl
                            anchors.centerIn: parent
                            text: anvilRoot.plan.anyTooExpensive
                                  ? ("Peak: " + anvilRoot.plan.maxStepLevels + " (Too Exp!)")
                                  : ("Peak: " + anvilRoot.plan.maxStepLevels + " lvls")
                            color: anvilRoot.plan.anyTooExpensive ? blaze.themeDangerFg : blaze.themeSuccessFg
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Single Optimization Mode Toggle (Min Total XP vs Lowest Peak Step)
                    Rectangle {
                        implicitWidth: modeLbl.implicitWidth + 12
                        implicitHeight: 20
                        radius: blaze.themeRadiusSmall
                        color: modeHov.hovered ? blaze.accentTint : blaze.themeBgInput
                        border.color: modeHov.hovered ? blaze.accentBright : blaze.themeBorderStrong
                        border.width: 1
                        HoverHandler { id: modeHov }
                        Text {
                            id: modeLbl
                            anchors.centerIn: parent
                            text: anvilRoot.optMode === "xp" ? "Min XP" : "Min Peak"
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                anvilRoot.optMode = (anvilRoot.optMode === "xp") ? "levels" : "xp"
                                anvilRoot.currentStepIdx = 0
                            }
                        }
                        ToolTip.visible: modeHov.hovered
                        ToolTip.delay: 200
                        ToolTip.text: anvilRoot.optMode === "xp"
                                      ? "Optimizing for lowest total XP points (click for lowest peak step)"
                                      : "Optimizing for lowest single-step level cost (click for lowest total XP)"
                    }
                }

                // Interactive Step Scrubber Segments (Click any step 1..N to inspect on the Anvil!)
                RowLayout {
                    visible: anvilRoot.stepCount > 0
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: anvilRoot.plan ? anvilRoot.plan.steps : []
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
                            ToolTip.delay: 150
                            ToolTip.text: "Step " + modelData.stepNum + ": " + modelData.leftLabel + " + " + modelData.rightLabel +
                                          "\nCost: " + modelData.stepLevels + " lvls (" + modelData.stepXp + " XP)"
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
                        ToolTip.visible: pHov.hovered; ToolTip.delay: 180; ToolTip.text: "Previous combine step"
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
                        ToolTip.visible: nHov.hovered; ToolTip.delay: 180; ToolTip.text: "Next combine step"
                    }

                    Text {
                        text: anvilRoot.stepCount > 0
                              ? ("Step " + (anvilRoot.currentStepIdx + 1) + " / " + anvilRoot.stepCount)
                              : "Pick enchants"
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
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
                                blaze.copyToClipboard(Anvil.buildCopySummary(anvilRoot.selectedItemId, anvilRoot.plan))
                                anvilRoot.copiedFlash = true
                                copyTimer.restart()
                            }
                        }
                        ToolTip.visible: cpHov.hovered; ToolTip.delay: 180
                        ToolTip.text: anvilRoot.copiedFlash ? "Copied!" : "Copy combine order"
                    }

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 26
                        radius: blaze.themeRadiusControl
                        opacity: anvilRoot.stepCount > 0 ? 1.0 : 0.35
                        color: clrHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: clrHov }
                        ToolsIcon { anchors.centerIn: parent; width: 14; height: 14; kind: "reset"; ink: blaze.themeTextPrimary }
                        MouseArea {
                            anchors.fill: parent
                            enabled: anvilRoot.stepCount > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: anvilRoot.clearEnchants()
                        }
                        ToolTip.visible: clrHov.hovered; ToolTip.delay: 180; ToolTip.text: "Clear selected enchantments"
                    }
                }
            }
        }

        // =====================================================================
        // 2. SUB-VIEW SWITCHER (ENCHANTMENTS vs BINARY-TREE COMBINE STEPS)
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
                    color: anvilRoot.subTab === "enchants"
                           ? blaze.accentTint
                           : (etHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                    border.color: anvilRoot.subTab === "enchants" ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ToolsIcon { kind: "enchanted_book"; width: 14; height: 14; implicitWidth: 14; implicitHeight: 14 }
                    Text {
                        text: "Enchantments"
                        color: anvilRoot.subTab === "enchants" ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: anvilRoot.subTab = "enchants"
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
        // 3A. GEAR SELECTOR + ENCHANTMENT TOGGLES (WITH CONFLICT & SOURCE TAGS)
        // =====================================================================
        ColumnLayout {
            visible: anvilRoot.subTab === "enchants"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7

            // Horizontal Scrollable Gear Picker (Real Minecraft Textures) + Max Preset Chip
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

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
                                ToolTip.delay: 160
                                ToolTip.text: gSlot.modelData.name
                            }
                        }
                    }
                }

                // Single Max Preset Button for active gear
                Rectangle {
                    implicitWidth: maxPresetLbl.implicitWidth + 12
                    implicitHeight: 34
                    radius: blaze.themeRadiusControl
                    color: mpHov.hovered ? blaze.accentTint : blaze.themeBgInput
                    border.color: mpHov.hovered ? blaze.accentBright : blaze.themeBorderStrong
                    border.width: 1
                    HoverHandler { id: mpHov }
                    Text {
                        id: maxPresetLbl
                        anchors.centerIn: parent
                        text: "Max"
                        color: blaze.accentSoft
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: anvilRoot.applyPresetForItem(anvilRoot.selectedItemId)
                    }
                    ToolTip.visible: mpHov.hovered
                    ToolTip.delay: 180
                    ToolTip.text: "Load standard maxed preset for " + anvilRoot.currentItem.name
                }
            }

            // Enchantment List for selected gear
            ListView {
                id: enchList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 5
                boundsBehavior: Flickable.StopAtBounds
                model: anvilRoot.currentItem ? anvilRoot.currentItem.enchants : []
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    id: enchRow
                    required property var modelData
                    readonly property var eMeta: Anvil.ENCHANTS[modelData]
                    readonly property int curLvl: (anvilRoot.selectedEnchants && anvilRoot.selectedEnchants[modelData]) ? anvilRoot.selectedEnchants[modelData] : 0
                    readonly property bool isOn: curLvl > 0
                    readonly property var conflicts: Anvil.conflictsWithSelected(modelData, anvilRoot.selectedEnchants)
                    readonly property bool hasConflict: !isOn && conflicts.length > 0

                    width: enchList.width - (enchList.ScrollBar.vertical.visible ? 10 : 0)
                    height: 44
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusControl

                    HoverHandler { id: eHov }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: enchRow.isOn
                               ? blaze.accentTint
                               : (enchRow.hasConflict
                                  ? blaze.themeDangerBg
                                  : (eHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt))
                        border.color: enchRow.isOn
                                      ? blaze.accentBright
                                      : (enchRow.hasConflict
                                         ? blaze.themeDangerBorder
                                         : (eHov.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                        border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 7

                        // Selection checkbox indicator
                        Rectangle {
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            radius: 3
                            color: enchRow.isOn ? blaze.accentBright : blaze.themeBgInput
                            border.color: enchRow.isOn
                                          ? blaze.accentSoft
                                          : (enchRow.hasConflict ? blaze.themeDangerBorder : blaze.themeBorderStrong)
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: enchRow.isOn ? "✓" : (enchRow.hasConflict ? "!" : "")
                                color: enchRow.isOn ? "#0B0E14" : blaze.themeDangerFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        // Name + Conflict / Source Tag subline
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Text {
                                    text: enchRow.eMeta ? enchRow.eMeta.name : enchRow.modelData
                                    color: enchRow.hasConflict ? blaze.themeDangerFg : blaze.themeTextPrimary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    font.weight: enchRow.isOn ? Font.Bold : Font.Medium
                                    elide: Text.ElideRight
                                }

                                // Source Tag Pill: Treasure-Only vs Treasure/Librarian vs Librarian
                                Rectangle {
                                    visible: enchRow.eMeta !== undefined
                                    implicitWidth: srcLbl.implicitWidth + 8
                                    implicitHeight: 15
                                    radius: 3
                                    color: {
                                        if (!enchRow.eMeta) return blaze.themeBgInput
                                        if (enchRow.eMeta.source === "treasure_only") return "#2B1842"
                                        if (enchRow.eMeta.source === "treasure_librarian") return "#1A2B3C"
                                        return blaze.themeBgInput
                                    }
                                    border.color: {
                                        if (!enchRow.eMeta) return blaze.themeBorder
                                        if (enchRow.eMeta.source === "treasure_only") return "#9E5CFF"
                                        if (enchRow.eMeta.source === "treasure_librarian") return "#3DA5D9"
                                        return blaze.themeBorderSubtle
                                    }
                                    border.width: 1
                                    Text {
                                        id: srcLbl
                                        anchors.centerIn: parent
                                        text: {
                                            if (!enchRow.eMeta) return ""
                                            if (enchRow.eMeta.source === "treasure_only") return "TREASURE ONLY"
                                            if (enchRow.eMeta.source === "treasure_librarian") return "TREASURE / LIB"
                                            return "LIBRARIAN"
                                        }
                                        color: {
                                            if (!enchRow.eMeta) return blaze.themeTextMuted
                                            if (enchRow.eMeta.source === "treasure_only") return "#D4A8FF"
                                            if (enchRow.eMeta.source === "treasure_librarian") return "#7DD3FC"
                                            return blaze.themeTextMuted
                                        }
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 7
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            Text {
                                visible: enchRow.hasConflict || (enchRow.eMeta && enchRow.eMeta.source === "treasure_only")
                                text: {
                                    if (enchRow.hasConflict) {
                                        var cname = Anvil.ENCHANTS[enchRow.conflicts[0]] ? Anvil.ENCHANTS[enchRow.conflicts[0]].name : enchRow.conflicts[0]
                                        return "Conflicts with " + cname + " (click to swap)"
                                    }
                                    return enchRow.eMeta ? enchRow.eMeta.sourceLabel : ""
                                }
                                color: enchRow.hasConflict ? blaze.themeDangerFg : "#C49BFF"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Level Picker Pills (I..V) when active & maxLevel > 1
                        Row {
                            visible: enchRow.isOn && enchRow.eMeta && enchRow.eMeta.maxLevel > 1
                            spacing: 2
                            z: 2
                            Repeater {
                                model: enchRow.eMeta ? enchRow.eMeta.maxLevel : 0
                                delegate: Rectangle {
                                    required property int index
                                    readonly property int lvlVal: index + 1
                                    readonly property bool lvlActive: enchRow.curLvl === lvlVal
                                    width: 18
                                    height: 20
                                    radius: 3
                                    color: lvlActive ? blaze.accentBright : blaze.themeBgInput
                                    border.color: lvlActive ? blaze.accentSoft : blaze.themeBorder
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: Anvil.roman(lvlVal)
                                        color: lvlActive ? "#0B0E14" : blaze.themeTextSecondary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: anvilRoot.setEnchantLevel(enchRow.modelData, lvlVal)
                                    }
                                }
                            }
                        }

                        // Book Weight Multiplier badge when inactive
                        Text {
                            visible: !enchRow.isOn && enchRow.eMeta !== undefined
                            text: enchRow.eMeta ? ("×" + enchRow.eMeta.weight) : ""
                            color: blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.rightMargin: (enchRow.isOn && enchRow.eMeta && enchRow.eMeta.maxLevel > 1)
                                             ? (enchRow.eMeta.maxLevel * 20 + 12) : 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: anvilRoot.toggleEnchant(enchRow.modelData)
                    }

                    ToolTip.visible: eHov.hovered && enchRow.eMeta !== undefined
                    ToolTip.delay: 240
                    ToolTip.text: enchRow.eMeta
                                  ? (enchRow.eMeta.name + " (Max " + Anvil.roman(enchRow.eMeta.maxLevel) + " · Book multiplier ×" + enchRow.eMeta.weight + ")\nSource: " + enchRow.eMeta.sourceLabel)
                                  : ""
                }
            }
        }

        // =====================================================================
        // 3B. COMPLETE BINARY-TREE COMBINE STEPS LIST (CLICK TO INSPECT ON ANVIL)
        // =====================================================================
        ListView {
            visible: anvilRoot.subTab === "steps"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: anvilRoot.plan ? anvilRoot.plan.steps : []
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

                    // Step # badge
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

                    // Left Icon + "+" + Right Icon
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

                    // Step description + XP breakdown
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

                    // Level cost badge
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
}
