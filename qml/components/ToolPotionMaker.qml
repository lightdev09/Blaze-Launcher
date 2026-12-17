import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ToolPotionsData.js" as Potions

Item {
    id: potionRoot

    property var brewState: Potions.makeInitialState()
    property string viewMode: "brew" // "brew" | "catalog"
    property string searchQuery: ""
    property bool copiedFlash: false

    readonly property var info: Potions.describeState(brewState)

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

    function addIngredient(ingId) {
        var next = Potions.applyIngredient(brewState, ingId)
        if (next) brewState = next
    }

    function undoLastStep() {
        var steps = (brewState.steps || [])
        if (steps.length === 0) return
        var rebuilt = Potions.makeInitialState()
        for (var i = 0; i < steps.length - 1; ++i) {
            var n = Potions.applyIngredient(rebuilt, steps[i])
            if (n) rebuilt = n
        }
        brewState = rebuilt
    }

    function resetBottle() {
        brewState = Potions.makeInitialState()
    }

    function loadPotionPreset(potionId) {
        brewState = Potions.buildStateForPotion(potionId)
        viewMode = "brew"
    }

    Timer {
        id: recipeCopyTimer
        interval: 1600
        onTriggered: potionRoot.copiedFlash = false
    }

    component IngredientTile: Rectangle {
        id: ingTile
        required property var ingData
        readonly property bool canUse: Potions.canBrewIngredient(potionRoot.brewState, ingData.id)

        Layout.fillWidth: true
        implicitHeight: 34
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl
        opacity: canUse ? 1.0 : 0.36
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
            Behavior on border.color { ColorAnimation { duration: 90 } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 6

            ToolsIcon {
                kind: "ingredient"
                liquidColor: ingTile.ingData.color
                implicitWidth: 16
                implicitHeight: 16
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
        ToolTip.delay: 300
        ToolTip.text: ingTile.ingData.hint || ""
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // 1. Live Brewed Potion Result Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: resultCol.implicitHeight + 22
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: potionRoot.info.isBase ? blaze.themeBorder : potionRoot.info.color
                border.width: 1
                Behavior on border.color { ColorAnimation { duration: 150 } }
            }

            ColumnLayout {
                id: resultCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 11
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    // Live Colored Potion Bottle Icon
                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: blaze.themeRadiusControl
                        color: blaze.themeBgInput
                        border.color: potionRoot.info.isBase ? blaze.themeBorder : potionRoot.info.color
                        border.width: 1

                        ToolsIcon {
                            anchors.centerIn: parent
                            kind: "potion"
                            liquidColor: potionRoot.info.color
                            bottleForm: potionRoot.brewState.form
                            implicitWidth: 30
                            implicitHeight: 30
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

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
                    }
                }

                // Brewing Step Trail
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: trailFlow.implicitHeight + 12
                    radius: blaze.themeRadiusSmall
                    color: blaze.themeBgInput
                    border.color: blaze.themeBorderSubtle
                    border.width: 1

                    Flow {
                        id: trailFlow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 4

                        Rectangle {
                            implicitWidth: baseStepTxt.implicitWidth + 10
                            implicitHeight: 20
                            radius: blaze.themeRadiusSmall
                            color: blaze.themeBgCard
                            border.color: blaze.themeBorder
                            border.width: 1
                            Text {
                                id: baseStepTxt
                                anchors.centerIn: parent
                                text: "Water Bottle"
                                color: blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                            }
                        }

                        Repeater {
                            model: potionRoot.brewState.steps || []
                            delegate: Row {
                                spacing: 4
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "->"
                                    color: blaze.themeTextDim
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 9
                                }
                                Rectangle {
                                    readonly property var ingObj: Potions.INGREDIENT_MAP[modelData]
                                    implicitWidth: stepTxt.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: blaze.themeRadiusSmall
                                    color: blaze.accentTint
                                    border.color: blaze.accentBorderMuted
                                    border.width: 1
                                    Text {
                                        id: stepTxt
                                        anchors.centerIn: parent
                                        text: parent.ingObj ? parent.ingObj.name : modelData
                                        color: blaze.accentSoft
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                    }
                }

                // Single Action Row (Undo, Reset, Copy Recipe)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    TactileButton {
                        text: "Undo"
                        variant: "ghost"
                        fontSize: 9
                        implicitHeight: 28
                        enabledButton: (potionRoot.brewState.steps || []).length > 0
                        onClicked: potionRoot.undoLastStep()
                    }

                    TactileButton {
                        text: "Reset"
                        variant: "ghost"
                        fontSize: 9
                        implicitHeight: 28
                        enabledButton: (potionRoot.brewState.steps || []).length > 0
                        onClicked: potionRoot.resetBottle()
                    }

                    Item { Layout.fillWidth: true }

                    TactileButton {
                        text: potionRoot.copiedFlash ? "Copied" : "Copy Recipe"
                        variant: potionRoot.copiedFlash ? "emerald" : "primary"
                        fontSize: 9
                        implicitHeight: 28
                        enabledButton: !potionRoot.info.isBase
                        onClicked: {
                            blaze.copyToClipboard(Potions.recipeTextSummary(potionRoot.brewState))
                            potionRoot.copiedFlash = true
                            recipeCopyTimer.restart()
                        }
                    }
                }
            }
        }

        // 2. Workbench Mode Toggle (Interactive Brew vs All Potions Picker)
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
                        text: "Brew Stand"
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
                HoverHandler { id: cpHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: potionRoot.viewMode === "catalog"
                           ? blaze.accentTint
                           : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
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

        // 3A. Interactive Brewing Ingredient Shelf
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
                spacing: 10

                Text {
                    text: {
                        if (potionRoot.brewState.potionId === "water")
                            return "STEP 1 — Add Nether Wart (for Awkward Potion) or Fermented Spider Eye (for Weakness)"
                        if (potionRoot.brewState.potionId === "awkward")
                            return "STEP 2 — Pick any effect ingredient to brew into Awkward Potion"
                        return "NEXT — Apply a modifier (Redstone / Glowstone / Gunpowder / Dragon's Breath) or corrupt with Fermented Spider Eye"
                    }
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                // Base Catalysts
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
                        delegate: IngredientTile { ingData: modelData }
                    }
                }

                // Modifiers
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
                        delegate: IngredientTile { ingData: modelData }
                    }
                }

                // Effect Ingredients
                Text {
                    text: "EFFECT INGREDIENTS (REQUIRES AWKWARD POTION)"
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
                        delegate: IngredientTile { ingData: modelData }
                    }
                }

                Item { Layout.preferredHeight: 6 }
            }
        }

        // 3B. Searchable All-Potions Quick Picker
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
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: blaze.themeRadiusSmall
                            color: blaze.themeBgInput
                            border.color: modelData.color
                            border.width: 1
                            ToolsIcon {
                                anchors.centerIn: parent
                                kind: "potion"
                                liquidColor: modelData.color
                                implicitWidth: 20
                                implicitHeight: 20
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
                                    return steps.join(" + ")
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
