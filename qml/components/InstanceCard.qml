import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card

    property var instData: ({})
    property bool showDelete: false

    signal selectRequested(string id)
    signal playRequested(string id)
    signal stopRequested()
    signal folderRequested(string id)
    signal deleteRequested(string id)

    readonly property bool isSelected: Boolean(instData.selected)
    readonly property bool isRunning: Boolean(instData.running)

    Layout.fillWidth: true
    implicitHeight: 68
    radius: 13
    color: isRunning ? "#14261D" : (cardHover.containsMouse ? "#1F2430" : "#181C24")
    border.width: isRunning || isSelected ? 1.5 : 1
    border.color: isRunning ? "#2DD870" : (isSelected ? "#FF9436" : (cardHover.containsMouse ? "#384154" : "#252B38"))

    Behavior on color { ColorAnimation { duration: 110 } }
    Behavior on border.color { ColorAnimation { duration: 110 } }

    MouseArea {
        id: cardHover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.selectRequested(card.instData.id || "")
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 13

        // Blocky voxel instance icon badge
        Rectangle {
            Layout.preferredWidth: 42
            Layout.preferredHeight: 42
            radius: 10
            border.width: 1
            border.color: card.isRunning ? "#2DD870" : "#384257"
            gradient: Gradient {
                GradientStop { position: 0.0; color: card.isRunning ? "#1F4D34" : "#2B3242" }
                GradientStop { position: 1.0; color: card.isRunning ? "#143022" : "#1C212C" }
            }

            Text {
                anchors.centerIn: parent
                text: card.instData.badge || "MC"
                color: card.isRunning ? "#82F7B0" : "#FFC57E"
                font.family: "Segoe UI"
                font.pixelSize: 14
                font.weight: Font.Bold
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                spacing: 8
                Text {
                    text: card.instData.name || "Instance"
                    color: "#FAF4EA"
                    font.family: "Segoe UI"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: card.isRunning
                    radius: 6
                    color: "#1B472E"
                    border.color: "#2DD870"
                    border.width: 1
                    implicitWidth: runLbl.implicitWidth + 12
                    implicitHeight: 19
                    Text {
                        id: runLbl
                        anchors.centerIn: parent
                        text: "RUNNING"
                        color: "#85F8B2"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }

            Text {
                text: (card.instData.loader || "Vanilla") + " " + (card.instData.mcVersion || "") +
                      "  |  " + (card.instData.ramMb || 4096) + " MB RAM  |  " + (card.instData.lastPlayed || "")
                color: "#8E99AD"
                font.family: "Segoe UI"
                font.pixelSize: 12
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        TactileButton {
            visible: !card.isRunning
            text: "Play"
            variant: "emerald"
            implicitWidth: 82
            implicitHeight: 35
            onClicked: card.playRequested(card.instData.id || "")
        }

        TactileButton {
            visible: card.isRunning
            text: "Stop"
            variant: "danger"
            implicitWidth: 82
            implicitHeight: 35
            onClicked: card.stopRequested()
        }

        TactileButton {
            text: "Folder"
            variant: "ghost"
            implicitWidth: 74
            implicitHeight: 35
            onClicked: card.folderRequested(card.instData.id || "")
        }

        TactileButton {
            visible: card.showDelete && !card.isRunning
            text: "Delete"
            variant: "danger"
            implicitWidth: 74
            implicitHeight: 35
            onClicked: card.deleteRequested(card.instData.id || "")
        }
    }
}
