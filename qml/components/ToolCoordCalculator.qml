import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Bidirectional Unit-Converter-style Coordinate Calculator (Overworld <-> Nether)
Item {
    id: coordRoot

    // Tracks which dimension the user is actively typing into ("overworld" or "nether")
    property string activeSource: "overworld"
    property bool internalSync: false
    property bool copiedFlash: false

    property int owXVal: 0
    property int owYVal: 64
    property int owZVal: 0

    property int neXVal: 0
    property int neYVal: 64
    property int neZVal: 0

    function parseCoord(text, fallback) {
        var t = String(text || "").trim()
        if (t.length === 0 || t === "-" || t === "+") return fallback
        var n = Number(t)
        return isFinite(n) ? Math.floor(n) : fallback
    }

    function updateFromOverworld() {
        if (internalSync) return
        internalSync = true
        activeSource = "overworld"
        owXVal = parseCoord(owXField.text, 0)
        owYVal = parseCoord(owYField.text, 64)
        owZVal = parseCoord(owZField.text, 0)
        neXVal = Math.floor(owXVal / 8)
        neYVal = owYVal
        neZVal = Math.floor(owZVal / 8)
        neXField.text = String(neXVal)
        neYField.text = String(neYVal)
        neZField.text = String(neZVal)
        internalSync = false
    }

    function updateFromNether() {
        if (internalSync) return
        internalSync = true
        activeSource = "nether"
        neXVal = parseCoord(neXField.text, 0)
        neYVal = parseCoord(neYField.text, 64)
        neZVal = parseCoord(neZField.text, 0)
        owXVal = neXVal * 8
        owYVal = neYVal
        owZVal = neZVal * 8
        owXField.text = String(owXVal)
        owYField.text = String(owYVal)
        owZField.text = String(owZVal)
        internalSync = false
    }

    function clearAll() {
        internalSync = true
        owXVal = 0; owYVal = 64; owZVal = 0
        neXVal = 0; neYVal = 64; neZVal = 0
        owXField.text = "0"; owYField.text = "64"; owZField.text = "0"
        neXField.text = "0"; neYField.text = "64"; neZField.text = "0"
        internalSync = false
    }

    Timer {
        id: copyTimer
        interval: 1500
        onTriggered: coordRoot.copiedFlash = false
    }

    component UnitAxisInput: ColumnLayout {
        id: uai
        property string axis: "X"
        property color axisColor: blaze.accentSoft
        property bool activeBlock: false
        property alias field: tf
        signal edited()

        Layout.fillWidth: true
        spacing: 3

        Text {
            text: uai.axis
            color: uai.axisColor
            font.family: blaze.pixelFontFamily
            font.pixelSize: 9
        }

        TextField {
            id: tf
            Layout.fillWidth: true
            implicitHeight: 42
            text: uai.axis === "Y" ? "64" : "0"
            selectByMouse: true
            color: uai.activeBlock ? blaze.themeTextPrimary : blaze.themeTextSecondary
            font.family: blaze.monoFontFamily
            font.pixelSize: 16
            font.weight: uai.activeBlock ? Font.Bold : Font.Medium
            horizontalAlignment: Text.AlignLeft
            leftPadding: 10
            rightPadding: 8
            validator: RegularExpressionValidator { regularExpression: /^-?\d{0,8}$/ }
            onTextEdited: uai.edited()
            background: Rectangle {
                radius: blaze.themeRadiusControl
                color: tf.activeFocus ? blaze.themeBgInput : blaze.themeBgCardAlt
                border.color: tf.activeFocus
                              ? blaze.accentBright
                              : (uai.activeBlock ? blaze.themeBorderStrong : blaze.themeBorderSubtle)
                border.width: tf.activeFocus ? 2 : 1
                Behavior on border.color { ColorAnimation { duration: 90 } }
            }
        }
    }

    ScrollView {
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        background: Item {}

        ColumnLayout {
            width: parent.width
            spacing: 12

            // Unified Unit Converter Panel
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: converterCol.implicitHeight + 28
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    id: converterCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 12

                    // =========================================================
                    // UNIT 1: OVERWORLD
                    // =========================================================
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            ToolsIcon { kind: "overworld"; implicitWidth: 20; implicitHeight: 20 }

                            Text {
                                text: "Overworld"
                                color: coordRoot.activeSource === "overworld" ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 12
                            }

                            Rectangle {
                                visible: coordRoot.activeSource === "overworld"
                                implicitWidth: owEditLbl.implicitWidth + 10
                                implicitHeight: 16
                                radius: blaze.themeRadiusSmall
                                color: blaze.accentTint
                                border.color: blaze.accentBorderMuted
                                border.width: 1
                                Text {
                                    id: owEditLbl
                                    anchors.centerIn: parent
                                    text: "INPUT"
                                    color: blaze.accentSoft
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 8
                                    font.weight: Font.Bold
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: "Chunk " + Math.floor(coordRoot.owXVal / 16) + ", " + Math.floor(coordRoot.owZVal / 16)
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            UnitAxisInput {
                                id: owXIn
                                axis: "X"
                                axisColor: "#FF7A85"
                                activeBlock: coordRoot.activeSource === "overworld"
                                onEdited: coordRoot.updateFromOverworld()
                            }
                            UnitAxisInput {
                                id: owYIn
                                axis: "Y"
                                axisColor: "#6CF5A8"
                                activeBlock: coordRoot.activeSource === "overworld"
                                onEdited: coordRoot.updateFromOverworld()
                            }
                            UnitAxisInput {
                                id: owZIn
                                axis: "Z"
                                axisColor: "#6CB8FF"
                                activeBlock: coordRoot.activeSource === "overworld"
                                onEdited: coordRoot.updateFromOverworld()
                            }
                        }
                    }

                    // =========================================================
                    // CONVERSION SCALE DIVIDER (8 : 1)
                    // =========================================================
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                        Rectangle {
                            implicitWidth: scaleLbl.implicitWidth + 16
                            implicitHeight: 22
                            radius: blaze.themeRadiusSmall
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorderStrong
                            border.width: 1
                            Text {
                                id: scaleLbl
                                anchors.centerIn: parent
                                text: coordRoot.activeSource === "overworld" ? "÷ 8  (Overworld -> Nether)" : "× 8  (Nether -> Overworld)"
                                color: blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }
                    }

                    // =========================================================
                    // UNIT 2: NETHER
                    // =========================================================
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            ToolsIcon { kind: "nether"; implicitWidth: 20; implicitHeight: 20 }

                            Text {
                                text: "Nether"
                                color: coordRoot.activeSource === "nether" ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 12
                            }

                            Rectangle {
                                visible: coordRoot.activeSource === "nether"
                                implicitWidth: neEditLbl.implicitWidth + 10
                                implicitHeight: 16
                                radius: blaze.themeRadiusSmall
                                color: blaze.accentTint
                                border.color: blaze.accentBorderMuted
                                border.width: 1
                                Text {
                                    id: neEditLbl
                                    anchors.centerIn: parent
                                    text: "INPUT"
                                    color: blaze.accentSoft
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 8
                                    font.weight: Font.Bold
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: "Chunk " + Math.floor(coordRoot.neXVal / 16) + ", " + Math.floor(coordRoot.neZVal / 16)
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            UnitAxisInput {
                                id: neXIn
                                axis: "X"
                                axisColor: "#FF7A85"
                                activeBlock: coordRoot.activeSource === "nether"
                                onEdited: coordRoot.updateFromNether()
                            }
                            UnitAxisInput {
                                id: neYIn
                                axis: "Y"
                                axisColor: "#6CF5A8"
                                activeBlock: coordRoot.activeSource === "nether"
                                onEdited: coordRoot.updateFromNether()
                            }
                            UnitAxisInput {
                                id: neZIn
                                axis: "Z"
                                axisColor: "#6CB8FF"
                                activeBlock: coordRoot.activeSource === "nether"
                                onEdited: coordRoot.updateFromNether()
                            }
                        }
                    }

                    // Bottom Action Strip (Copy Converted Result + Reset)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 8

                        TactileButton {
                            Layout.fillWidth: true
                            text: {
                                if (coordRoot.copiedFlash) return "Copied!"
                                return coordRoot.activeSource === "overworld"
                                       ? ("Copy Nether (" + coordRoot.neXVal + " " + coordRoot.neYVal + " " + coordRoot.neZVal + ")")
                                       : ("Copy Overworld (" + coordRoot.owXVal + " " + coordRoot.owYVal + " " + coordRoot.owZVal + ")")
                            }
                            variant: coordRoot.copiedFlash ? "emerald" : "primary"
                            fontSize: 9
                            implicitHeight: 34
                            onClicked: {
                                var txt = coordRoot.activeSource === "overworld"
                                          ? ("Nether: " + coordRoot.neXVal + " " + coordRoot.neYVal + " " + coordRoot.neZVal)
                                          : ("Overworld: " + coordRoot.owXVal + " " + coordRoot.owYVal + " " + coordRoot.owZVal)
                                blaze.copyToClipboard(txt)
                                coordRoot.copiedFlash = true
                                copyTimer.restart()
                            }
                        }

                        Rectangle {
                            implicitWidth: 34
                            implicitHeight: 34
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusControl
                            HoverHandler { id: clrHov }
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusControl
                                color: clrHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                                border.color: clrHov.hovered ? blaze.themeBorderStrong : blaze.themeBorder
                                border.width: 1
                            }
                            ToolsIcon {
                                anchors.centerIn: parent
                                kind: "reset"
                                ink: clrHov.hovered ? blaze.themeTextPrimary : blaze.themeTextSecondary
                                implicitWidth: 16
                                implicitHeight: 16
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: coordRoot.clearAll()
                            }
                            ToolTip.visible: clrHov.hovered
                            ToolTip.delay: 250
                            ToolTip.text: "Reset coordinates"
                        }
                    }
                }
            }
        }
    }

    property alias owXField: owXIn.field
    property alias owYField: owYIn.field
    property alias owZField: owZIn.field
    property alias neXField: neXIn.field
    property alias neYField: neYIn.field
    property alias neZField: neZIn.field
}
