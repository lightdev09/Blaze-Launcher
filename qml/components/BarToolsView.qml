import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Dedicated Blaze Bar Tools Workspace — each tool has its own independent non-collapsing tab.
Item {
    id: toolsRoot
    objectName: "barToolsView"

    property string activeToolTab: "coords" // "coords" | "potions"

    component ToolTabPill: Rectangle {
        id: pill
        required property string tabId
        required property string label
        required property string iconKind
        property color iconLiquid: "#33EBFF"
        readonly property bool selected: toolsRoot.activeToolTab === tabId

        implicitWidth: pillRow.implicitWidth + 18
        implicitHeight: 32
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl

        HoverHandler { id: pillHover }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: pill.selected
                   ? blaze.accentTint
                   : (pillHover.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
            border.color: pill.selected
                          ? blaze.accentBright
                          : (pillHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
            border.width: 1
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            Rectangle {
                visible: pill.selected && blaze.isVolcanicTheme
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: blaze.accentBright
            }
        }

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6

            ToolsIcon {
                kind: pill.iconKind
                ink: pill.selected ? blaze.accentSoft : blaze.themeTextSecondary
                liquidColor: pill.iconLiquid
                implicitWidth: 15
                implicitHeight: 15
            }

            Text {
                text: pill.label
                color: pill.selected ? blaze.accentSoft : (pillHover.hovered ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: toolsRoot.activeToolTab = pill.tabId
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        // Separate Tool Tabs Strip (horizontally scrollable so tabs never collapse)
        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            contentWidth: toolTabStrip.implicitWidth
            contentHeight: 34
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            RowLayout {
                id: toolTabStrip
                spacing: 6

                ToolTabPill {
                    tabId: "coords"
                    label: "Coords"
                    iconKind: "coords"
                }

                ToolTabPill {
                    tabId: "potions"
                    label: "Potion Maker"
                    iconKind: "potion"
                    iconLiquid: "#CD5CAB"
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: blaze.themeDivider
        }

        // Dedicated Active Tool Viewport (each tool opens cleanly inside full remaining height)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ToolCoordCalculator {
                visible: toolsRoot.activeToolTab === "coords"
                anchors.fill: parent
            }

            ToolPotionMaker {
                visible: toolsRoot.activeToolTab === "potions"
                anchors.fill: parent
            }
        }
    }
}
