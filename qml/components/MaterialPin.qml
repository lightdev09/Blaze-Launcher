import QtQuick
import QtQuick.Controls

Button {
    id: pin
    required property var entry
    required property string origin
    property string instance: blaze.selectedId
    readonly property bool pinned: scratchpad.pins.some(p => p.source === origin && p.instance === instance
            && p.blockId === entry.blockId && (p.occurrence || 0) === (entry.occurrence || 0))
    objectName: "materialPin"
    implicitWidth: 28
    implicitHeight: 28
    padding: 5
    Accessible.name: (pinned ? "Unpin " : "Pin ") + entry.displayName
    ToolTip.visible: hovered || visualFocus
    ToolTip.delay: 320
    ToolTip.text: pinned ? "Remove from game overlay" : "Pin over Minecraft"
    onClicked: scratchpad.setPin(instance, origin, entry, !pinned)
    background: Rectangle {
        color: pin.pinned ? Qt.alpha(blaze.accentColor, .17) : pin.hovered ? blaze.themeBgCardHover : "transparent"
        radius: blaze.themeRadiusControl
        border.color: pin.pinned || pin.visualFocus ? blaze.accentBright : "transparent"
    }
    contentItem: MaterialIcon {
        kind: "pin"
        ink: pin.pinned || pin.hovered ? blaze.accentBright : blaze.themeTextMuted
    }
}
