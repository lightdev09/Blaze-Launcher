import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

CheckBox {
    id: check
    objectName: "materialCheck"
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    clip: true
    Layout.fillHeight: true
    required property var entry
    required property bool done
    property string unit: "Exact"
    checked: check.done
    Accessible.name: check.entry.displayName
    nextCheckState: function() { return check.checkState }
    padding: 0
    indicator: Rectangle {
        width: 16; height: 16
        anchors.verticalCenter: parent.verticalCenter
        color: check.checked ? blaze.accentBright : blaze.themeBgInput
        border.color: check.checked || check.visualFocus ? blaze.accentBright : blaze.themeBorderStrong
        Text { anchors.centerIn: parent; text: check.checked ? "✓" : ""; color: "#ffffff"; font.bold: true }
    }
    contentItem: RowLayout {
        spacing: 8
        Item { Layout.preferredWidth: 16 }
        Image {
            source: check.entry.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
            asynchronous: true
            smooth: false
            opacity: check.done ? .6 : 1
        }
        Text {
            font.family: blaze.uiFontFamily
            textFormat: Text.PlainText
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            maximumLineCount: 2
            wrapMode: Text.Wrap
            font.pixelSize: 12
            color: check.done ? blaze.themeTextDim : blaze.themeTextPrimary
            font.strikeout: check.done
            text: check.entry.displayName
        }
        MaterialAmount {
            entry: check.entry
            Layout.minimumWidth: implicitWidth
            unit: check.unit
            tint: check.done ? blaze.themeTextDim : blaze.accentSoft
            opacity: check.done ? .65 : 1
        }
    }
    ToolTip.visible: hovered
    ToolTip.delay: 400
    ToolTip.text: check.entry.displayName + " × " + check.entry.count
}
