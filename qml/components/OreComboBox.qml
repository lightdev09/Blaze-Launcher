import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ComboBox {
    id: control

    // Optional stacked micro-header (e.g. "VERSION", "TARGET", "MINECRAFT VERSION")
    property string label: ""
    // Optional explicit display override (defaults to control.displayText)
    property string displayValue: ""
    // Optional minimum popup width for wide labels (e.g. modpack versions)
    property int popupMinWidth: 200
    // Optional plain-language tooltips per option index
    property var itemTooltips: []

    readonly property string activeTooltipText: (itemTooltips && currentIndex >= 0 && currentIndex < itemTooltips.length)
                                                ? String(itemTooltips[currentIndex] || "") : ""

    ToolTip {
        id: ctrlTip
        visible: control.hovered && !control.isOpen && control.activeTooltipText.length > 0
        delay: 250
        text: control.activeTooltipText
        padding: 10
        width: Math.min(360, ctrlTipMetrics.width + 24)
        TextMetrics {
            id: ctrlTipMetrics
            font.family: blaze.uiFontFamily
            font.pixelSize: 11
            text: ctrlTip.text
        }
        contentItem: Text {
            text: ctrlTip.text
            color: blaze.themeTextPrimary
            font.family: blaze.uiFontFamily
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
        background: Rectangle {
            radius: blaze.themeRadiusControl
            color: blaze.themeBgPopup
            border.color: blaze.themeBorderStrong
            border.width: 1
        }
    }

    implicitWidth: 210
    implicitHeight: label.length > 0 ? 48 : 38

    readonly property bool isHovered: control.hovered && control.enabled
    readonly property bool isOpen: control.popup.visible

    indicator: Canvas {
        id: chevronCanvas
        x: control.width - width - 14
        y: (control.height - height) / 2
        width: 12
        height: 8
        property bool openState: control.isOpen
        property color fg: control.isOpen ? blaze.accentBright : (control.isHovered ? blaze.themeTextPrimary : blaze.themeTextMuted)
        property bool volcanic: blaze.isVolcanicTheme
        onOpenStateChanged: requestPaint()
        onFgChanged: requestPaint()
        onVolcanicChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (volcanic) {
                ctx.fillStyle = fg
                // Pixel-block 2x2 chevron matching Horizon / OreUI aesthetic
                if (openState) {
                    ctx.fillRect(1, 5, 2, 2)
                    ctx.fillRect(3, 3, 2, 2)
                    ctx.fillRect(5, 1, 2, 2)
                    ctx.fillRect(7, 3, 2, 2)
                    ctx.fillRect(9, 5, 2, 2)
                } else {
                    ctx.fillRect(1, 1, 2, 2)
                    ctx.fillRect(3, 3, 2, 2)
                    ctx.fillRect(5, 5, 2, 2)
                    ctx.fillRect(7, 3, 2, 2)
                    ctx.fillRect(9, 1, 2, 2)
                }
            } else {
                ctx.strokeStyle = fg
                ctx.lineWidth = 1.7
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                if (openState) {
                    ctx.moveTo(2, 6); ctx.lineTo(6, 2); ctx.lineTo(10, 6)
                } else {
                    ctx.moveTo(2, 2); ctx.lineTo(6, 6); ctx.lineTo(10, 2)
                }
                ctx.stroke()
            }
        }
    }

    contentItem: Item {
        implicitWidth: 140
        implicitHeight: control.implicitHeight

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 14
            anchors.rightMargin: 34
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                visible: control.label.length > 0
                text: control.label
                color: control.isOpen ? blaze.accentSoft : blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
                font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                font.hintingPreference: Font.PreferFullHinting
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: control.displayValue.length > 0 ? control.displayValue : control.displayText
                color: control.enabled ? blaze.themeTextPrimary : blaze.themeTextDim
                font.family: blaze.isVolcanicTheme ? blaze.monoFontFamily : blaze.uiFontFamily
                font.pixelSize: 13
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }

    background: Rectangle {
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: control.isOpen ? blaze.themeBgCardHover : (control.isHovered ? blaze.themeBgCardAlt : blaze.themeBgInput)
            border.width: 1
            border.color: control.isOpen ? blaze.accentBright : (control.isHovered ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 110 } }
            Behavior on border.color { ColorAnimation { duration: 110 } }

            // Subtle dark recessed bottom shadow inside dropdown box (Volcanic only)
            Rectangle {
                visible: blaze.isVolcanicTheme
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 1
                height: 2
                color: "#0A0C10"
            }
        }
    }

    delegate: ItemDelegate {
        id: itemDel
        width: control.popup.width - 8
        height: 34
        highlighted: control.highlightedIndex === index

        readonly property string rowText: {
            if (typeof modelData === "string") return modelData
            if (control.textRole.length > 0 && modelData && modelData[control.textRole] !== undefined)
                return String(modelData[control.textRole])
            return String(modelData)
        }
        readonly property bool isCurrentRow: control.currentIndex === index
        readonly property string rowTooltip: (control.itemTooltips && index >= 0 && index < control.itemTooltips.length)
                                             ? String(control.itemTooltips[index] || "") : ""

        ToolTip {
            id: rowTip
            visible: itemDel.hovered && itemDel.rowTooltip.length > 0
            delay: 200
            text: itemDel.rowTooltip
            padding: 10
            width: Math.min(360, rowTipMetrics.width + 24)
            TextMetrics {
                id: rowTipMetrics
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                text: rowTip.text
            }
            contentItem: Text {
                text: rowTip.text
                color: blaze.themeTextPrimary
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }
            background: Rectangle {
                radius: blaze.themeRadiusControl
                color: blaze.themeBgPopup
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        contentItem: RowLayout {
            spacing: 8
            Item { width: 6 }
            Text {
                text: itemDel.rowText
                color: itemDel.isCurrentRow ? blaze.accentSoft : (itemDel.highlighted ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                font.family: blaze.isVolcanicTheme ? blaze.monoFontFamily : blaze.uiFontFamily
                font.pixelSize: 12
                font.weight: itemDel.isCurrentRow ? Font.Bold : Font.Medium
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        background: Rectangle {
            radius: blaze.themeRadiusSmall
            color: itemDel.highlighted
                   ? blaze.accentTint
                   : (itemDel.isCurrentRow ? blaze.accentTint : blaze.themeBgPopup)
            border.width: itemDel.highlighted ? 1 : 0
            border.color: blaze.accentBorderMuted

            Rectangle {
                visible: itemDel.isCurrentRow || itemDel.highlighted
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                color: itemDel.isCurrentRow ? blaze.accentBright : blaze.themeBorderStrong
            }
        }
    }

    popup: Popup {
        y: control.height + 2
        width: Math.max(control.width, control.popupMinWidth)
        implicitHeight: Math.min(280, contentItem.implicitHeight + 8)
        padding: 4

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                NumberAnimation { property: "y"; from: control.height - 4; to: control.height + 2; duration: 130; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            spacing: 2
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle {
                    implicitWidth: 6
                    radius: blaze.themeRadiusSmall
                    color: blaze.themeBorderStrong
                }
            }
        }

        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusControl
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: blaze.themeBgPopup
                border.width: 1
                border.color: blaze.themeBorderStrong
            }
        }
    }
}
