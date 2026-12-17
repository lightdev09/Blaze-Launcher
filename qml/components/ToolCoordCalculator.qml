import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: coordRoot
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    background: Item {}

    // "ow2n" = Overworld -> Nether (/ 8), "n2ow" = Nether -> Overworld (* 8)
    property string direction: "ow2n"
    property string xText: "0"
    property string yText: "64"
    property string zText: "0"
    property bool copiedFlash: false

    function parseNum(s, fallback) {
        var t = String(s || "").trim()
        if (t.length === 0 || t === "-" || t === "+") return fallback
        var v = Number(t)
        return isFinite(v) ? v : fallback
    }

    readonly property bool isOwToNether: direction === "ow2n"
    readonly property bool hasValidInput: {
        var xs = xText.trim()
        var zs = zText.trim()
        return xs.length > 0 && zs.length > 0 && isFinite(Number(xs)) && isFinite(Number(zs))
    }

    readonly property int inX: Math.floor(parseNum(xText, 0))
    readonly property int inY: Math.floor(parseNum(yText, 64))
    readonly property int inZ: Math.floor(parseNum(zText, 0))

    readonly property int outX: isOwToNether ? Math.floor(inX / 8) : (inX * 8)
    readonly property int outY: inY
    readonly property int outZ: isOwToNether ? Math.floor(inZ / 8) : (inZ * 8)

    readonly property int outChunkX: Math.floor(outX / 16)
    readonly property int outChunkZ: Math.floor(outZ / 16)

    Timer {
        id: copyFlashTimer
        interval: 1600
        onTriggered: coordRoot.copiedFlash = false
    }

    function swapDirectionAndValues() {
        var nx = outX
        var ny = outY
        var nz = outZ
        direction = isOwToNether ? "n2ow" : "ow2n"
        xText = String(nx)
        yText = String(ny)
        zText = String(nz)
    }

    component CoordField: ColumnLayout {
        id: cf
        property string axisLabel: "X"
        property color axisColor: blaze.accentSoft
        property alias text: input.text
        property string placeholder: "0"

        Layout.fillWidth: true
        spacing: 4

        Text {
            text: cf.axisLabel
            color: cf.axisColor
            font.family: blaze.pixelFontFamily
            font.pixelSize: 10
        }

        TextField {
            id: input
            Layout.fillWidth: true
            implicitHeight: 36
            placeholderText: cf.placeholder
            placeholderTextColor: blaze.themeTextDim
            color: blaze.themeTextPrimary
            font.family: blaze.monoFontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            selectByMouse: true
            validator: RegularExpressionValidator { regularExpression: /^-?\d{0,8}(\.\d{0,2})?$/ }
            background: Rectangle {
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusControl
                    color: blaze.themeBgInput
                    border.color: input.activeFocus ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                }
            }
        }
    }

    component ResultAxisTile: Rectangle {
        id: rat
        property string axisLabel: "X"
        property int value: 0
        property color axisColor: blaze.accentSoft

        Layout.fillWidth: true
        implicitHeight: 62
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: blaze.themeBgInput
            border.color: blaze.themeBorderStrong
            border.width: 1
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 2

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: rat.axisLabel
                color: rat.axisColor
                font.family: blaze.pixelFontFamily
                font.pixelSize: 9
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: String(rat.value)
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 16
                font.weight: Font.Bold
            }
        }
    }

    ColumnLayout {
        width: coordRoot.availableWidth
        spacing: 10

        // 1. Direction Mode Selector Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: dirRow.implicitHeight + 16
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

            RowLayout {
                id: dirRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                // Overworld -> Nether tab pill
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusControl
                    HoverHandler { id: owHov }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: coordRoot.isOwToNether
                               ? blaze.accentTint
                               : (owHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: coordRoot.isOwToNether ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        ToolsIcon { kind: "overworld"; implicitWidth: 16; implicitHeight: 16 }
                        Text {
                            text: "Overworld -> Nether"
                            color: coordRoot.isOwToNether ? blaze.accentSoft : blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: coordRoot.direction = "ow2n"
                    }
                }

                // Nether -> Overworld tab pill
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    color: blaze.themeBgFrame
                    radius: blaze.themeRadiusControl
                    HoverHandler { id: neHov }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: !coordRoot.isOwToNether
                               ? blaze.accentTint
                               : (neHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: !coordRoot.isOwToNether ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        ToolsIcon { kind: "nether"; implicitWidth: 16; implicitHeight: 16 }
                        Text {
                            text: "Nether -> Overworld"
                            color: !coordRoot.isOwToNether ? blaze.accentSoft : blaze.themeTextSecondary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: coordRoot.direction = "n2ow"
                    }
                }
            }
        }

        // 2. Input Coordinates Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: inCol.implicitHeight + 24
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
                id: inCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ToolsIcon {
                        kind: coordRoot.isOwToNether ? "overworld" : "nether"
                        implicitWidth: 18
                        implicitHeight: 18
                    }
                    Text {
                        text: coordRoot.isOwToNether ? "OVERWORLD INPUT" : "NETHER INPUT"
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                        Layout.fillWidth: true
                    }

                    // Single Swap button (flips direction and promotes output -> input)
                    Rectangle {
                        implicitWidth: swapRow.implicitWidth + 14
                        implicitHeight: 26
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusControl
                        HoverHandler { id: swHov }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: swHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                            border.color: swHov.hovered ? blaze.themeBorderStrong : blaze.themeBorder
                            border.width: 1
                        }
                        RowLayout {
                            id: swRow
                            anchors.centerIn: parent
                            spacing: 5
                            ToolsIcon { kind: "swap"; implicitWidth: 14; implicitHeight: 14; ink: blaze.themeTextSecondary }
                            Text {
                                text: "Swap"
                                color: blaze.themeTextSecondary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 9
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: coordRoot.swapDirectionAndValues()
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    CoordField {
                        axisLabel: "X"
                        axisColor: "#FF7A85"
                        text: coordRoot.xText
                        onTextChanged: coordRoot.xText = text
                    }
                    CoordField {
                        axisLabel: "Y (Height)"
                        axisColor: "#6CF5A8"
                        text: coordRoot.yText
                        placeholder: "64"
                        onTextChanged: coordRoot.yText = text
                    }
                    CoordField {
                        axisLabel: "Z"
                        axisColor: "#6CB8FF"
                        text: coordRoot.zText
                        onTextChanged: coordRoot.zText = text
                    }
                }
            }
        }

        // 3. Transformed Output Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: outCol.implicitHeight + 24
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: coordRoot.isOwToNether ? "#7B3FD1" : "#2D8A56"
                border.width: 1
            }

            ColumnLayout {
                id: outCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ToolsIcon {
                        kind: coordRoot.isOwToNether ? "nether" : "overworld"
                        implicitWidth: 18
                        implicitHeight: 18
                    }
                    Text {
                        text: coordRoot.isOwToNether ? "NETHER PORTAL TARGET" : "OVERWORLD PORTAL TARGET"
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                        Layout.fillWidth: true
                    }
                    Text {
                        text: coordRoot.isOwToNether ? "X/8, Z/8" : "X*8, Z*8"
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 10
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ResultAxisTile { axisLabel: "X"; value: coordRoot.outX; axisColor: "#FF7A85" }
                    ResultAxisTile { axisLabel: "Y"; value: coordRoot.outY; axisColor: "#6CF5A8" }
                    ResultAxisTile { axisLabel: "Z"; value: coordRoot.outZ; axisColor: "#6CB8FF" }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: blaze.themeRadiusSmall
                    color: blaze.themeBgInput
                    border.color: blaze.themeBorderSubtle
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            text: "Chunk: " + coordRoot.outChunkX + ", " + coordRoot.outChunkZ
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "Y stays identical (0-127 in Nether)"
                            color: blaze.themeTextDim
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 10
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TactileButton {
                        Layout.fillWidth: true
                        text: coordRoot.copiedFlash ? "Copied Coordinates" : "Copy Coordinates"
                        variant: coordRoot.copiedFlash ? "emerald" : "primary"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: {
                            var dimName = coordRoot.isOwToNether ? "Nether" : "Overworld"
                            blaze.copyToClipboard(dimName + ": " + coordRoot.outX + " " + coordRoot.outY + " " + coordRoot.outZ)
                            coordRoot.copiedFlash = true
                            copyFlashTimer.restart()
                        }
                    }

                    TactileButton {
                        text: "Clear"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: {
                            coordRoot.xText = "0"
                            coordRoot.yText = "64"
                            coordRoot.zText = "0"
                        }
                    }
                }
            }
        }

        Item { Layout.preferredHeight: 6 }
    }
}
