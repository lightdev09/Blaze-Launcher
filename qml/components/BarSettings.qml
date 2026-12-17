import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: settings
    property bool inGame: false
    readonly property bool compact: width < 360
    readonly property bool wide: width >= 600
    spacing: 12

    component Heading: Text {
        Layout.fillWidth: true
        color: blaze.themeTextPrimary
        font.family: blaze.pixelFontFamily
        font.pixelSize: settings.compact ? 11 : 13
        wrapMode: Text.WordWrap
    }
    component Stepper: GridLayout {
        id: control
        required property string label
        required property int value
        required property int minimum
        required property int maximum
        property int step: 1
        property string suffix: ""
        signal edited(int next)
        Layout.fillWidth: true
        columns: settings.wide ? 3 : 4
        columnSpacing: 6
        rowSpacing: 5
        Text {
            Layout.columnSpan: settings.wide ? 3 : 1
            Layout.fillWidth: true
            horizontalAlignment: settings.wide ? Text.AlignHCenter : Text.AlignLeft
            text: control.label
            color: blaze.themeTextPrimary
            font.family: blaze.uiFontFamily
            font.pixelSize: settings.compact ? 13 : 14
            wrapMode: Text.WordWrap
        }
        TactileButton {
            implicitWidth: 32
            implicitHeight: 32
            text: "−"
            variant: "ghost"
            enabledButton: control.value > control.minimum
            onClicked: control.edited(Math.max(control.minimum, control.value - control.step))
        }
        Text {
            Layout.preferredWidth: settings.compact ? 42 : 52
            Layout.fillWidth: settings.wide
            horizontalAlignment: Text.AlignHCenter
            text: control.value + control.suffix
            color: blaze.accentSoft
            font.family: blaze.monoFontFamily
            font.pixelSize: settings.compact ? 12 : 14
            font.bold: true
        }
        TactileButton {
            implicitWidth: 32
            implicitHeight: 32
            text: "+"
            variant: "ghost"
            enabledButton: control.value < control.maximum
            onClicked: control.edited(Math.min(control.maximum, control.value + control.step))
        }
    }

    Heading { visible: settings.inGame; text: "Blaze Bar settings" }

    Rectangle {
        Layout.fillWidth: true
        readonly property int padding: settings.compact ? 10 : 16
        implicitHeight: pins.implicitHeight + 2 * padding
        color: blaze.themeBgCard
        radius: blaze.themeRadiusCard
        border.color: blaze.themeBorder
        ColumnLayout {
            id: pins
            anchors.fill: parent
            anchors.margins: parent.padding
            spacing: settings.compact ? 8 : 12
            Heading { text: "Pinned materials" }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { key: "tiles", title: "Icons" },
                        { key: "labels", title: "Icons + names" },
                        { key: "text", title: "Text" }
                    ]
                    delegate: Rectangle {
                        id: choice
                        required property var modelData
                        readonly property bool selected: blaze.pinLayout === modelData.key
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: settings.compact ? 88 : 104
                        clip: true
                        radius: blaze.themeRadiusControl
                        color: selected ? blaze.accentTint : hover.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.width: selected ? 2 : 1
                        border.color: selected ? blaze.accentBright : blaze.themeBorderStrong
                        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: blaze.setPinDisplay(choice.modelData.key, blaze.pinLimit, blaze.pinSeconds) }

                        PinnedMaterials {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -11
                            width: tiles ? implicitWidth : textOnly ? 160 : cell + 112
                            scale: Math.max(0, Math.min(0.9, (choice.width - 16) / width, (choice.height - 42) / implicitHeight))
                            styleName: choice.modelData.key
                            readonly property string base: blaze.selectedVersion && blaze.selectedVersion !== "-"
                                ? "image://materialunit/block/" + encodeURIComponent(blaze.selectedVersion) + "/" : ""
                            items: [
                                { icon: base && base + "stone", displayName: "Stone", count: 64 },
                                { icon: base && base + "bricks", displayName: "Bricks", count: 12 },
                                { icon: base && base + "oak_log", displayName: "Oak Log", count: 21 }
                            ].slice(0, styleName === "labels" ? 2 : 3)
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 6
                            anchors.bottomMargin: 9
                            horizontalAlignment: Text.AlignHCenter
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 10
                            text: choice.width < 110 && choice.modelData.key === "labels"
                                ? "Labeled" : choice.modelData.title
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: choice.selected ? blaze.accentSoft : blaze.themeTextPrimary
                        }
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: settings.wide ? 3 : 1
                columnSpacing: 24
                rowSpacing: settings.compact ? 8 : 12
                Stepper {
                    label: "Items at a time"
                    value: blaze.pinLimit
                    minimum: 1
                    maximum: 12
                    onEdited: next => blaze.setPinDisplay(blaze.pinLayout, next, blaze.pinSeconds)
                }
                Stepper {
                    label: blaze.pinLayout === "text" ? "Icon size (icons only)" : "Icon size"
                    value: blaze.pinIconSize
                    suffix: " px"
                    minimum: 16
                    maximum: 64
                    step: 4
                    onEdited: next => blaze.pinIconSize = next
                }
                Stepper {
                    label: "Switch every"
                    value: blaze.pinSeconds
                    suffix: " s"
                    minimum: 2
                    maximum: 30
                    onEdited: next => blaze.setPinDisplay(blaze.pinLayout, blaze.pinLimit, next)
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: blaze.themeDivider }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    implicitWidth: 34
                    implicitHeight: 22
                    color: blaze.themeBgInput
                    border.color: blaze.themeBorderStrong
                    radius: blaze.themeRadiusSmall
                    Rectangle {
                        width: 7
                        height: 5
                        color: blaze.accentBright
                        x: 3 + Math.round((parent.width - width - 6) * blaze.pinX)
                        y: 3 + Math.round((parent.height - height - 6) * blaze.pinY)
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: "Position"
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                }
                Text {
                    text: "X " + Math.round(blaze.pinX * 100) + "%   Y " + Math.round(blaze.pinY * 100) + "%"
                    color: blaze.accentSoft
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                }
            }
            Text {
                Layout.fillWidth: true
                text: settings.inGame
                    ? "Drag the pinned list over Minecraft to move it. Pins behind the bar move aside until you close it."
                    : "Pin an item, then open Blaze Bar (" + blaze.blazeBarHotkey + ") in Minecraft and drag the list. Its position saves when you let go."
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }
    }

    Rectangle {
        visible: settings.inGame
        Layout.fillWidth: true
        implicitHeight: behaviour.implicitHeight + (settings.compact ? 20 : 32)
        color: blaze.themeBgCard
        radius: blaze.themeRadiusCard
        border.color: blaze.themeBorder
        ColumnLayout {
            id: behaviour
            anchors.fill: parent
            anchors.margins: settings.compact ? 10 : 16
            spacing: 12
            Stepper {
                label: "Background dim"
                value: blaze.blazeBarDimPercent
                minimum: 0
                maximum: 70
                step: 5
                suffix: "%"
                onEdited: next => blaze.setBlazeBarDimPercent(next)
            }
        }
    }
}
