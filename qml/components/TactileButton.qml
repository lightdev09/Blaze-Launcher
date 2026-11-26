import QtQuick
import QtQuick.Controls

Item {
    id: root

    property string text: "PLAY"
    property string variant: "emerald" // "emerald", "amber", "danger", "ghost"
    property int fontSize: 13
    property int cornerRadius: 10
    property bool bold: true
    property bool enabledButton: true
    signal clicked()

    implicitWidth: Math.max(92, labelText.implicitWidth + 32)
    implicitHeight: 38

    readonly property bool isPressed: mouseArea.pressed && root.enabledButton
    readonly property bool isHovered: mouseArea.containsMouse && root.enabledButton

    readonly property color topColor: {
        if (variant === "emerald") return isHovered ? "#45EA85" : "#33DC74"
        if (variant === "amber")   return isHovered ? "#FFAE52" : "#FF9938"
        if (variant === "danger")  return isHovered ? "#F25E66" : "#E04850"
        return isHovered ? "#2D3444" : "#222733"
    }
    readonly property color bottomColor: {
        if (variant === "emerald") return isHovered ? "#24BD60" : "#1CA451"
        if (variant === "amber")   return isHovered ? "#EB6B2B" : "#D9561C"
        if (variant === "danger")  return isHovered ? "#C42F38" : "#AD232B"
        return isHovered ? "#272D3B" : "#1D222D"
    }
    readonly property color lipColor: {
        if (variant === "emerald") return "#0F6430"
        if (variant === "amber")   return "#8B2F0B"
        if (variant === "danger")  return "#6B1218"
        return "#11141B"
    }
    readonly property color highlightColor: {
        if (variant === "emerald") return "#8BF7B5"
        if (variant === "amber")   return "#FFD6A3"
        if (variant === "danger")  return "#FF999F"
        return "#374054"
    }

    opacity: enabledButton ? 1.0 : 0.45

    // Tactile bottom 3D Minecraft bevel lip
    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.lipColor
        visible: root.variant !== "ghost"
    }

    // Button face
    Rectangle {
        id: face
        anchors.left: parent.left
        anchors.right: parent.right
        y: root.isPressed ? 2 : 0
        height: root.variant === "ghost" ? parent.height : (parent.height - (root.isPressed ? 2 : 4))
        radius: root.cornerRadius
        border.width: 1
        border.color: root.variant === "ghost"
                      ? (root.isHovered ? "#434E66" : "#31384A")
                      : Qt.rgba(1, 1, 1, 0.14)

        gradient: Gradient {
            GradientStop { position: 0.0; color: root.topColor }
            GradientStop { position: 1.0; color: root.bottomColor }
        }

        Behavior on y { NumberAnimation { duration: 60 } }

        // Crisp top specular highlight line
        Rectangle {
            visible: root.variant !== "ghost"
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            height: 2
            radius: 1
            color: root.highlightColor
            opacity: 0.55
        }

        Text {
            id: labelText
            anchors.centerIn: parent
            text: root.text
            color: root.variant === "ghost" ? "#E2E8F2" : "#FFFFFF"
            font.family: "Segoe UI"
            font.pixelSize: root.fontSize
            font.weight: root.bold ? Font.Bold : Font.DemiBold
            font.letterSpacing: root.fontSize >= 15 ? 1.0 : 0.2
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
