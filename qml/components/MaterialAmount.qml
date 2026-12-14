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
            spacing: 2
            Text {
                visible: index > 0
                text: "+"
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                anchors.verticalCenter: parent.verticalCenter
            }
            MaterialIcon {
                visible: !!modelData.kind
                kind: modelData.kind
                width: 18
                height: 18
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: (modelData.kind ? "×" : "") + modelData.count
                color: amount.tint
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
