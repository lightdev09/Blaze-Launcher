import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property string text: "Play"
    // Variants: "primary" (Blaze Molten Ember), "emerald" (Launch/Online), "amber", "danger", "ghost", "installed", "link"
    property string variant: "primary"
    property int fontSize: 12
    property int cornerRadius: 0
    property bool pixelFont: true
    property bool showPlayTriangle: false
    // Optional iconKind: "", "gear", "dots", "plus", "folder", "close", "arrow_up", "arrow_left", "arrow_right", "check", "external"
    property string iconKind: ""
    property bool enabledButton: true
    signal clicked()

    readonly property bool isLink: variant === "link"
    readonly property bool isSolid: variant === "primary" || variant === "emerald" || variant === "amber" || variant === "danger"
    readonly property bool iconOnly: text.length === 0 && (showPlayTriangle || iconKind.length > 0)

    implicitWidth: isLink
                   ? (rowContent.implicitWidth + 10)
                   : (iconOnly ? implicitHeight : Math.max(82, rowContent.implicitWidth + 32))
    implicitHeight: isLink ? 26 : 38

    readonly property bool isPressed: mouseArea.pressed && root.enabledButton
    readonly property bool isHovered: mouseArea.containsMouse && root.enabledButton
    readonly property int lipDepth: root.implicitHeight >= 42 ? 4 : 3
    property real activePressOffset: isPressed ? 2.0 : 0.0
    Behavior on activePressOffset { NumberAnimation { duration: 70; easing.type: Easing.OutQuad } }

    readonly property color faceColor: {
        if (variant === "primary")   return isHovered ? blaze.accentHover : blaze.accentColor
        if (variant === "emerald")   return isHovered ? "#28BE56" : "#1FA347"
        if (variant === "amber")     return isHovered ? "#EB9621" : "#D68213"
        if (variant === "danger")    return isHovered ? "#DF3E4B" : "#C62D39"
        if (variant === "installed") return "#13291B"
        if (variant === "link")      return "transparent"
        return isHovered ? "#242937" : "#1A1E28"
    }

    readonly property color topBevelColor: {
        if (variant === "primary")   return isHovered ? Qt.lighter(blaze.accentSoft, 1.08) : blaze.accentSoft
        if (variant === "emerald")   return isHovered ? "#7EF2A0" : "#5CE083"
        if (variant === "amber")     return "#FFCA70"
        if (variant === "danger")    return "#FF828C"
        if (variant === "installed") return "#286640"
        return isHovered ? "#3D455C" : "#2D3345"
    }

    readonly property color sideHighlightColor: {
        if (variant === "primary")   return "#44FFFFFF"
        if (variant === "emerald")   return "#3AFFFFFF"
        if (variant === "amber")     return "#38FFFFFF"
        if (variant === "danger")    return "#38FFFFFF"
        if (variant === "installed") return "#214F33"
        return isHovered ? "#32394D" : "#252A3A"
    }

    readonly property color lipColor: {
        if (variant === "primary")   return blaze.accentLip
        if (variant === "emerald")   return "#0E5C26"
        if (variant === "amber")     return "#784405"
        if (variant === "danger")    return "#6E131B"
        if (variant === "installed") return "#0A170F"
        return "#0B0D12"
    }

    readonly property color contentFg: {
        if (isLink)                  return isHovered ? blaze.accentBright : "#B8BFCE"
        if (variant === "installed") return "#68E89A"
        if (variant === "ghost")     return isHovered ? "#FFFFFF" : "#E4E7F0"
        return "#FFFFFF"
    }

    opacity: (enabledButton || variant === "installed") ? 1.0 : 0.45

    // Outer 2px solid black OreUI / Horizon voxel frame
    Rectangle {
        id: outerFrame
        visible: !root.isLink
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.activePressOffset
        anchors.bottom: parent.bottom
        color: "#050608"

        // Bottom 3D bevel lip (depresses when clicked)
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 2
            height: Math.max(1, root.lipDepth - root.activePressOffset)
            color: root.lipColor
        }

        // Main flat in-game button face (content centers directly inside this face!)
        Rectangle {
            id: mainFace
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            anchors.topMargin: 2
            anchors.bottomMargin: 2 + Math.max(1, root.lipDepth - root.activePressOffset)
            color: root.faceColor
            Behavior on color { ColorAnimation { duration: 90 } }

            // Crisp 2px top inner specular highlight strip
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 2
                color: root.topBevelColor
                Behavior on color { ColorAnimation { duration: 100 } }
            }

            // Crisp 2px left inner bevel strip
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 2
                width: 2
                color: root.sideHighlightColor
                Behavior on color { ColorAnimation { duration: 100 } }
            }

            // Crisp 2px right inner shade strip
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 2
                width: 2
                color: "#26000000"
            }
        }
    }

    // Link underline on hover
    Rectangle {
        visible: root.isLink
        anchors.left: rowContent.left
        anchors.right: rowContent.right
        anchors.bottom: rowContent.bottom
        anchors.bottomMargin: -2
        height: 1
        color: root.isHovered ? "#FF9838" : "#50576B"
    }

    RowLayout {
        id: rowContent
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.isLink
            ? 0
            : ((root.activePressOffset + 2 - Math.max(1, root.lipDepth - root.activePressOffset)) * 0.5)
        spacing: root.text.length > 0 ? 9 : 0

        // Authentic symmetric pixelated hollow |> Play triangle (lazy-loaded only when needed)
        Loader {
            active: root.showPlayTriangle
            visible: active
            Layout.preferredWidth: active ? 10 : 0
            Layout.preferredHeight: active ? 14 : 0
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: Component {
                Canvas {
                    width: 10
                    height: 14
                    property color triCol: root.contentFg
                    onTriColChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = triCol
                        ctx.fillRect(1, 0, 2, 14)
                        ctx.fillRect(3, 2, 2, 2)
                        ctx.fillRect(3, 10, 2, 2)
                        ctx.fillRect(5, 4, 2, 2)
                        ctx.fillRect(5, 8, 2, 2)
                        ctx.fillRect(7, 6, 2, 2)
                    }
                }
            }
        }

        // Optional Crisp Centered Icon (lazy-loaded only when iconKind is set)
        Loader {
            active: root.iconKind.length > 0
            visible: active
            Layout.preferredWidth: active ? 16 : 0
            Layout.preferredHeight: active ? 16 : 0
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: Component {
                Canvas {
                    width: 16
                    height: 16
                    property string kind: root.iconKind
                    property color fg: root.contentFg
                    onKindChanged: requestPaint()
                    onFgChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = fg
                        ctx.strokeStyle = fg
                        ctx.lineWidth = 1.6
                        if (kind === "dots") {
                            ctx.fillRect(2, 6.5, 3, 3)
                            ctx.fillRect(6.5, 6.5, 3, 3)
                            ctx.fillRect(11, 6.5, 3, 3)
                        } else if (kind === "gear") {
                            ctx.fillRect(6, 1, 4, 2)
                            ctx.fillRect(6, 13, 4, 2)
                            ctx.fillRect(1, 6, 2, 4)
                            ctx.fillRect(13, 6, 2, 4)
                            ctx.fillRect(3, 3, 2, 2)
                            ctx.fillRect(11, 3, 2, 2)
                            ctx.fillRect(3, 11, 2, 2)
                            ctx.fillRect(11, 11, 2, 2)
                            ctx.strokeRect(4.5, 4.5, 7, 7)
                        } else if (kind === "plus") {
                            ctx.fillRect(7, 2, 2, 12)
                            ctx.fillRect(2, 7, 12, 2)
                        } else if (kind === "folder") {
                            ctx.strokeRect(2, 4.5, 12, 8.5)
                            ctx.fillRect(2, 3, 5, 2)
                        } else if (kind === "close") {
                            ctx.fillRect(3, 3, 2, 2);   ctx.fillRect(11, 3, 2, 2)
                            ctx.fillRect(5, 5, 2, 2);   ctx.fillRect(9, 5, 2, 2)
                            ctx.fillRect(7, 7, 2, 2)
                            ctx.fillRect(5, 9, 2, 2);   ctx.fillRect(9, 9, 2, 2)
                            ctx.fillRect(3, 11, 2, 2);  ctx.fillRect(11, 11, 2, 2)
                        } else if (kind === "arrow_up") {
                            ctx.fillRect(7, 2, 2, 12)
                            ctx.fillRect(5, 4, 2, 2);   ctx.fillRect(9, 4, 2, 2)
                            ctx.fillRect(3, 6, 2, 2);   ctx.fillRect(11, 6, 2, 2)
                        } else if (kind === "arrow_left") {
                            ctx.fillRect(2, 7, 12, 2)
                            ctx.fillRect(4, 5, 2, 2);   ctx.fillRect(4, 9, 2, 2)
                            ctx.fillRect(6, 3, 2, 2);   ctx.fillRect(6, 11, 2, 2)
                        } else if (kind === "arrow_right") {
                            ctx.fillRect(2, 7, 12, 2)
                            ctx.fillRect(10, 5, 2, 2);  ctx.fillRect(10, 9, 2, 2)
                            ctx.fillRect(8, 3, 2, 2);   ctx.fillRect(8, 11, 2, 2)
                        } else if (kind === "check") {
                            ctx.fillRect(3, 8, 2, 2)
                            ctx.fillRect(5, 10, 2, 2)
                            ctx.fillRect(7, 8, 2, 2)
                            ctx.fillRect(9, 6, 2, 2)
                            ctx.fillRect(11, 4, 2, 2)
                        } else if (kind === "external") {
                            ctx.fillRect(2, 5, 2, 9)
                            ctx.fillRect(2, 12, 9, 2)
                            ctx.fillRect(9, 10, 2, 4)
                            ctx.fillRect(2, 5, 4, 2)
                            ctx.fillRect(8, 2, 6, 2)
                            ctx.fillRect(12, 2, 2, 6)
                            ctx.fillRect(10, 4, 2, 2)
                            ctx.fillRect(8, 6, 2, 2)
                            ctx.fillRect(6, 8, 2, 2)
                        }
                    }
                }
            }
        }

        Text {
            id: labelText
            visible: root.text.length > 0
            text: root.text
            color: root.contentFg
            font.family: root.pixelFont ? blaze.pixelFontFamily : "Segoe UI"
            font.pixelSize: root.fontSize
            font.weight: root.pixelFont ? Font.Normal : Font.DemiBold
            font.hintingPreference: Font.PreferFullHinting
            Layout.alignment: Qt.AlignVCenter
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.enabledButton ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.enabledButton) root.clicked()
    }
}
