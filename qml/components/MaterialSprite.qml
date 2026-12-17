import QtQuick
import QtQuick.Layouts

// Keep the slot stable while loading and let the image fit inside it.
Item {
    id: slot
    required property string icon
    property int side: 24
    implicitWidth: side
    implicitHeight: side
    Layout.minimumWidth: side
    Layout.maximumWidth: side
    Layout.minimumHeight: side
    Layout.maximumHeight: side
    Layout.alignment: Qt.AlignVCenter

    Image {
        id: sprite
        anchors.centerIn: parent
        width: Math.min(slot.width, slot.height)
        height: width
        fillMode: Image.PreserveAspectFit
        smooth: false
        asynchronous: true
        source: slot.icon
    }
    Image {
        anchors.fill: sprite
        source: !slot.icon || sprite.status === Image.Error
                ? "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png" : ""
        fillMode: Image.PreserveAspectFit
        smooth: false
    }
}
