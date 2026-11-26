import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property string text: "Play"
    // Variants: "primary" (Horizon royal indigo), "emerald", "amber", "danger", "ghost", "link"
    property string variant: "primary"
    property int fontSize: 12
    property int cornerRadius: 2
    property bool pixelFont: false
    property bool showPlayTriangle: false
    property bool enabledButton: true
    signal clicked()

    readonly property bool isLink: variant === "link"
    readonly property bool isBeveled: variant === "primary" || variant === "emerald" || variant === "amber" || variant === "danger"

    implicitWidth: isLink ? (rowContent.implicitWidth + 4) : Math.max(76, rowContent.implicitWidth + 26)
    implicitHeight: isLink ? 24 : 34

    readonly property bool isPressed: mouseArea.pressed && root.enabledButton
    readonly property bool isHovered: mouseArea.containsMouse && root.enabledButton

    readonly property color faceColor: {
        if (variant === "primary") return isHovered ? "#7857FF" : "#6642FA"
        if (variant === "emerald") return isHovered ? "#35D973" : "#25C05F"
        if (variant === "amber")   return isHovered ? "#F79B39" : "#E38222"
        if (variant === "danger")  return isHovered ? "#E84B58" : "#CF3542"
        if (variant === "link")    return "transparent"
        return isHovered ? "#1E1E2E" : "#151521"
    }

    readonly property color lipColor: {
        if (variant === "primary") return "#3A1FA8"
        if (variant === "emerald") return "#116631"
        if (variant === "amber")   return "#874308"
        if (variant === "danger")  return "#731720"
        return "#0A0A10"
    }

    readonly property color topHighlight: {
        if (variant === "primary") return "#9F87FF"
        if (variant === "emerald") return "#7CF0A6"
        if (variant === "amber")   return "#FFC98B"
        if (variant === "danger")  return "#FF919A"
        return "#2A2A40"
    }

    opacity: enabledButton ? 1.0 : 0.45

    // 3D Minecraft / OreUI bottom shadow lip
    Rectangle {
        visible: root.isBeveled
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.lipColor
    }

    // Main blocky button face
    Rectangle {
        id: face
        visible: !root.isLink
        anchors.left: parent.left
        anchors.right: parent.right
        y: (root.isBeveled && root.isPressed) ? 2 : 0
        height: root.isBeveled ? (parent.height - (root.isPressed ? 2 : 3)) : parent.height
        radius: root.cornerRadius
        color: root.faceColor
        border.width: 1
        border.color: root.isBeveled
                      ? "#26000000"
                      : (root.isHovered ? "#3E3E5C" : "#27273A")

        Behavior on y { NumberAnimation { duration: 45 } }

        // Crisp 1px top inner specular edge
        Rectangle {
            visible: root.isBeveled
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 1
            height: 1
            color: root.topHighlight
            opacity: 0.65
        }
    }

    RowLayout {
        id: rowContent
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (root.isBeveled && !root.isPressed) ? -1 : 0
        spacing: 8

        Canvas {
            visible: root.showPlayTriangle
            Layout.preferredWidth: 11
            Layout.preferredHeight: 12
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = "#FFFFFF"
                ctx.lineWidth = 1.8
                ctx.lineJoin = "miter"
                ctx.beginPath()
                ctx.moveTo(2, 1.5)
                ctx.lineTo(9.5, 6)
                ctx.lineTo(2, 10.5)
                ctx.closePath()
                ctx.stroke()
            }
        }

        Column {
            spacing: 1
            Text {
                id: labelText
                text: root.text
                color: {
                    if (root.isLink) return root.isHovered ? "#FFFFFF" : "#C5C5DC"
                    if (root.variant === "ghost") return root.isHovered ? "#FFFFFF" : "#D6D6EA"
                    return "#FFFFFF"
                }
                font.family: root.pixelFont ? blaze.pixelFontFamily : "Segoe UI"
                font.pixelSize: root.fontSize
                font.weight: root.pixelFont ? Font.Normal : Font.DemiBold
            }

            // Crisp Horizon-style dotted/solid subtle underline on action links
            Rectangle {
                visible: root.isLink
                width: labelText.implicitWidth
                height: 1
                color: root.isHovered ? "#8F75FF" : "#40405C"
            }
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
