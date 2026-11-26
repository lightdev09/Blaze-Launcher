import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property string text: "Play"
    // Variants: "primary" (Blaze Molten Ember), "emerald" (Launch/Online), "amber", "danger", "ghost", "link"
    property string variant: "primary"
    property int fontSize: 13
    property int cornerRadius: 8
    property bool pixelFont: false
    property bool showPlayTriangle: false
    property bool enabledButton: true
    signal clicked()

    readonly property bool isLink: variant === "link"
    readonly property bool isSolid: variant === "primary" || variant === "emerald" || variant === "amber" || variant === "danger"

    implicitWidth: isLink ? (rowContent.implicitWidth + 8) : Math.max(78, rowContent.implicitWidth + 28)
    implicitHeight: isLink ? 26 : 36

    readonly property bool isPressed: mouseArea.pressed && root.enabledButton
    readonly property bool isHovered: mouseArea.containsMouse && root.enabledButton

    readonly property color topGrad: {
        if (variant === "primary") return isHovered ? "#FFA042" : "#FF8A24"
        if (variant === "emerald") return isHovered ? "#2AE86E" : "#1CD760"
        if (variant === "amber")   return isHovered ? "#FFB84D" : "#F59E22"
        if (variant === "danger")  return isHovered ? "#F25764" : "#DC3E4B"
        if (variant === "link")    return "transparent"
        return isHovered ? "#242833" : "#1A1D25"
    }

    readonly property color botGrad: {
        if (variant === "primary") return isHovered ? "#F56E18" : "#E55A10"
        if (variant === "emerald") return isHovered ? "#19C455" : "#14B24B"
        if (variant === "amber")   return isHovered ? "#E08016" : "#CC6E0E"
        if (variant === "danger")  return isHovered ? "#CC2E3B" : "#B82430"
        if (variant === "link")    return "transparent"
        return isHovered ? "#20242E" : "#171920"
    }

    readonly property color borderCol: {
        if (variant === "primary") return isHovered ? "#FFC182" : "#FF9F4A"
        if (variant === "emerald") return isHovered ? "#78F7A4" : "#44E87E"
        if (variant === "amber")   return "#FFC875"
        if (variant === "danger")  return "#FF858F"
        if (variant === "link")    return "transparent"
        return isHovered ? "#383E4F" : "#272B36"
    }

    opacity: enabledButton ? 1.0 : 0.45
    scale: isPressed ? 0.975 : 1.0
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

    // Main button surface
    Rectangle {
        id: face
        visible: !root.isLink
        anchors.fill: parent
        radius: root.cornerRadius
        border.width: 1
        border.color: root.isSolid ? Qt.rgba(1, 1, 1, 0.18) : root.borderCol

        gradient: Gradient {
            GradientStop { position: 0.0; color: root.topGrad }
            GradientStop { position: 1.0; color: root.botGrad }
        }
    }

    RowLayout {
        id: rowContent
        anchors.centerIn: parent
        spacing: 8

        Canvas {
            visible: root.showPlayTriangle
            Layout.preferredWidth: 12
            Layout.preferredHeight: 13
            property color triCol: root.variant === "emerald" ? "#081C0E" : "#FFFFFF"
            onTriColChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.fillStyle = triCol
                ctx.beginPath()
                ctx.moveTo(2, 1.5)
                ctx.lineTo(10.5, 6.5)
                ctx.lineTo(2, 11.5)
                ctx.closePath()
                ctx.fill()
            }
        }

        Text {
            id: labelText
            text: root.text
            color: {
                if (root.isLink) return root.isHovered ? "#FF9B42" : "#A6AEBF"
                if (root.variant === "emerald") return "#07180D"
                if (root.variant === "ghost") return root.isHovered ? "#FFFFFF" : "#DCDEE6"
                return "#FFFFFF"
            }
            font.family: "Segoe UI"
            font.pixelSize: root.fontSize
            font.weight: root.isSolid ? Font.Bold : Font.DemiBold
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
