import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: picker
    required property Item viewer
    property string mode: "instance"
    property bool folderOpened: false
    readonly property bool compact: width < 650
    readonly property int iconSide: compact ? 44 : 52
    readonly property int rowHeight: iconSide + 12

    parent: viewer
    anchors.centerIn: parent
    width: Math.min(884, viewer.width - 24)
    height: Math.min(662, viewer.height - 20)
    padding: compact ? 10 : 16
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }

    ListModel { id: available }
    ListModel { id: selected }

    function selectedNames() {
        var names = []
        for (var i = 0; i < selected.count; ++i) names.push(selected.get(i).fileName)
        return names
    }

    function populate(names, newMode) {
        mode = newMode
        available.clear()
        selected.clear()
        var installed = viewer.installedPacks
        for (var name of names)
            if (installed.indexOf(name) >= 0) selected.append({fileName: name})
        for (var file of installed)
            if (names.indexOf(file) < 0) available.append({fileName: file})
        leftPane.reveal(0)
        rightPane.reveal(0)
    }

    function transfer(fromSelected, index) {
        var source = fromSelected ? selected : available
        if (index < 0 || index >= source.count) return
        var name = source.get(index).fileName
        source.remove(index)
        if (fromSelected) {
            var at = 0
            while (at < available.count && available.get(at).fileName.localeCompare(name) < 0) ++at
            available.insert(at, {fileName: name})
            leftPane.reveal(at)
        } else {
            selected.insert(0, {fileName: name})
            rightPane.reveal(0)
        }
        mode = selected.count ? "custom" : "vanilla"
    }

    function reorder(index, direction) {
        var target = index + direction
        if (index < 0 || index >= selected.count || target < 0 || target >= selected.count) return
        selected.move(index, target, 1)
        mode = "custom"
        rightPane.reveal(target)
    }

    onAboutToShow: {
        folderOpened = false
        viewer.refreshPacks()
        populate(viewer.selectedPacks, viewer.packMode)
    }
    // A newly installed pack should appear when returning from Explorer.
    Connections {
        target: picker.viewer.Window.window
        function onActiveChanged() {
            if (!picker.visible || !picker.folderOpened || !target.active) return
            picker.folderOpened = false
            var staged = picker.selectedNames()
            picker.viewer.refreshPacks()
            picker.populate(picker.mode === "instance" ? picker.viewer.activePacks : staged, picker.mode)
        }
    }

    background: Rectangle {
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusModal
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            color: blaze.themeBgWindow
            border.color: blaze.themeBorderStrong
            radius: blaze.themeRadiusModal
        }
    }
    component PackText: Text {
        font.family: blaze.pixelFontFamily
        font.pixelSize: 12
        color: blaze.themeTextPrimary
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }

    // Keep the arrow hit areas on the pack icon so names always have the full row.
    component PackArrow: Item {
        id: arrow
        required property string direction
        required property string hint
        signal triggered()
        Accessible.role: Accessible.Button
        Accessible.name: hint
        Accessible.onPressAction: triggered()
        ToolTip.visible: hit.containsMouse
        ToolTip.delay: 450
        ToolTip.text: hint
        Canvas {
            anchors.centerIn: parent
            width: 20
            height: 20
            rotation: arrow.direction === "left" ? 180 : arrow.direction === "up" ? -90 : arrow.direction === "down" ? 90 : 0
            property color fill: hit.containsMouse ? blaze.accentSoft : "#ffffff"
            onFillChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.fillStyle = "#0b0c0f"
                for (var i = 0; i < 6; ++i)
                    ctx.fillRect(3 + 2*i, 2*i, 4, 20 - 4*i)
                ctx.fillStyle = fill
                for (var j = 0; j < 4; ++j)
                    ctx.fillRect(5 + 2*j, 3 + 2*j, 3, 14 - 4*j)
            }
        }
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: arrow.triggered()
        }
    }

    component PackPane: Rectangle {
        id: pane
        required property bool chosen
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.fillHeight: true
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl

        function reveal(index) {
            Qt.callLater(function() {
                if (index === 0) items.positionViewAtBeginning()
                else if (index < items.count) items.positionViewAtIndex(index, ListView.Contain)
            })
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            color: blaze.themeBgInput
            border.color: blaze.themeBorder
            radius: blaze.themeRadiusSmall
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth + 1
            spacing: 0
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 35
                color: blaze.themeBgCardAlt
                PackText {
                    anchors.centerIn: parent
                    font.pixelSize: picker.compact ? 12 : 14
                    text: pane.chosen ? "Selected" : "Available"
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: blaze.themeBorderStrong
                }
            }
            ListView {
                id: items
                objectName: pane.chosen ? "selectedPacks" : "availablePacks"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 1
                model: pane.chosen ? selected : available
                clip: true
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Item {
                    id: entry
                    required property int index
                    required property string fileName
                    readonly property var info: picker.viewer.packInfo(fileName)
                    readonly property string title: fileName.replace(/§[0-9a-fklmnorx]/gi, "").replace(/\.zip$/i, "")
                    readonly property bool highlighted: hover.hovered || activeFocus
                    width: items.width - (items.contentHeight > items.height ? 10 : 0)
                    height: picker.rowHeight
                    clip: true
                    activeFocusOnTab: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: title
                    Accessible.description: packDescription.text
                    HoverHandler { id: hover }
                    TapHandler { onTapped: entry.forceActiveFocus() }
                    Keys.onPressed: function(event) {
                        var key = event.key
                        if ((pane.chosen && key === Qt.Key_Left) || (!pane.chosen && key === Qt.Key_Right)
                                || key === Qt.Key_Return || key === Qt.Key_Space) {
                            event.accepted = true
                            picker.transfer(pane.chosen, index)
                        } else if (pane.chosen && (key === Qt.Key_Up || key === Qt.Key_Down)) {
                            event.accepted = true
                            picker.reorder(index, key === Qt.Key_Up ? -1 : 1)
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        color: entry.highlighted ? blaze.themeBgCardHover : "transparent"
                        border.color: entry.highlighted ? blaze.accentBright : "transparent"
                        radius: blaze.themeRadiusSmall
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 10
                        Item {
                            Layout.preferredWidth: picker.iconSide
                            Layout.preferredHeight: picker.iconSide
                            Image {
                                anchors.fill: parent
                                source: entry.info.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                fillMode: Image.PreserveAspectFit
                                smooth: false
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: entry.highlighted
                                color: "#b0000000"
                                PackArrow {
                                    objectName: "addPack"
                                    visible: !pane.chosen
                                    anchors.fill: parent
                                    direction: "right"
                                    hint: "Add to selected"
                                    onTriggered: picker.transfer(false, entry.index)
                                }
                                PackArrow {
                                    objectName: "removePack"
                                    visible: pane.chosen
                                    width: parent.width / 2
                                    height: parent.height
                                    direction: "left"
                                    hint: "Remove from selected"
                                    onTriggered: picker.transfer(true, entry.index)
                                }
                                PackArrow {
                                    objectName: "raisePack"
                                    visible: pane.chosen && entry.index > 0
                                    anchors.right: parent.right
                                    width: parent.width / 2
                                    height: parent.height / 2
                                    direction: "up"
                                    hint: "Move up"
                                    onTriggered: picker.reorder(entry.index, -1)
                                }
                                PackArrow {
                                    objectName: "lowerPack"
                                    visible: pane.chosen && entry.index + 1 < selected.count
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    width: parent.width / 2
                                    height: parent.height / 2
                                    direction: "down"
                                    hint: "Move down"
                                    onTriggered: picker.reorder(entry.index, 1)
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            spacing: 4
                            PackText {
                                Layout.fillWidth: true
                                font.pixelSize: picker.compact ? 10 : 11
                                text: entry.title
                            }
                            PackText {
                                id: packDescription
                                Layout.fillWidth: true
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: picker.compact ? 11 : 12
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                text: entry.info.description || entry.fileName
                            }
                            HoverHandler { id: textHover }
                            ToolTip.visible: textHover.hovered && (packDescription.truncated || entry.title.length > 24)
                            ToolTip.delay: 450
                            ToolTip.text: entry.fileName
                        }
                    }
                }
                footer: pane.chosen ? defaultPack : null
                PackText {
                    visible: !pane.chosen && !items.count
                    anchors.centerIn: parent
                    width: parent.width - 16
                    color: blaze.themeTextMuted
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    text: picker.viewer.installedPacks.length ? "All packs selected" : "No packs installed"
                }
            }
        }
        Component {
            id: defaultPack
            RowLayout {
                width: items.width - 10
                height: picker.rowHeight
                spacing: 10
                Image {
                    Layout.leftMargin: 6
                    Layout.preferredWidth: picker.iconSide
                    Layout.preferredHeight: picker.iconSide
                    source: "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                    smooth: false
                    fillMode: Image.PreserveAspectFit
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    spacing: 4
                    PackText { text: "Default"; font.pixelSize: 11 }
                    PackText {
                        Layout.fillWidth: true
                        text: "Minecraft’s built-in resources"
                        font.family: blaze.uiFontFamily
                        color: blaze.themeTextMuted
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                    }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10
        Item {
            Layout.fillWidth: true
            implicitHeight: 34
            PackText {
                anchors.centerIn: parent
                text: "Select Resource Packs"
                font.pixelSize: picker.compact ? 14 : 16
            }
            TactileButton {
                objectName: "cancelPacks"
                text: ""
                iconKind: "close"
                anchors.right: parent.right
                variant: "ghost"
                implicitHeight: 32
                ToolTip.visible: isHovered
                ToolTip.text: "Cancel"
                onClicked: picker.close()
            }
        }
        PackText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: "Higher packs take priority. Changes apply only to this preview."
            font.family: blaze.uiFontFamily
            font.pixelSize: 13
            wrapMode: Text.WordWrap
            color: blaze.themeTextSecondary
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12
            PackPane { id: leftPane; chosen: false }
            PackPane { id: rightPane; chosen: true }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            PackText {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                text: picker.viewer.schematicMeta.skippedPacks && picker.viewer.schematicMeta.skippedPacks.length
                      ? "Skipped: " + picker.viewer.schematicMeta.skippedPacks.join(", ")
                      : picker.mode === "instance" ? "Using instance packs" : !selected.count ? "Vanilla" : selected.count + " selected"
            }
            TactileButton {
                objectName: "useInstancePacks"
                text: "Use instance packs"
                variant: "link"
                fontSize: 10
                enabledButton: picker.mode !== "instance"
                onClicked: picker.populate(picker.viewer.activePacks, "instance")
            }
            TactileButton {
                objectName: "clearPacks"
                text: "Clear all"
                variant: "link"
                fontSize: 10
                enabledButton: selected.count > 0
                onClicked: picker.populate([], "vanilla")
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            TactileButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 40
                variant: "ghost"
                text: "Open Pack Folder"
                fontSize: picker.compact ? 10 : 12
                onClicked: {
                    picker.folderOpened = true
                    blaze.openInstanceSubfolder("resourcepacks")
                }
            }
            TactileButton {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 40
                objectName: "applyPacks"
                variant: "primary"
                text: "Done"
                fontSize: 12
                onClicked: {
                    picker.viewer.applyPacks(picker.mode, picker.selectedNames())
                    picker.close()
                }
            }
        }
    }
}
