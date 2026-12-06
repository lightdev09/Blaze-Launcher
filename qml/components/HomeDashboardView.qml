import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: homeDash
    color: blaze.themeBgPage

    signal requestOpenInstance(string instanceId)
    signal requestNewInstance()

    // Track collapsed group names cleanly in memory
    property var collapsedGroups: ({})
    property string editingOldGroupName: ""

    function isGroupCollapsed(groupName) {
        return Boolean(collapsedGroups[groupName])
    }

    function toggleGroupCollapsed(groupName) {
        var next = Object.assign({}, collapsedGroups)
        next[groupName] = !Boolean(next[groupName])
        collapsedGroups = next
    }

    function openCreateGroupDialog() {
        editingOldGroupName = ""
        groupNameInput.text = ""
        groupDialogError.text = ""
        groupModal.open()
        groupNameInput.forceActiveFocus()
    }

    function openRenameGroupDialog(oldName) {
        editingOldGroupName = oldName
        groupNameInput.text = oldName
        groupDialogError.text = ""
        groupModal.open()
        groupNameInput.forceActiveFocus()
        groupNameInput.selectAll()
    }

    // =========================================================================
    // MAIN SCROLLABLE GROUPED INSTANCE GRID (Prism Layout in Blaze OreUI)
    // Strictly NO top toolbar, NO right-hand sidebar, NO bottom news bar.
    // =========================================================================
    ScrollView {
        id: dashScroll
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            id: dashContent
            width: Math.max(400, dashScroll.availableWidth - 52)
            x: 26
            y: 20
            spacing: 22

            // Minimal right-aligned New Instance button row (no Prism toolbar clutter)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                TactileButton {
                    text: "New Instance"
                    iconKind: "plus"
                    variant: "primary"
                    fontSize: 10
                    implicitHeight: 34
                    onClicked: homeDash.requestNewInstance()
                }
            }

            // Collapsible Groups Repeater (Vanilla, Modpacks, Ungrouped, + User Custom Groups)
            Repeater {
                model: blaze.groupedInstances

                delegate: ColumnLayout {
                    id: groupBlock
                    readonly property string gName: modelData.name || "Ungrouped"
                    readonly property bool gBuiltIn: Boolean(modelData.builtIn)
                    readonly property int gCount: modelData.count || 0
                    readonly property var gInstances: modelData.instances || []
                    readonly property bool isCollapsed: homeDash.isGroupCollapsed(gName)

                    Layout.fillWidth: true
                    spacing: 14

                    // Prism-style collapsible group header: [v] Group Name [count] -------------- [Rename / Delete]
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 28

                        HoverHandler { id: grpHdrHover }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 10

                            // Clickable Chevron + Name + Count toggle area
                            RowLayout {
                                id: toggleClickRow
                                spacing: 9
                                Layout.alignment: Qt.AlignVCenter

                                // Crisp pixelated chevron (v when expanded, > when collapsed)
                                Canvas {
                                    width: 12
                                    height: 12
                                    Layout.alignment: Qt.AlignVCenter
                                    property bool collapsed: groupBlock.isCollapsed
                                    property color fg: grpHdrHover.hovered ? blaze.accentSoft : "#969EB4"
                                    onCollapsedChanged: requestPaint()
                                    onFgChanged: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = fg
                                        if (collapsed) {
                                            ctx.fillRect(3, 1, 2, 2)
                                            ctx.fillRect(5, 3, 2, 2)
                                            ctx.fillRect(7, 5, 2, 2)
                                            ctx.fillRect(5, 7, 2, 2)
                                            ctx.fillRect(3, 9, 2, 2)
                                        } else {
                                            ctx.fillRect(1, 3, 2, 2)
                                            ctx.fillRect(3, 5, 2, 2)
                                            ctx.fillRect(5, 7, 2, 2)
                                            ctx.fillRect(7, 5, 2, 2)
                                            ctx.fillRect(9, 3, 2, 2)
                                        }
                                    }
                                }

                                Text {
                                    text: groupBlock.gName
                                    color: grpHdrHover.hovered ? blaze.themeTextPrimary : blaze.themeTextPrimary
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                    font.hintingPreference: Font.PreferFullHinting
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    color: blaze.themeBgCard
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                    implicitWidth: Math.max(22, cntTxt.implicitWidth + 10)
                                    implicitHeight: 18
                                    Text {
                                        id: cntTxt
                                        anchors.centerIn: parent
                                        text: String(groupBlock.gCount)
                                        color: "#9AA3B8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            // Horizontal divider rule stretching cleanly across the rest of the row
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.alignment: Qt.AlignVCenter
                                color: blaze.themeBorderSubtle
                            }

                            // Custom group actions (Rename / Delete) — built-in groups cannot be renamed/deleted
                            RowLayout {
                                visible: !groupBlock.gBuiltIn
                                spacing: 6
                                Layout.alignment: Qt.AlignVCenter
                                opacity: grpHdrHover.hovered ? 1.0 : 0.45
                                Behavior on opacity { NumberAnimation { duration: 120 } }

                                TactileButton {
                                    text: "Rename"
                                    variant: "link"
                                    fontSize: 10
                                    onClicked: homeDash.openRenameGroupDialog(groupBlock.gName)
                                }

                                TactileButton {
                                    text: ""
                                    iconKind: "close"
                                    variant: "ghost"
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    ToolTip.visible: isHovered
                                    ToolTip.delay: 250
                                    ToolTip.text: "Delete custom group (instances return to default groups)"
                                    onClicked: blaze.deleteInstanceGroup(groupBlock.gName)
                                }
                            }
                        }

                        // Clicking header name/divider collapses or expands group
                        MouseArea {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            anchors.rightMargin: groupBlock.gBuiltIn ? 0 : 108
                            cursorShape: Qt.PointingHandCursor
                            onClicked: homeDash.toggleGroupCollapsed(groupBlock.gName)
                        }
                    }

                    // Squared Instance Icon Grid (Prism-style centered square icons + labels)
                    Flow {
                        visible: !groupBlock.isCollapsed && groupBlock.gCount > 0
                        Layout.fillWidth: true
                        spacing: 16

                        Repeater {
                            model: groupBlock.gInstances

                            delegate: Item {
                                id: instTile
                                width: 122
                                height: tileCol.implicitHeight + 18

                                readonly property bool isRun: Boolean(modelData.running)
                                readonly property bool hasCustom: Boolean(modelData.hasCustomIcon)
                                readonly property bool hasMpUpd: Boolean(modelData.hasModpackUpdate)
                                readonly property bool hasSyncUpd: Boolean(modelData.hasSyncUpdate)
                                readonly property bool hasAnyUpd: hasMpUpd || hasSyncUpd

                                // Subtle Blaze OreUI hover / highlight plate
                                Rectangle {
                                    anchors.fill: parent
                                    color: tileMouse.containsMouse ? "#050608" : "transparent"
                                    Behavior on color { ColorAnimation { duration: 100 } }

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: tileMouse.containsMouse ? "#191E2B" : "transparent"
                                        border.width: tileMouse.containsMouse ? 1 : 0
                                        border.color: instTile.isRun ? "#29D66B" : blaze.accentBright
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                    }
                                }

                                ColumnLayout {
                                    id: tileCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 9
                                    spacing: 8

                                    // Crisp 78x78 Squared Instance Icon Box
                                    Rectangle {
                                        Layout.preferredWidth: 78
                                        Layout.preferredHeight: 78
                                        Layout.alignment: Qt.AlignHCenter
                                        color: blaze.themeBgFrame

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: tileMouse.containsMouse ? "#212738" : "#161A25"
                                            border.width: instTile.isRun ? 2 : 1
                                            border.color: instTile.isRun
                                                          ? "#2AE86E"
                                                          : (tileMouse.containsMouse ? blaze.accentBright : blaze.themeBorder)
                                            Behavior on color { ColorAnimation { duration: 100 } }
                                            Behavior on border.color { ColorAnimation { duration: 100 } }
                                            clip: true

                                            // Top 2px OreUI specular highlight edge
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                height: 2
                                                color: tileMouse.containsMouse ? blaze.themeBorderStrong : "#282F42"
                                            }

                                            Image {
                                                anchors.centerIn: parent
                                                width: instTile.hasCustom ? (parent.width - 2) : 56
                                                height: instTile.hasCustom ? (parent.height - 2) : 56
                                                sourceSize: Qt.size(128, 128)
                                                asynchronous: true
                                                source: modelData.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                                fillMode: instTile.hasCustom ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                                smooth: true
                                            }
                                        }

                                        // Live green running corner square
                                        Rectangle {
                                            visible: instTile.isRun
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            width: 12
                                            height: 12
                                            color: "#2AE86E"
                                            border.color: blaze.themeBgFrame
                                            border.width: 2
                                        }

                                        // Modpack / Origin Sync Update Available corner badge
                                        Rectangle {
                                            visible: instTile.hasAnyUpd
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            width: mpUpdTileTxt.implicitWidth + 10
                                            height: 17
                                            color: "#D98314"
                                            border.color: blaze.themeBgFrame
                                            border.width: 2
                                            Text {
                                                id: mpUpdTileTxt
                                                anchors.centerIn: parent
                                                text: "UPD"
                                                color: "#FFFFFF"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 8
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }

                                    // Instance Name (centered under squared icon, wraps cleanly up to 2 lines)
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name || "Instance"
                                        color: tileMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextPrimary
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 11
                                        font.hintingPreference: Font.PreferFullHinting
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    // Subtle Loader + MC Version sublabel
                                    Text {
                                        Layout.fillWidth: true
                                        text: (modelData.loader || "Vanilla") + " " + (modelData.mcVersion || "")
                                        color: tileMouse.containsMouse ? blaze.accentSoft : "#7E869B"
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: tileMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: homeDash.requestOpenInstance(modelData.id)
                                }

                                ToolTip.visible: tileMouse.containsMouse
                                ToolTip.delay: 300
                                ToolTip.text: (modelData.name || "") + " (" + (modelData.loader || "Vanilla") + " " +
                                              (modelData.mcVersion || "") +
                                              (blaze.showPlaytime ? (" | " + (modelData.playTime || "0m played")) : "") + ")" +
                                              (instTile.hasMpUpd ? (" — Modpack update available: " + (modelData.modpackLatestVersion || "new version")) : "") +
                                              (instTile.hasSyncUpd ? (" — Sync update available" + (modelData.syncUpdateMessage ? (": " + modelData.syncUpdateMessage) : "")) : "")
                            }
                        }
                    }

                    // Compact Empty Group Hint when expanded with 0 instances
                    Rectangle {
                        visible: !groupBlock.isCollapsed && groupBlock.gCount === 0
                        Layout.fillWidth: true
                        implicitHeight: 42
                        color: blaze.themeBgInput
                        border.color: blaze.themeBgCardHover
                        border.width: 1

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            text: "No instances in " + groupBlock.gName + " yet."
                            color: "#6B7388"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 24 }
        }
    }

    // =========================================================================
    // CREATE / RENAME CUSTOM GROUP MODAL (Beveled OreUI Popup)
    // =========================================================================
    Popup {
        id: groupModal
        anchors.centerIn: Overlay.overlay
        width: 420
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 90 }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgCard
                border.color: blaze.themeBorderStrong
                border.width: 1
            }
        }

        function submitGroupForm() {
            var nm = groupNameInput.text.trim()
            if (nm.length === 0) {
                groupDialogError.text = "Please enter a group name."
                return
            }
            var ok = false
            if (homeDash.editingOldGroupName.length > 0) {
                ok = blaze.renameInstanceGroup(homeDash.editingOldGroupName, nm)
            } else {
                ok = blaze.createInstanceGroup(nm)
            }
            if (ok) {
                groupModal.close()
            } else {
                groupDialogError.text = blaze.errorBanner.length > 0 ? blaze.errorBanner : "Group already exists or name is reserved."
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: homeDash.editingOldGroupName.length > 0 ? "Rename Group" : "Create New Group"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: groupModal.close()
                }
            }

            Text {
                text: "GROUP NAME"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            TextField {
                id: groupNameInput
                Layout.fillWidth: true
                implicitHeight: 40
                placeholderText: "e.g. SMP Servers, Optimization, Testing..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 12
                onAccepted: groupModal.submitGroupForm()
                background: Rectangle {
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput
                        border.width: 1
                        border.color: groupNameInput.activeFocus ? blaze.accentBright : blaze.themeBorder
                    }
                }
            }

            Text {
                id: groupDialogError
                visible: text.length > 0
                color: "#FF8A94"
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Cancel"
                    variant: "ghost"
                    fontSize: 11
                    onClicked: groupModal.close()
                }
                TactileButton {
                    text: homeDash.editingOldGroupName.length > 0 ? "Save Name" : "Create Group"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 136
                    onClicked: groupModal.submitGroupForm()
                }
            }
        }
    }
}
