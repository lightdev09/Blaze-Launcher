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
        nameField.text = "New Adventure"
        ramSlider.value = blaze.defaultRamMb
        if (versionCombo.count > 0) versionCombo.currentIndex = 0
    }

    Overlay.modal: Rectangle {
        color: "#A8090B0F"
    }

    background: Rectangle {
        color: "#181C24"
        radius: 16
        border.color: "#323A4D"
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 22

        Text {
            text: "Create New Instance"
            color: "#FAF4EA"
            font.family: "Segoe UI"
            font.pixelSize: 18
            font.weight: Font.Bold
        }

        Text {
            text: "Isolated .minecraft directory with automatic Mojang assets and Java matching."
            color: "#8E99AD"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Text {
            text: "Instance Name"
            color: "#C2CBD9"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        TextField {
            id: nameField
            Layout.fillWidth: true
            implicitHeight: 38
            text: "New Adventure"
            color: "#FAF4EA"
            font.pixelSize: 13
            leftPadding: 12
            background: Rectangle {
                radius: 9
                color: "#0E1117"
                border.color: nameField.activeFocus ? "#FF9436" : "#2D3546"
                border.width: 1
            }
        }

        Text {
            text: "Minecraft Version"
            color: "#C2CBD9"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        ComboBox {
            id: versionCombo
            Layout.fillWidth: true
            implicitHeight: 38
            model: blaze.versionOptions

            contentItem: Text {
                leftPadding: 12
                text: versionCombo.displayText
                color: "#FAF4EA"
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
            }

            background: Rectangle {
                radius: 9
                color: "#0E1117"
                border.color: versionCombo.activeFocus ? "#FF9436" : "#2D3546"
                border.width: 1
            }

            delegate: ItemDelegate {
                width: versionCombo.width
                contentItem: Text {
                    text: modelData
                    color: "#FAF4EA"
                    font.pixelSize: 13
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    color: highlighted ? "#283042" : "#181C24"
                }
            }

            popup: Popup {
                y: versionCombo.height + 4
                width: versionCombo.width
                implicitHeight: Math.min(260, contentItem.implicitHeight + 8)
                padding: 4
                contentItem: ListView {
                    clip: true
                    implicitHeight: contentHeight
                    model: versionCombo.popup.visible ? versionCombo.delegateModel : null
                    ScrollIndicator.vertical: ScrollIndicator {}
                }
                background: Rectangle {
                    color: "#181C24"
                    border.color: "#384257"
                    border.width: 1
                    radius: 10
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Memory Allocation"
                color: "#C2CBD9"
                font.pixelSize: 12
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            Text {
                text: Math.round(ramSlider.value) + " MB"
                color: "#FFD291"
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
                y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                width: ramSlider.availableWidth
                height: 6
                radius: 3
                color: "#0E1117"
                Rectangle {
                    width: ramSlider.visualPosition * parent.width
                    height: parent.height
                    radius: 3
                    color: "#FF9436"
                }
            }

            handle: Rectangle {
                x: ramSlider.leftPadding + ramSlider.visualPosition * (ramSlider.availableWidth - width)
                y: ramSlider.topPadding + ramSlider.availableHeight / 2 - height / 2
                implicitWidth: 18
                implicitHeight: 18
                radius: 9
                color: "#FFF4E3"
                border.color: "#FF9436"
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
                implicitWidth: 86
                implicitHeight: 36
                onClicked: modal.close()
            }

            TactileButton {
                text: "Create Instance"
                variant: "emerald"
                implicitWidth: 140
                implicitHeight: 36
                onClicked: {
                    blaze.createInstance(nameField.text, versionCombo.currentText, Math.round(ramSlider.value))
                    modal.close()
                }
            }
        }
    }
}
