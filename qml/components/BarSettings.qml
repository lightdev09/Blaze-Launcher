import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: settings
    property bool inGame: false
    spacing: 12

    component Heading: Text {
        Layout.fillWidth: true
        color: blaze.themeTextPrimary
        font.family: blaze.pixelFontFamily
        font.pixelSize: 13
    }
    component Stepper: RowLayout {
        id: control
        required property string label
        required property int value
        required property int minimum
        required property int maximum
        property int step: 1
        property string suffix: ""
        signal edited(int next)
        Layout.fillWidth: true
        spacing: 6
        Text {
            Layout.fillWidth: true
            text: control.label
            color: blaze.themeTextPrimary
            font.family: blaze.uiFontFamily
            font.pixelSize: 14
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
            Layout.preferredWidth: 44
            horizontalAlignment: Text.AlignHCenter
            text: control.value + control.suffix
            color: blaze.accentSoft
            font.family: blaze.monoFontFamily
            font.pixelSize: 14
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
        implicitHeight: pins.implicitHeight + 32
        color: blaze.themeBgCard
        radius: blaze.themeRadiusCard
        border.color: blaze.themeBorder
        ColumnLayout {
            id: pins
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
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
                        implicitHeight: 104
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
                            width: tiles ? implicitWidth : 160
                            scale: Math.max(0, Math.min(0.9, (choice.width - 16) / width, 62 / implicitHeight))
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
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 10
                            text: choice.modelData.title
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: choice.selected ? blaze.accentSoft : blaze.themeTextPrimary
                        }
                    }
                }
            }
            Stepper {
                label: "Items at a time"
                value: blaze.pinLimit
                minimum: 1
                maximum: 12
                onEdited: next => blaze.setPinDisplay(blaze.pinLayout, next, blaze.pinSeconds)
            }
            Stepper {
                label: "Switch every"
                value: blaze.pinSeconds
                suffix: " s"
                minimum: 2
                maximum: 30
                onEdited: next => blaze.setPinDisplay(blaze.pinLayout, blaze.pinLimit, next)
            }
            Text {
                Layout.fillWidth: true
                text: "Extra pins rotate in groups. Smaller game windows may show fewer items."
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
        implicitHeight: behaviour.implicitHeight + 32
        color: blaze.themeBgCard
        radius: blaze.themeRadiusCard
        border.color: blaze.themeBorder
        ColumnLayout {
            id: behaviour
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Heading { text: "Dock side" }
                Repeater {
                    model: ["left", "right"]
                    delegate: TactileButton {
                        implicitHeight: 32
                        fontSize: 10
                        text: modelData === "left" ? "Left" : "Right"
                        variant: blaze.blazeBarEdge === modelData ? "primary" : "ghost"
                        onClicked: blaze.setBlazeBarEdge(modelData)
                    }
                }
            }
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
