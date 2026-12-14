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
    readonly property bool flatMode: blaze.themeButtonFlat
    readonly property int btnRadius: {
        if (root.cornerRadius > 0) return root.cornerRadius
        if (blaze.isModernTheme) {
            if (root.iconOnly || root.showPlayTriangle || root.variant === "primary" || root.variant === "emerald" || root.variant === "amber") {
                return Math.round(height / 2)
            }
            return 10
        }
        return blaze.themeRadiusControl
    }
    readonly property int lipDepth: flatMode ? 0 : (root.implicitHeight >= 42 ? 4 : 3)
    property real activePressOffset: (!flatMode && isPressed) ? 2.0 : 0.0
    Behavior on activePressOffset { NumberAnimation { duration: 70; easing.type: Easing.OutQuad } }

    readonly property color faceColor: {
        if (variant === "primary")   return isPressed && flatMode ? Qt.darker(blaze.accentColor, 1.12) : (isHovered ? blaze.accentHover : blaze.accentColor)
        if (variant === "emerald")   return isPressed && flatMode ? "#188A3B" : (isHovered ? "#28BE56" : "#1FA347")
        if (variant === "amber")     return isPressed && flatMode ? "#B96E0D" : (isHovered ? "#EB9621" : "#D68213")
        if (variant === "danger")    return isPressed && flatMode ? "#A8232E" : (isHovered ? "#DF3E4B" : "#C62D39")
        if (variant === "installed") return blaze.themeSuccessBg
        if (variant === "link")      return "transparent"
        return isHovered ? blaze.themeButtonGhostHover : blaze.themeButtonGhostBg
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
        if (isLink)                  return isHovered ? blaze.accentBright : blaze.themeTextSecondary
        if (variant === "installed") return blaze.themeSuccessFg
        if (variant === "ghost")     return isHovered ? blaze.themeTextPrimary : blaze.themeButtonGhostFg
        return "#FFFFFF"
    }

    opacity: (enabledButton || variant === "installed") ? 1.0 : 0.45

    // Outer frame (2px black OreUI voxel frame in Volcanic; transparent flat/rounded container in Classic & Modern)
    Rectangle {
        id: outerFrame
        visible: !root.isLink
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.activePressOffset
        anchors.bottom: parent.bottom
        color: root.flatMode ? "transparent" : blaze.themeBgFrame
        radius: root.btnRadius

        // Bottom 3D bevel lip (Volcanic only)
        Rectangle {
            visible: !root.flatMode
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 2
            height: Math.max(1, root.lipDepth - root.activePressOffset)
            color: root.lipColor
        }

        // Main button face
        Rectangle {
            id: mainFace
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: root.flatMode ? 0 : 2
            anchors.rightMargin: root.flatMode ? 0 : 2
            anchors.topMargin: root.flatMode ? 0 : 2
            anchors.bottomMargin: root.flatMode ? 0 : (2 + Math.max(1, root.lipDepth - root.activePressOffset))
            radius: root.btnRadius
            color: root.faceColor
            border.width: root.flatMode ? (root.isSolid ? 0 : 1) : 0
            border.color: root.variant === "installed"
                          ? blaze.themeSuccessBorder
                          : (root.isHovered ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 90 } }

            // Crisp 2px top inner specular highlight strip (Volcanic only)
            Rectangle {
                visible: !root.flatMode
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 2
                color: root.topBevelColor
                Behavior on color { ColorAnimation { duration: 100 } }
            }

            // Crisp 2px left inner bevel strip (Volcanic only)
            Rectangle {
                visible: !root.flatMode
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 2
                width: 2
                color: root.sideHighlightColor
                Behavior on color { ColorAnimation { duration: 100 } }
            }

            // Crisp 2px right inner shade strip (Volcanic only)
            Rectangle {
                visible: !root.flatMode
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
        color: root.isHovered ? blaze.accentBright : blaze.themeBorderStrong
    }

    RowLayout {
        id: rowContent
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (root.isLink || root.flatMode)
            ? 0
            : ((root.activePressOffset + 2 - Math.max(1, root.lipDepth - root.activePressOffset)) * 0.5)
        spacing: root.text.length > 0 ? 9 : 0

        // Play triangle (pixelated in Volcanic; crisp vector stroke in Classic & Modern)
        Loader {
            active: root.showPlayTriangle
            visible: active
            Layout.preferredWidth: active ? 12 : 0
            Layout.preferredHeight: active ? 14 : 0
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: Component {
                Canvas {
                    width: 12
                    height: 14
                    property color triCol: root.contentFg
                    property bool volcanic: blaze.isVolcanicTheme
                    onTriColChanged: requestPaint()
                    onVolcanicChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        if (volcanic) {
                            ctx.fillStyle = triCol
                            ctx.fillRect(1, 0, 2, 14)
                            ctx.fillRect(3, 2, 2, 2)
                            ctx.fillRect(3, 10, 2, 2)
                            ctx.fillRect(5, 4, 2, 2)
                            ctx.fillRect(5, 8, 2, 2)
                            ctx.fillRect(7, 6, 2, 2)
                        } else {
                            ctx.strokeStyle = triCol
                            ctx.lineWidth = 1.8
                            ctx.lineJoin = "round"
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.moveTo(2.2, 1.8)
                            ctx.lineTo(10.5, 7.0)
                            ctx.lineTo(2.2, 12.2)
                            ctx.closePath()
                            ctx.stroke()
                        }
                    }
                }
            }
        }

        // Optional Crisp Centered Icon (pixel-block in Volcanic; smooth vector in Classic & Modern)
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
                    property bool volcanic: blaze.isVolcanicTheme
                    onKindChanged: requestPaint()
                    onFgChanged: requestPaint()
                    onVolcanicChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = fg
                        ctx.strokeStyle = fg
                        if (kind === "copy") {
                            ctx.lineWidth = volcanic ? 2 : 1.5
                            ctx.strokeRect(6, 6, 8, 8)
                            ctx.beginPath()
                            ctx.moveTo(2, 11); ctx.lineTo(2, 2); ctx.lineTo(11, 2)
                            ctx.stroke()
                        } else if (kind === "arrow_down") {
                            ctx.lineWidth = volcanic ? 2 : 1.5
                            ctx.beginPath()
                            ctx.moveTo(8, 2); ctx.lineTo(8, 13)
                            ctx.moveTo(3, 8); ctx.lineTo(8, 13); ctx.lineTo(13, 8)
                            ctx.stroke()
                        } else if (volcanic) {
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
                            } else if (kind === "reset") {
                                // Crisp voxel counter-clockwise reset arrow
                                ctx.fillRect(5, 2, 6, 2)
                                ctx.fillRect(11, 4, 2, 2)
                                ctx.fillRect(12, 6, 2, 4)
                                ctx.fillRect(11, 10, 2, 2)
                                ctx.fillRect(5, 12, 6, 2)
                                ctx.fillRect(3, 10, 2, 2)
                                ctx.fillRect(2, 5, 2, 4)
                                ctx.fillRect(2, 3, 5, 2)
                                ctx.fillRect(2, 2, 2, 4)
                            }
                        } else {
                            ctx.lineWidth = 1.6
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            if (kind === "dots") {
                                var xs = [3.5, 8.0, 12.5]
                                for (var d = 0; d < 3; ++d) {
                                    ctx.beginPath()
                                    ctx.arc(xs[d], 8.0, 1.35, 0, Math.PI * 2)
                                    ctx.fill()
                                }
                            } else if (kind === "gear") {
                                ctx.beginPath()
                                ctx.arc(8, 8, 2.5, 0, Math.PI * 2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.arc(8, 8, 5.2, 0, Math.PI * 2)
                                ctx.stroke()
                                for (var t = 0; t < 8; ++t) {
                                    var a = t * Math.PI / 4
                                    ctx.beginPath()
                                    ctx.moveTo(8 + Math.cos(a) * 5.2, 8 + Math.sin(a) * 5.2)
                                    ctx.lineTo(8 + Math.cos(a) * 6.8, 8 + Math.sin(a) * 6.8)
                                    ctx.stroke()
                                }
                            } else if (kind === "plus") {
                                ctx.beginPath()
                                ctx.moveTo(8, 3); ctx.lineTo(8, 13)
                                ctx.moveTo(3, 8); ctx.lineTo(13, 8)
                                ctx.stroke()
                            } else if (kind === "folder") {
                                ctx.beginPath()
                                ctx.moveTo(2, 4.5)
                                ctx.lineTo(6.2, 4.5)
                                ctx.lineTo(7.6, 6.0)
                                ctx.lineTo(14, 6.0)
                                ctx.lineTo(14, 12.5)
                                ctx.lineTo(2, 12.5)
                                ctx.closePath()
                                ctx.stroke()
                            } else if (kind === "close") {
                                ctx.beginPath()
                                ctx.moveTo(3.5, 3.5); ctx.lineTo(12.5, 12.5)
                                ctx.moveTo(12.5, 3.5); ctx.lineTo(3.5, 12.5)
                                ctx.stroke()
                            } else if (kind === "arrow_up") {
                                ctx.beginPath()
                                ctx.moveTo(8, 13); ctx.lineTo(8, 3)
                                ctx.moveTo(4, 7); ctx.lineTo(8, 3); ctx.lineTo(12, 7)
                                ctx.stroke()
                            } else if (kind === "arrow_left") {
                                ctx.beginPath()
                                ctx.moveTo(13, 8); ctx.lineTo(3, 8)
                                ctx.moveTo(7, 4); ctx.lineTo(3, 8); ctx.lineTo(7, 12)
                                ctx.stroke()
                            } else if (kind === "arrow_right") {
                                ctx.beginPath()
                                ctx.moveTo(3, 8); ctx.lineTo(13, 8)
                                ctx.moveTo(9, 4); ctx.lineTo(13, 8); ctx.lineTo(9, 12)
                                ctx.stroke()
                            } else if (kind === "check") {
                                ctx.beginPath()
                                ctx.moveTo(3, 8.5); ctx.lineTo(6.5, 12); ctx.lineTo(13, 4.5)
                                ctx.stroke()
                            } else if (kind === "reset") {
                                ctx.beginPath()
                                ctx.arc(8, 8, 5.0, -Math.PI * 0.72, Math.PI * 1.15)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(3.0, 3.6); ctx.lineTo(3.4, 6.8); ctx.lineTo(6.5, 6.2)
                                ctx.stroke()
                            } else if (kind === "external") {
                                ctx.beginPath()
                                ctx.moveTo(6.5, 4); ctx.lineTo(3, 4); ctx.lineTo(3, 13); ctx.lineTo(12, 13); ctx.lineTo(12, 9.5)
                                ctx.moveTo(9, 3); ctx.lineTo(13, 3); ctx.lineTo(13, 7)
                                ctx.moveTo(13, 3); ctx.lineTo(7.5, 8.5)
                                ctx.stroke()
                            }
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
            font.family: root.pixelFont ? blaze.pixelFontFamily : blaze.uiFontFamily
            font.pixelSize: root.fontSize + (blaze.isVolcanicTheme ? 0 : 1)
            font.weight: (root.pixelFont && blaze.isVolcanicTheme) ? Font.Normal : Font.DemiBold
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
