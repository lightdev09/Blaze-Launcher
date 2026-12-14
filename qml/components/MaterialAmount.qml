import QtQuick
import "MaterialList.js" as Materials

Row {
    id: amount
    required property var entry
    required property string unit
    property color tint: blaze.accentSoft
    spacing: 3
    Repeater {
        model: Materials.portions(amount.entry, amount.unit)
        delegate: Row {
            required property var modelData
            required property int index
            readonly property bool isSlots: modelData.kind === "Slots"
            height: 24
            spacing: 3
            Text {
                visible: index > 0
                text: "+"
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                anchors.verticalCenter: parent.verticalCenter
            }
            MaterialIcon {
                visible: !!modelData.kind && !isSlots
                kind: modelData.kind
                blockIcon: amount.entry.icon || ""
                stackSize: Materials.stackSize(amount.entry.blockId)
                width: 24
                height: 24
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: isSlots ? Materials.slotLabel(modelData.count) : (modelData.kind ? "×" : "") + modelData.count
                color: amount.tint
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
