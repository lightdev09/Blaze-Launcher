import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Plugin-ready Blaze Bar Tools Launcher: opens as an icon grid, clicking an icon opens that tool.
Item {
    id: toolsRoot
    objectName: "barToolsView"

    property string activeToolId: "" // "" = icon launcher grid; "coords" | "potions" | future plugin IDs

    // Extensible registry model (future plugins can append tool descriptors here)
    readonly property var toolRegistry: [
        {
            id: "coords",
            title: "Coords",
            subtitle: "Overworld / Nether",
            iconKind: "blaze_coords",
            tip: "Convert Overworld and Nether coordinates like a unit converter"
        },
        {
            id: "potions",
            title: "Potion Maker",
            subtitle: "Brewing Stand",
            iconKind: "blaze_potion",
            tip: "Animated Minecraft Brewing Stand with drag-and-drop & Ponder recipes"
        },
        {
            id: "anvil",
            title: "Anvil",
            subtitle: "Enchant Order",
            iconKind: "blaze_anvil",
            tip: "Find the cheapest order to enchant your gear without hitting Too Expensive"
        }
    ]

    readonly property var activeToolInfo: {
        for (var i = 0; i < toolRegistry.length; ++i) {
            if (toolRegistry[i].id === activeToolId) return toolRegistry[i]
        }
        return null
    }

    // =========================================================================
    // VIEW A: PLUGIN-READY TOOLS ICON GRID
    // =========================================================================
    ColumnLayout {
        visible: toolsRoot.activeToolId.length === 0
        anchors.fill: parent
        anchors.margins: 12
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: "TOOLS"
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
                Layout.fillWidth: true
            }

            Rectangle {
                implicitWidth: cntBadge.implicitWidth + 12
                implicitHeight: 20
                radius: blaze.themeRadiusSmall
                color: blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
                Text {
                    id: cntBadge
                    anchors.centerIn: parent
                    text: toolsRoot.toolRegistry.length + " tools"
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 9
                }
            }
        }

        GridView {
            id: toolsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            property int cols: Math.max(3, Math.floor(width / 118))
            cellWidth: Math.floor(width / cols)
            cellHeight: 114
            boundsBehavior: Flickable.StopAtBounds
            model: toolsRoot.toolRegistry
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Item {
                width: toolsGrid.cellWidth
                height: toolsGrid.cellHeight

                Rectangle {
                    id: tileFrame
                    anchors.fill: parent
                    anchors.margins: 5
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusCard

                    HoverHandler { id: tileHov }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: tileHov.hovered ? blaze.themeBgCardHover : blaze.themeBgCard
                        border.color: tileHov.hovered ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Behavior on border.color { ColorAnimation { duration: 100 } }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 46
                            Layout.preferredHeight: 46
                            radius: blaze.themeRadiusControl
                            color: tileHov.hovered ? blaze.accentTint : blaze.themeBgInput
                            border.color: tileHov.hovered ? blaze.accentBorderMuted : blaze.themeBorderSubtle
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 100 } }

                            ToolsIcon {
                                anchors.centerIn: parent
                                kind: modelData.iconKind
                                ink: tileHov.hovered ? blaze.accentSoft : blaze.themeTextPrimary
                                liquidColor: modelData.iconLiquid || "#33EBFF"
                                implicitWidth: 28
                                implicitHeight: 28
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.title
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.subtitle
                            color: blaze.themeTextMuted
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: toolsRoot.activeToolId = modelData.id
                    }

                    ToolTip.visible: tileHov.hovered
                    ToolTip.delay: 350
                    ToolTip.text: modelData.tip || modelData.title
                }
            }
        }
    }

    // =========================================================================
    // VIEW B: ACTIVE TOOL PAGE (WITH COMPACT BACK-TO-TOOLS HEADER)
    // =========================================================================
    ColumnLayout {
        visible: toolsRoot.activeToolId.length > 0
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            // Back to Tools Icon Grid button
            Rectangle {
                implicitWidth: 30
                implicitHeight: 30
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                HoverHandler { id: backHov }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: backHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                    border.color: backHov.hovered ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
                ToolsIcon {
                    anchors.centerIn: parent
                    kind: "back"
                    ink: backHov.hovered ? blaze.accentSoft : blaze.themeTextPrimary
                    implicitWidth: 16
                    implicitHeight: 16
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: toolsRoot.activeToolId = ""
                }
                ToolTip.visible: backHov.hovered
                ToolTip.delay: 250
                ToolTip.text: "All Tools"
            }

            ToolsIcon {
                visible: toolsRoot.activeToolInfo !== null
                kind: toolsRoot.activeToolInfo ? toolsRoot.activeToolInfo.iconKind : "coords"
                liquidColor: toolsRoot.activeToolInfo ? (toolsRoot.activeToolInfo.iconLiquid || "#33EBFF") : "#33EBFF"
                ink: blaze.accentSoft
                implicitWidth: 18
                implicitHeight: 18
            }

            Text {
                text: toolsRoot.activeToolInfo ? toolsRoot.activeToolInfo.title.toUpperCase() : "TOOL"
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
                Layout.fillWidth: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: blaze.themeDivider
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ToolCoordCalculator {
                visible: toolsRoot.activeToolId === "coords"
                anchors.fill: parent
            }

            ToolPotionMaker {
                visible: toolsRoot.activeToolId === "potions"
                anchors.fill: parent
            }

            ToolAnvilOptimizer {
                visible: toolsRoot.activeToolId === "anvil"
                anchors.fill: parent
            }
        }
    }
}
