import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    clip: true
    contentWidth: availableWidth

    property string searchQuery: ""
    property string pendingDeleteKey: ""

    function modeColor(mode) {
        if (mode === "Creative") return "#4AA8FF"
        if (mode === "Hardcore") return "#F25A67"
        if (mode === "Adventure") return "#FFB24A"
        if (mode === "Spectator") return "#B58CFF"
        return "#36DE78"
    }

    function modeBg(mode) {
        if (mode === "Creative") return "#15293D"
        if (mode === "Hardcore") return "#3A161C"
        if (mode === "Adventure") return "#382612"
        if (mode === "Spectator") return "#271E3D"
        return "#143422"
    }

    function matchesFilter(group, world) {
        var q = root.searchQuery.trim().toLowerCase()
        if (q.length === 0) return true
        if ((group.instanceName || "").toLowerCase().indexOf(q) >= 0) return true
        if (world && (world.displayName || "").toLowerCase().indexOf(q) >= 0) return true
        if (world && (world.gameMode || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    ColumnLayout {
        width: root.availableWidth - 44
        x: 22
        y: 20
        spacing: 14

        // Top Worlds Header + Search + Refresh
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    spacing: 10
                    Text {
                        text: "Worlds"
                        color: "#FFF6E8"
                        font.family: "Bahnschrift"
                        font.pixelSize: 22
                        font.weight: Font.Bold
                    }
                    Rectangle {
                        radius: 99
                        color: "#1F2533"
                        border.color: "#2F374A"
                        border.width: 1
                        implicitWidth: cntLbl.implicitWidth + 18
                        implicitHeight: 23
                        Text {
                            id: cntLbl
                            anchors.centerIn: parent
                            text: blaze.totalWorldCount + (blaze.totalWorldCount === 1 ? " world" : " worlds") +
                                  "  |  " + blaze.worldGroups.length + (blaze.worldGroups.length === 1 ? " instance" : " instances")
                            color: "#A8B3C7"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                }
                Text {
                    text: "Saved singleplayer worlds grouped by instance. Launch straight into any 1.20+ world with one click."
                    color: "#8A95A9"
                    font.pixelSize: 12
                }
            }

            TextField {
                id: searchBox
                Layout.preferredWidth: 230
                implicitHeight: 36
                placeholderText: "Filter worlds or instances..."
                placeholderTextColor: "#6B758A"
                color: "#FAF4EA"
                font.pixelSize: 13
                leftPadding: 12
                onTextChanged: root.searchQuery = text
                background: Rectangle {
                    radius: 9
                    color: "#151922"
                    border.color: searchBox.activeFocus ? "#FF9436" : "#2B3242"
                    border.width: 1
                }
            }

            TactileButton {
                text: "Refresh"
                variant: "ghost"
                implicitWidth: 86
                implicitHeight: 36
                onClicked: blaze.refreshWorlds()
            }
        }

        // Per-Instance World Groups
        Repeater {
            model: blaze.worldGroups
            delegate: Rectangle {
                id: groupCard
                property var grp: modelData
                property bool expanded: true

                readonly property var filteredWorlds: {
                    var res = []
                    var list = grp.worlds || []
                    for (var i = 0; i < list.length; ++i) {
                        if (root.matchesFilter(grp, list[i])) res.push(list[i])
                    }
                    return res
                }

                readonly property bool showGroup: {
                    var q = root.searchQuery.trim()
                    if (q.length === 0) return true
                    return filteredWorlds.length > 0 || root.matchesFilter(grp, null)
                }

                visible: showGroup
                Layout.fillWidth: true
                implicitHeight: groupCol.implicitHeight + 28
                radius: 15
                color: "#171B23"
                border.width: grp.running ? 1.5 : 1
                border.color: grp.running ? "#2DD870" : "#262D3B"

                ColumnLayout {
                    id: groupCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    // Instance Group Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            radius: 9
                            border.color: grp.running ? "#2DD870" : "#3A4459"
                            border.width: 1
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#2B3244" }
                                GradientStop { position: 1.0; color: "#1B202C" }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: grp.badge || "MC"
                                color: "#FFC57E"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Text {
                                    text: grp.instanceName || "Instance"
                                    color: "#FAF4EA"
                                    font.family: "Segoe UI"
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                }
                                Rectangle {
                                    radius: 6
                                    color: "#222836"
                                    border.color: "#333C4F"
                                    border.width: 1
                                    implicitWidth: verTag.implicitWidth + 12
                                    implicitHeight: 20
                                    Text {
                                        id: verTag
                                        anchors.centerIn: parent
                                        text: (grp.loader || "Vanilla") + " " + (grp.mcVersion || "")
                                        color: "#B4BFCF"
                                        font.pixelSize: 11
                                    }
                                }
                                Rectangle {
                                    radius: 6
                                    color: "#2C2014"
                                    border.color: "#66FF9436"
                                    border.width: 1
                                    implicitWidth: wcTag.implicitWidth + 12
                                    implicitHeight: 20
                                    Text {
                                        id: wcTag
                                        anchors.centerIn: parent
                                        text: grp.worldCount + (grp.worldCount === 1 ? " world" : " worlds")
                                        color: "#FFCA8A"
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        TactileButton {
                            text: "Saves Folder"
                            variant: "ghost"
                            implicitWidth: 106
                            implicitHeight: 32
                            onClicked: blaze.openWorldFolder(grp.instanceId, "")
                        }

                        TactileButton {
                            text: groupCard.expanded ? "Collapse" : "Expand"
                            variant: "ghost"
                            implicitWidth: 84
                            implicitHeight: 32
                            onClicked: groupCard.expanded = !groupCard.expanded
                        }
                    }

                    // Divider
                    Rectangle {
                        visible: groupCard.expanded
                        Layout.fillWidth: true
                        height: 1
                        color: "#232938"
                    }

                    // Empty Instance State
                    RowLayout {
                        visible: groupCard.expanded && groupCard.filteredWorlds.length === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        Layout.bottomMargin: 2
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: grp.worldCount === 0
                                  ? "No saved worlds in this instance yet. Launch it once and create a world to see it here."
                                  : "No worlds in this instance match your search filter."
                            color: "#7E899E"
                            font.pixelSize: 12
                        }

                        TactileButton {
                            visible: grp.worldCount === 0 && !blaze.isBusy && !blaze.isRunning
                            text: "Launch Instance"
                            variant: "emerald"
                            implicitWidth: 132
                            implicitHeight: 32
                            onClicked: blaze.playInstance(grp.instanceId)
                        }
                    }

                    // World Rows inside this Instance
                    ColumnLayout {
                        visible: groupCard.expanded && groupCard.filteredWorlds.length > 0
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: groupCard.filteredWorlds
                            delegate: Rectangle {
                                id: worldRow
                                property var w: modelData
                                readonly property string delKey: w.instanceId + "/" + w.folderName
                                readonly property bool confirmingDelete: root.pendingDeleteKey === delKey

                                Layout.fillWidth: true
                                implicitHeight: 64
                                radius: 11
                                color: wHover.containsMouse ? "#1D222E" : "#12151C"
                                border.color: wHover.containsMouse ? "#343D52" : "#222836"
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 100 } }

                                MouseArea {
                                    id: wHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    // World Thumbnail (icon.png or voxel grass fallback)
                                    Rectangle {
                                        Layout.preferredWidth: 44
                                        Layout.preferredHeight: 44
                                        radius: 9
                                        color: "#1B2620"
                                        border.color: "#2F3B4D"
                                        border.width: 1
                                        clip: true

                                        Image {
                                            visible: Boolean(w.hasIcon)
                                            anchors.fill: parent
                                            source: w.hasIcon ? w.iconUrl : ""
                                            fillMode: Image.PreserveAspectCrop
                                        }

                                        // Clean voxel-block fallback when Minecraft hasn't saved icon.png yet
                                        Column {
                                            visible: !Boolean(w.hasIcon)
                                            anchors.fill: parent
                                            Rectangle { width: parent.width; height: 14; color: "#4EB545" }
                                            Rectangle { width: parent.width; height: 30; color: "#6E4C32" }
                                        }
                                    }

                                    // World Metadata
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                text: w.displayName || w.folderName
                                                color: "#FAF4EA"
                                                font.family: "Segoe UI"
                                                font.pixelSize: 14
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                radius: 6
                                                color: root.modeBg(w.gameMode)
                                                border.color: root.modeColor(w.gameMode)
                                                border.width: 1
                                                implicitWidth: gmTxt.implicitWidth + 12
                                                implicitHeight: 19
                                                Text {
                                                    id: gmTxt
                                                    anchors.centerIn: parent
                                                    text: (w.gameMode || "Survival") + " Mode"
                                                    color: root.modeColor(w.gameMode)
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }

                                        Text {
                                            text: "Folder: " + w.folderName + "  |  MC " + (w.mcVersion || grp.mcVersion) +
                                                  "  |  Last played: " + (w.lastPlayed || "Unknown")
                                            color: "#8893A8"
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        text: "Play World"
                                        variant: "emerald"
                                        enabledButton: !blaze.isBusy && !blaze.isRunning
                                        implicitWidth: 104
                                        implicitHeight: 34
                                        onClicked: blaze.playWorld(w.instanceId, w.folderName)
                                    }

                                    TactileButton {
                                        text: "Folder"
                                        variant: "ghost"
                                        implicitWidth: 68
                                        implicitHeight: 34
                                        onClicked: blaze.openWorldFolder(w.instanceId, w.folderName)
                                    }

                                    TactileButton {
                                        visible: !worldRow.confirmingDelete
                                        text: "Delete"
                                        variant: "danger"
                                        implicitWidth: 68
                                        implicitHeight: 34
                                        onClicked: root.pendingDeleteKey = worldRow.delKey
                                    }

                                    TactileButton {
                                        visible: worldRow.confirmingDelete
                                        text: "Confirm?"
                                        variant: "danger"
                                        implicitWidth: 82
                                        implicitHeight: 34
                                        onClicked: {
                                            root.pendingDeleteKey = ""
                                            blaze.deleteWorld(w.instanceId, w.folderName)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Item { implicitHeight: 20 }
    }
}
