import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ColumnLayout {
    id: settings
    property bool inGame: false
    property bool targetMissing: false
    readonly property bool custom: !([0, 0.5, 1].includes(blaze.pinX) && [0, 1].includes(blaze.pinY))

    Popup {
        id: desktopEditor
        parent: settings.Window.window ? settings.Window.window.contentItem : null
        width: parent ? parent.width : 0
        height: parent ? parent.height : 0
        x: 0
        y: 0
        padding: 0
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        background: Rectangle { color: blaze.themeBgWindow }
        contentItem: Loader {
            active: desktopEditor.visible
            focus: true
            sourceComponent: HudEditor {
                inGame: false
                onFinished: desktopEditor.close()
            }
        }
    }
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
                Heading { text: "Position" }
                Text {
                    visible: settings.custom && !settings.compact
                    text: Math.round(blaze.pinX * 100) + "% / " + Math.round(blaze.pinY * 100) + "%"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    color: blaze.themeTextMuted
                }
                TactileButton {
                    objectName: "openHudEditor"
                    text: "Custom HUD"
                    variant: settings.custom ? "primary" : "ghost"
                    implicitHeight: 32
                    fontSize: 10
                    onClicked: {
                        if (settings.inGame) settings.targetMissing = !blaze.beginHudEditor()
                        else desktopEditor.open()
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 6
                columnSpacing: 6
                Repeater {
                    model: ["Top left", "Top center", "Top right", "Bottom left", "Bottom center", "Bottom right"]
                    delegate: Rectangle {
                        id: preset
                        required property int index
                        required property string modelData
                        readonly property real px: (index % 3) / 2
                        readonly property real py: index < 3 ? 0 : 1
                        readonly property bool selected: blaze.pinX === px && blaze.pinY === py
                        objectName: "pinPreset" + index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: settings.compact ? 54 : 40
                        radius: blaze.themeRadiusControl
                        color: selected ? blaze.accentTint : hoverPreset.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                        border.color: selected || activeFocus ? blaze.accentBright : blaze.themeBorderStrong
                        border.width: selected ? 2 : 1
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData
                        Accessible.checked: selected
                        Accessible.onPressAction: choose()
                        activeFocusOnTab: true
                        function choose() { blaze.setPinPosition(px, py) }
                        Keys.onSpacePressed: choose()
                        Keys.onReturnPressed: choose()
                        HoverHandler { id: hoverPreset; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: preset.choose() }
                        Rectangle {
                            width: 24
                            height: 16
                            x: settings.compact ? Math.round((parent.width - width) / 2) : 9
                            y: settings.compact ? 7 : 12
                            color: blaze.themeBgFrame
                            border.color: preset.selected ? blaze.accentBorderMuted : blaze.themeBorderStrong
                            Rectangle {
                                width: 6
                                height: 4
                                x: 3 + 12 * preset.px
                                y: 3 + 6 * preset.py
                                color: preset.selected ? blaze.accentBright : blaze.themeTextSecondary
                            }
                        }
                        Text {
                            x: settings.compact ? 4 : 39
                            width: parent.width - x - 4
                            y: settings.compact ? 25 : 0
                            height: parent.height - y
                            horizontalAlignment: settings.compact ? Text.AlignHCenter : Text.AlignLeft
                            verticalAlignment: Text.AlignVCenter
                            text: preset.modelData
                            font.family: blaze.uiFontFamily
                            font.pixelSize: settings.compact ? 11 : 12
                            minimumPixelSize: 9
                            fontSizeMode: Text.HorizontalFit
                            font.weight: Font.DemiBold
                            color: preset.selected ? blaze.accentSoft : blaze.themeTextPrimary
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                text: settings.targetMissing ? "Return to Minecraft and reopen Blaze Bar to edit the HUD."
                    : settings.inGame ? "Custom HUD hides the sidebar so you can drag pins anywhere in the game."
                    : "Open Custom HUD here for a preview, or from Blaze Bar to position pins over Minecraft."
                color: settings.targetMissing ? blaze.accentSoft : blaze.themeTextMuted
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
