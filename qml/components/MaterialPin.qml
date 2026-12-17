import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

TactileButton {
    id: pin
    required property var entry
    required property string origin
    property string instance: blaze.selectedId
    readonly property bool pinned: scratchpad.pins.some(p => p.source === origin && p.instance === instance
            && p.blockId === entry.blockId && (p.occurrence || 0) === (entry.occurrence || 0))
    objectName: "materialPin"
    implicitWidth: 28
    implicitHeight: 28
    Layout.minimumWidth: implicitWidth
    Layout.minimumHeight: implicitHeight
    text: ""
    variant: pinned ? "primary" : "ghost"
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.onPressAction: clicked()
    Keys.onSpacePressed: clicked()
    Keys.onReturnPressed: clicked()
    Accessible.name: (pinned ? "Unpin " : "Pin ") + entry.displayName
    ToolTip {
        id: pinTip
        visible: pin.isHovered || pin.activeFocus
        delay: 400
        text: pin.pinned ? "Remove from game overlay" : "Pin over Minecraft"
        background: Rectangle {
            color: blaze.themeBgPopup
            border.color: blaze.themeBorderStrong
            radius: blaze.themeRadiusSmall
        }
        contentItem: Text {
            text: pinTip.text
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            color: blaze.themeTextPrimary
        }
    }
    onClicked: scratchpad.setPin(instance, origin, entry, !pinned)
    MaterialIcon {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: pin.activePressOffset - (pin.flatMode ? 0 : 1)
        width: 16
        height: width
        kind: "pin"
        ink: !pin.pinned && (pin.isHovered || pin.activeFocus) ? blaze.accentBright : pin.contentFg
    }
}
