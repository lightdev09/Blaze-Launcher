import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: rootWrap
    color: "#111318"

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
                    spacing: 3
                    Text {
                        text: "Singleplayer Worlds"
                        color: "#F4F5F8"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 18
                        font.hintingPreference: Font.PreferFullHinting
                    }
                    Text {
                        text: blaze.totalWorldCount + " saved worlds across " + blaze.worldGroups.length + " instances  |  Launch directly into any world."
                        color: "#939AAC"
                        font.family: "Segoe UI"
                        font.pixelSize: 13
                    }
                }

                TextField {
                    id: searchBox
                    Layout.preferredWidth: 250
                    implicitHeight: 38
                    placeholderText: "Filter worlds or instances..."
                    placeholderTextColor: "#666D80"
                    color: "#F4F5F8"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    onTextChanged: rootWrap.searchQuery = text
                    background: Rectangle {
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#0E1016"
                            border.color: searchBox.activeFocus ? blaze.accentBright : "#292F40"
                            border.width: 1
                        }
                    }
                }

                TactileButton {
                    text: "Refresh"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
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
                    implicitHeight: groupCol.implicitHeight + 32
                    color: "#050608"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#161922"
                        border.width: 1
                        border.color: grp.running ? "#2AE86E" : "#282E3E"
                    }

                    ColumnLayout {
                        id: groupCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                color: "#050608"
                                readonly property string instIconUrl: {
                                    var list = blaze.instances || []
                                    for (var i = 0; i < list.length; ++i) {
                                        if (list[i].id === grp.instanceId && list[i].iconUrl) return list[i].iconUrl
                                    }
                                    return "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                }
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 2
                                    color: "#1B1F2B"
                                    border.color: "#343C52"
                                    border.width: 1
                                    Image {
                                        anchors.centerIn: parent
                                        width: 28
                                        height: 28
                                        source: parent.parent.instIconUrl
                                        fillMode: Image.PreserveAspectFit
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: grp.instanceName || "Instance"
                                    color: "#F4F5F8"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }
                                Text {
                                    text: (grp.loader || "Vanilla") + " " + (grp.mcVersion || "") + "  |  " +
                                          grp.worldCount + (grp.worldCount === 1 ? " world" : " worlds")
                                    color: "#8E95A8"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                }
                            }

                            TactileButton {
                                text: "Saves Folder"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 34
                                onClicked: blaze.openWorldFolder(grp.instanceId, "")
                            }

                            TactileButton {
                                text: groupCard.expanded ? "Collapse" : "Expand"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 34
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
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                            }
                            TactileButton {
                                visible: !blaze.isBusy && !blaze.isRunning
                                text: "Launch Instance"
                                variant: "ghost"
                                fontSize: 11
                                implicitHeight: 32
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
                                    implicitHeight: 64
                                    color: "#050608"

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        color: "#1B1F2B"
                                        border.color: "#2E3547"
                                        border.width: 1
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        spacing: 12

                                        Rectangle {
                                            Layout.preferredWidth: 44
                                            Layout.preferredHeight: 44
                                            color: "#050608"
                                            clip: true

                                            Image {
                                                visible: Boolean(w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                source: w.hasIcon ? w.iconUrl : ""
                                                smooth: false
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            Column {
                                                visible: !Boolean(w.hasIcon)
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                Rectangle { width: parent.width; height: 13; color: "#52BA47" }
                                                Rectangle { width: parent.width; height: 27; color: "#6E4C32" }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3
                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: w.displayName || w.folderName
                                                    color: "#F4F5F8"
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    text: (w.gameMode || "Survival").toUpperCase()
                                                    color: rootWrap.modeColor(w.gameMode)
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            Text {
                                                text: "MC " + (w.mcVersion || grp.mcVersion) + "  |  Last played: " + (w.lastPlayed || "Unknown")
                                                color: "#8E96AA"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        TactileButton {
                                            text: "Play"
                                            variant: "emerald"
                                            fontSize: 11
                                            showPlayTriangle: true
                                            enabledButton: !blaze.isBusy && !blaze.isRunning
                                            implicitHeight: 36
                                            onClicked: blaze.playWorld(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            text: "Folder"
                                            variant: "ghost"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: blaze.openWorldFolder(w.instanceId, w.folderName)
                                        }

                                        TactileButton {
                                            visible: !worldRow.confirmingDelete
                                            text: "Delete"
                                            variant: "danger"
                                            fontSize: 11
                                            implicitHeight: 36
                                            onClicked: rootWrap.pendingDeleteKey = worldRow.delKey
                                        }

                                        TactileButton {
                                            visible: worldRow.confirmingDelete
                                            text: "Confirm?"
                                            variant: "danger"
                                            fontSize: 11
                                            implicitHeight: 36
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
