import QtQuick

Item {
    id: panel
    required property string styleName
    required property var items
    readonly property bool tiles: styleName === "tiles"
    readonly property bool textOnly: styleName === "text"
    property int iconSize: blaze.pinIconSize
    property bool onLeft: blaze.pinX < 0.5
    readonly property int cell: textOnly ? 28 : iconSize + 20
    readonly property int gap: textOnly ? 0 : 5
    readonly property int inset: textOnly ? 7 : 0
    readonly property int extent: Math.max(1, items.length * (cell + gap) - gap)
    implicitWidth: tiles ? extent : 252
    implicitHeight: tiles ? cell : extent + 2 * inset

    function capacity(availableWidth, availableHeight) {
        const span = tiles ? availableWidth : availableHeight - 2 * inset
        return Math.max(1, Math.floor((span + gap) / (cell + gap)))
    }

    component Frame: Rectangle {
        id: frame
        property bool slot: false
        color: blaze.isVolcanicTheme ? blaze.themeBgFrame : Qt.alpha(blaze.themeBgWindow, .88)
        border.color: blaze.isVolcanicTheme ? "transparent" : blaze.themeBorderStrong
        radius: blaze.themeRadiusControl
        Rectangle {
            visible: blaze.isVolcanicTheme
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            color: frame.slot ? blaze.themeBgInput : blaze.themeBgCardAlt
            border.color: blaze.themeBorder
            Rectangle {
                width: parent.width
                height: 2
                y: frame.slot ? parent.height - height : 0
                color: frame.slot ? blaze.accentColor : blaze.themeBorderStrong
            }
            Rectangle {
                visible: !frame.slot
                height: parent.height
                width: 3
                x: panel.onLeft ? parent.width - width : 0
                color: blaze.accentColor
            }
        }
    }

    Frame {
        anchors.fill: parent
        visible: panel.textOnly
    }

    Repeater {
        model: panel.items
        delegate: Item {
            id: entry
            required property int index
            required property var modelData
            x: panel.tiles ? index * (panel.cell + panel.gap) : panel.inset
            y: panel.tiles ? 0 : panel.inset + index * (panel.cell + panel.gap)
            width: panel.tiles ? panel.cell : panel.width - 2 * panel.inset
            height: panel.cell

            Frame {
                visible: !panel.textOnly
                width: panel.cell
                height: panel.cell
                slot: true
                MaterialSprite {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 3
                    side: panel.iconSize
                    icon: panel.textOnly ? "" : (entry.modelData.icon || "")
                }
            }

            Frame {
                visible: !panel.tiles && !panel.textOnly
                anchors.left: parent.left
                anchors.leftMargin: panel.tiles ? 0 : panel.cell + panel.gap
                anchors.right: parent.right
                height: parent.height
            }

            Rectangle {
                id: amount
                x: panel.textOnly ? 0 : panel.cell - width - 3
                y: panel.textOnly ? (parent.height - height) / 2 : parent.height - height - 5
                width: Math.min(count.implicitWidth + 7, panel.textOnly ? parent.width * 0.48 : panel.cell - 6)
                height: panel.textOnly ? parent.height : 14
                color: panel.textOnly ? "transparent" : Qt.alpha(blaze.themeBgWindow, .92)
                radius: blaze.themeRadiusSmall
                Text {
                    id: count
                    anchors.fill: parent
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: blaze.monoFontFamily
                    font.pixelSize: panel.textOnly ? 15 : 11
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 7
                    font.bold: true
                    color: blaze.accentSoft
                    text: "×" + entry.modelData.count
                }
            }

            Text {
                visible: !panel.tiles
                anchors.left: parent.left
                anchors.leftMargin: panel.tiles ? 0 : panel.textOnly ? amount.width + 5 : panel.cell + panel.gap + 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: panel.textOnly ? Text.AlignLeft : Text.AlignHCenter
                text: entry.modelData.displayName
                textFormat: Text.PlainText
                font.family: blaze.isVolcanicTheme ? blaze.pixelFontFamily : blaze.uiFontFamily
                font.pixelSize: blaze.isVolcanicTheme ? 12 : 15
                font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                elide: Text.ElideRight
                color: blaze.themeTextPrimary
            }
        }
    }
}
