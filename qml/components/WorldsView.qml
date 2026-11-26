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
        if (mode === "Creative") return "#122436"
        if (mode === "Hardcore") return "#331218"
        if (mode === "Adventure") return "#332210"
        if (mode === "Spectator") return "#221938"
        return "#112E1E"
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
        width: root.availableWidth - 40
        x: 20
        y: 18
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                RowLayout {
                    spacing: 10
                    Text {
                        text: "Worlds"
                        color: "#F4F4FC"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 18
                    }
                    Rectangle {
                        radius: 2
                        color: "#161624"
                        border.color: "#2A2A40"
                        border.width: 1
                        implicitWidth: cntLbl.implicitWidth + 16
                        implicitHeight: 22
                        Text {
                            id: cntLbl
                            anchors.centerIn: parent
                            text: blaze.totalWorldCount + (blaze.totalWorldCount === 1 ? " world" : " worlds") +
                                  "  ·  " + blaze.worldGroups.length + (blaze.worldGroups.length === 1 ? " instance" : " instances")
                            color: "#A4A4C0"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                }
                Text {
                    text: "Singleplayer worlds grouped per instance. Launch directly into any Minecraft 1.20+ world in one click."
                    color: "#8888A4"
                    font.pixelSize: 12
                }
            }

            TextField {
                id: searchBox
                Layout.preferredWidth: 230
                implicitHeight: 34
                placeholderText: "Filter worlds or instances..."
                placeholderTextColor: "#62627C"
                color: "#F4F4FC"
                font.pixelSize: 12
                leftPadding: 10
                onTextChanged: root.searchQuery = text
                background: Rectangle {
                    radius: 2
                    color: "#12121C"
                    border.color: searchBox.activeFocus ? "#7857FF" : "#27273B"
                    border.width: 1
                }
            }

            TactileButton {
                text: "Refresh"
                variant: "ghost"
                implicitHeight: 34
                onClicked: blaze.refreshWorlds()
            }
        }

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
                implicitHeight: groupCol.implicitHeight + 26
                radius: 2
                color: "#11111B"
                border.width: 1
                border.color: grp.running ? "#2DD870" : "#222234"

                ColumnLayout {
                    id: groupCol
                    anchors.fill: parent
                    anchors.margins: 13
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            radius: 2
                            color: "#1B1932"
                            border.color: grp.running ? "#2DD870" : "#383263"
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: grp.badge || "MC"
                                color: "#B5A4FF"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Text {
                                    text: grp.instanceName || "Instance"
                                    color: "#F4F4FC"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                }
                                Rectangle {
                                    radius: 2
                                    color: "#191928"
                                    border.color: "#2C2C44"
                                    border.width: 1
                                    implicitWidth: verTag.implicitWidth + 10
                                    implicitHeight: 19
                                    Text {
                                        id: verTag
                                        anchors.centerIn: parent
                                        text: (grp.loader || "Vanilla") + " " + (grp.mcVersion || "")
                                        color: "#A8A8C4"
                                        font.family: "Consolas"
                                        font.pixelSize: 11
                                    }
                                }
                                Rectangle {
                                    radius: 2
                                    color: "#1E1938"
                                    border.color: "#4B3B8C"
                                    border.width: 1
                                    implicitWidth: wcTag.implicitWidth + 10
                                    implicitHeight: 19
                                    Text {
                                        id: wcTag
                                        anchors.centerIn: parent
                                        text: grp.worldCount + (grp.worldCount === 1 ? " world" : " worlds")
                                        color: "#C4B5FF"
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        TactileButton {
                            text: "Saves Folder"
                            variant: "ghost"
                            implicitHeight: 30
                            onClicked: blaze.openWorldFolder(grp.instanceId, "")
                        }

                        TactileButton {
                            text: groupCard.expanded ? "Collapse" : "Expand"
                            variant: "ghost"
                            implicitHeight: 30
                            onClicked: groupCard.expanded = !groupCard.expanded
                        }
                    }

                    Rectangle {
                        visible: groupCard.expanded
                        Layout.fillWidth: true
                        height: 1
                        color: "#1E1E30"
                    }

                    RowLayout {
                        visible: groupCard.expanded && groupCard.filteredWorlds.length === 0
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: grp.worldCount === 0
                                  ? "No saved worlds in this instance yet. Launch it once and create a singleplayer world."
                                  : "No worlds in this instance match your search filter."
                            color: "#7E7E9A"
                            font.pixelSize: 12
                        }

                        TactileButton {
                            visible: grp.worldCount === 0 && !blaze.isBusy && !blaze.isRunning
                            text: "Launch Instance"
                            variant: "primary"
                            implicitHeight: 30
                            onClicked: blaze.playInstance(grp.instanceId)
                        }
                    }

                    ColumnLayout {
                        visible: groupCard.expanded && groupCard.filteredWorlds.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: groupCard.filteredWorlds
                            delegate: Rectangle {
                                id: worldRow
                                property var w: modelData
                                readonly property string delKey: w.instanceId + "/" + w.folderName
                                readonly property bool confirmingDelete: root.pendingDeleteKey === delKey

                                Layout.fillWidth: true
                                implicitHeight: 60
                                radius: 2
                                color: wHover.containsMouse ? "#171726" : "#0C0C14"
                                border.color: wHover.containsMouse ? "#32324E" : "#1E1E2E"
                                border.width: 1

                                MouseArea {
                                    id: wHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 42
                                        Layout.preferredHeight: 42
                                        radius: 2
                                        color: "#162019"
                                        border.color: "#2C3446"
                                        border.width: 1
                                        clip: true

                                        Image {
                                            visible: Boolean(w.hasIcon)
                                            anchors.fill: parent
                                            source: w.hasIcon ? w.iconUrl : ""
                                            smooth: false
                                            fillMode: Image.PreserveAspectCrop
                                        }

                                        Column {
                                            visible: !Boolean(w.hasIcon)
                                            anchors.fill: parent
                                            Rectangle { width: parent.width; height: 13; color: "#52BA47" }
                                            Rectangle { width: parent.width; height: 29; color: "#6E4C32" }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                text: w.displayName || w.folderName
                                                color: "#F4F4FC"
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                radius: 2
                                                color: root.modeBg(w.gameMode)
                                                border.color: root.modeColor(w.gameMode)
                                                border.width: 1
                                                implicitWidth: gmTxt.implicitWidth + 10
                                                implicitHeight: 18
                                                Text {
                                                    id: gmTxt
                                                    anchors.centerIn: parent
                                                    text: (w.gameMode || "Survival")
                                                    color: root.modeColor(w.gameMode)
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }

                                        Text {
                                            text: "Folder: " + w.folderName + "  ·  MC " + (w.mcVersion || grp.mcVersion) +
                                                  "  ·  Last played: " + (w.lastPlayed || "Unknown")
                                            color: "#8585A2"
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        text: "Play World"
                                        variant: "primary"
                                        pixelFont: true
                                        fontSize: 11
                                        enabledButton: !blaze.isBusy && !blaze.isRunning
                                        implicitHeight: 32
                                        onClicked: blaze.playWorld(w.instanceId, w.folderName)
                                    }

                                    TactileButton {
                                        text: "Folder"
                                        variant: "ghost"
                                        implicitHeight: 32
                                        onClicked: blaze.openWorldFolder(w.instanceId, w.folderName)
                                    }

                                    TactileButton {
                                        visible: !worldRow.confirmingDelete
                                        text: "Delete"
                                        variant: "danger"
                                        implicitHeight: 32
                                        onClicked: root.pendingDeleteKey = worldRow.delKey
                                    }

                                    TactileButton {
                                        visible: worldRow.confirmingDelete
                                        text: "Confirm?"
                                        variant: "danger"
                                        implicitHeight: 32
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
