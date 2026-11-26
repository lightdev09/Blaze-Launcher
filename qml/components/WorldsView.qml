import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: rootWrap
    color: "#121317"

    property string searchQuery: ""
    property string pendingDeleteKey: ""

    function modeColor(mode) {
        if (mode === "Creative") return "#52AEFF"
        if (mode === "Hardcore") return "#F45B69"
        if (mode === "Adventure") return "#FFB24A"
        return "#2CE574"
    }

    function matchesFilter(group, world) {
        var q = rootWrap.searchQuery.trim().toLowerCase()
        if (q.length === 0) return true
        if ((group.instanceName || "").toLowerCase().indexOf(q) >= 0) return true
        if (world && (world.displayName || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: root.availableWidth - 48
            x: 24
            y: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: "Singleplayer Worlds"
                        color: "#F4F5F8"
                        font.pixelSize: 22
                        font.weight: Font.Bold
                    }
                    Text {
                        text: blaze.totalWorldCount + " saved worlds across " + blaze.worldGroups.length + " instances — click Play World to jump straight in."
                        color: "#939AAC"
                        font.pixelSize: 13
                    }
                }

                TextField {
                    id: searchBox
                    Layout.preferredWidth: 240
                    implicitHeight: 36
                    placeholderText: "Filter worlds or instances..."
                    placeholderTextColor: "#666D80"
                    color: "#F4F5F8"
                    font.pixelSize: 13
                    leftPadding: 12
                    onTextChanged: rootWrap.searchQuery = text
                    background: Rectangle {
                        radius: 8
                        color: "#161820"
                        border.color: searchBox.activeFocus ? "#FF8A24" : "#272B38"
                        border.width: 1
                    }
                }

                TactileButton {
                    text: "Refresh"
                    variant: "ghost"
                    implicitHeight: 36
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
                            if (rootWrap.matchesFilter(grp, list[i])) res.push(list[i])
                        }
                        return res
                    }

                    Layout.fillWidth: true
                    implicitHeight: groupCol.implicitHeight + 28
                    radius: 12
                    color: "#161820"
                    border.width: 1
                    border.color: grp.running ? "#2AE86E" : "#242834"

                    ColumnLayout {
                        id: groupCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: 9
                                color: "#261B12"
                                border.color: "#66FF8A24"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: grp.badge || "MC"
                                    color: "#FFA857"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: grp.instanceName || "Instance"
                                    color: "#F4F5F8"
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                }
                                Text {
                                    text: (grp.loader || "Vanilla") + " " + (grp.mcVersion || "") + "  ·  " +
                                          grp.worldCount + (grp.worldCount === 1 ? " world" : " worlds")
                                    color: "#8E95A8"
                                    font.pixelSize: 12
                                }
                            }

                            TactileButton {
                                text: "Saves Folder"
                                variant: "ghost"
                                implicitHeight: 32
                                onClicked: blaze.openWorldFolder(grp.instanceId, "")
                            }

                            TactileButton {
                                text: groupCard.expanded ? "Collapse" : "Expand"
                                variant: "ghost"
                                implicitHeight: 32
                                onClicked: groupCard.expanded = !groupCard.expanded
                            }
                        }

                        RowLayout {
                            visible: groupCard.expanded && groupCard.filteredWorlds.length === 0
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "No saved worlds in this instance yet."
                                color: "#788094"
                                font.pixelSize: 12
                            }
                            TactileButton {
                                visible: !blaze.isBusy && !blaze.isRunning
                                text: "Launch Instance"
                                variant: "ghost"
                                implicitHeight: 30
                                onClicked: blaze.playInstance(grp.instanceId)
                            }
                        }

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
                                    readonly property bool confirmingDelete: rootWrap.pendingDeleteKey === delKey

                                    Layout.fillWidth: true
                                    implicitHeight: 62
                                    radius: 10
                                    color: "#1B1E28"
                                    border.color: "#282D3C"
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 12

                                        Rectangle {
                                            Layout.preferredWidth: 44
                                            Layout.preferredHeight: 44
                                            radius: 8
                                            color: "#18221A"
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
                                                Rectangle { width: parent.width; height: 14; color: "#52BA47" }
                                                Rectangle { width: parent.width; height: 30; color: "#6E4C32" }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: w.displayName || w.folderName
                                                    color: "#F4F5F8"
                                                    font.pixelSize: 14
                                                    font.weight: Font.Bold
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    text: w.gameMode || "Survival"
                                                    color: rootWrap.modeColor(w.gameMode)
                                                    font.pixelSize: 11
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            Text {
                                                text: "MC " + (w.mcVersion || grp.mcVersion) + "  ·  Last played: " + (w.lastPlayed || "Unknown")
                                                color: "#8A91A4"
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        TactileButton {
                                            text: "Play World"
                                            variant: "emerald"
                                            enabledButton: !blaze.isBusy && !blaze.isRunning
                                            implicitHeight: 34
                                            onClicked: blaze.playWorld(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            text: "Folder"
                                            variant: "ghost"
                                            implicitHeight: 34
                                            onClicked: blaze.openWorldFolder(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            visible: !worldRow.confirmingDelete
                                            text: "Delete"
                                            variant: "danger"
                                            implicitHeight: 34
                                            onClicked: rootWrap.pendingDeleteKey = worldRow.delKey
                                        }

                                        TactileButton {
                                            visible: worldRow.confirmingDelete
                                            text: "Confirm?"
                                            variant: "danger"
                                            implicitHeight: 34
                                            onClicked: {
                                                rootWrap.pendingDeleteKey = ""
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
}
