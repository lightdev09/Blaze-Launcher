import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 470
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    onOpened: {
        nameField.text = "New Instance"
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
    }

    Overlay.modal: Rectangle {
        color: "#B806060A"
    }

    background: Rectangle {
        color: "#12121C"
        radius: 2
        border.color: "#32324E"
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 20

        Text {
            text: "Create New Instance"
            color: "#F4F4FC"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 16
        }

        Text {
            text: "Isolated .minecraft directory with automatic Mojang assets and Java matching."
            color: "#8A8AA6"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Text {
            text: "INSTANCE NAME"
            color: "#9A9AB8"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 0.9
        }

        TextField {
            id: nameField
            Layout.fillWidth: true
            implicitHeight: 36
            text: "New Instance"
            color: "#F4F4FC"
            font.pixelSize: 13
            leftPadding: 10
            background: Rectangle {
                radius: 2
                color: "#090910"
                border.color: nameField.activeFocus ? "#7857FF" : "#27273C"
                border.width: 1
            }
        }

        Text {
            text: "MINECRAFT VERSION"
            color: "#9A9AB8"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 0.9
        }

        ComboBox {
            id: versionCombo
            Layout.fillWidth: true
            implicitHeight: 36
            model: blaze.versionOptions

            contentItem: Text {
                leftPadding: 10
                text: versionCombo.displayText
                color: "#F4F4FC"
                font.family: "Consolas"
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
            }

            background: Rectangle {
                radius: 2
                color: "#090910"
                border.color: versionCombo.activeFocus ? "#7857FF" : "#27273C"
                border.width: 1
            }

            delegate: ItemDelegate {
                width: versionCombo.width
                height: 30
                contentItem: Text {
                    text: modelData
                    color: "#F4F4FC"
                    font.family: "Consolas"
                    font.pixelSize: 12
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    color: highlighted ? "#28224A" : "#12121C"
                }
            }

            popup: Popup {
                y: versionCombo.height + 2
                width: versionCombo.width
                implicitHeight: Math.min(250, contentItem.implicitHeight + 4)
                padding: 2
                contentItem: ListView {
                    clip: true
                    implicitHeight: contentHeight
                    model: versionCombo.popup.visible ? versionCombo.delegateModel : null
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                }
                background: Rectangle {
                    color: "#12121C"
                    border.color: "#3C356E"
                    border.width: 1
                    radius: 2
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "ALLOCATED MEMORY"
                color: "#9A9AB8"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.9
                Layout.fillWidth: true
            }
            Text {
                text: Math.round(ramSlider.value) + " MB"
                color: "#B4A3FF"
                font.family: "Consolas"
                font.pixelSize: 13
                font.weight: Font.Bold
            }
        }

        Slider {
            id: ramSlider
            Layout.fillWidth: true
            from: 1024
            to: 16384
            stepSize: 512
            value: 4096

            background: Rectangle {
                x: ramSlider.leftPadding
                y: ramSlider.topPadding + ramSlider.availableHeight / 2 - 3
                width: ramSlider.availableWidth
                height: 6
                radius: 0
                color: "#090910"
                border.color: "#27273C"
                border.width: 1
                Rectangle {
                    width: ramSlider.visualPosition * parent.width
                    height: parent.height
                    color: "#6945FF"
                }
            }

            handle: Rectangle {
                x: ramSlider.leftPadding + ramSlider.visualPosition * (ramSlider.availableWidth - width)
                y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                implicitWidth: 14
                implicitHeight: 18
                radius: 1
                color: "#F4F4FC"
                border.color: "#6945FF"
                border.width: 2
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            Item { Layout.fillWidth: true }

            TactileButton {
                text: "Cancel"
                variant: "ghost"
                implicitHeight: 36
                onClicked: modal.close()
            }

            TactileButton {
                text: "Create Instance"
                variant: "primary"
                pixelFont: true
                implicitWidth: 160
                implicitHeight: 36
                onClicked: {
                    blaze.createInstance(nameField.text, versionCombo.currentText, Math.round(ramSlider.value))
                    modal.close()
                }
            }
        }
    }
}
