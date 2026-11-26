import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: root
    color: "#111318"

    property bool uploadAsSlim: blaze.activeSkinSlim
    property real previewYaw: 0
    property real dragStartX: 0
    property real dragStartYaw: 0
    property bool savedExpanded: true
    property bool defaultsExpanded: true
    property bool capesExpanded: true

    FileDialog {
        id: skinPngDlg
        title: "Select Minecraft Skin (.png)"
        nameFilters: ["Minecraft Skin PNG (*.png)"]
        onAccepted: blaze.uploadAndEquipSkin(selectedFile.toString(), root.uploadAsSlim)
    }

    // Collapsible OreUI Pixel Section Header
    component SectionHeader: Item {
        id: sh
        property string title: ""
        property bool expanded: true
        signal toggled()

        Layout.fillWidth: true
        implicitHeight: 30

        RowLayout {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9

            Canvas {
                width: 12
                height: 8
                property bool exp: sh.expanded
                onExpChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.fillStyle = "#B8C0D4"
                    if (exp) {
                        ctx.fillRect(1, 5, 2, 2); ctx.fillRect(3, 3, 2, 2); ctx.fillRect(5, 1, 2, 2)
                        ctx.fillRect(7, 3, 2, 2); ctx.fillRect(9, 5, 2, 2)
                    } else {
                        ctx.fillRect(1, 1, 2, 2); ctx.fillRect(3, 3, 2, 2); ctx.fillRect(5, 5, 2, 2)
                        ctx.fillRect(7, 3, 2, 2); ctx.fillRect(9, 1, 2, 2)
                    }
                }
            }

            Text {
                text: sh.title
                color: "#F0F2F7"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 14
                font.weight: Font.Normal
                font.hintingPreference: Font.PreferFullHinting
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sh.toggled()
        }
    }

    // Beveled OreUI 3D Portrait Skin Card
    component SkinPortraitCard: Rectangle {
        id: scard
        property string skinName: "Steve"
        property string portraitSource: ""
        property bool isActive: false
        property bool isRemovable: false
        signal selectSkin()
        signal deleteSkin()

        width: 152
        height: 204
        color: "#050608"
        clip: true

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: cardHover.containsMouse ? "#1F2432" : "#171A24"
            border.width: scard.isActive ? 2 : 1
            border.color: scard.isActive
                          ? "#FF8A24"
                          : (cardHover.containsMouse ? "#3E465E" : "#272C3D")
            Behavior on color { ColorAnimation { duration: 100 } }

            // Top bevel highlight strip
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 2
                color: scard.isActive ? "#FFB87A" : "#242A3A"
            }

            // Soft spotlight gradient behind 3D upper-body character
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                gradient: Gradient {
                    GradientStop { position: 0.0; color: scard.isActive ? "#1EFF8A24" : "#0AFFFFFF" }
                    GradientStop { position: 0.65; color: "#00000000" }
                    GradientStop { position: 1.0; color: "#33000000" }
                }
            }

            // 3D Shaded Upper-Body Official Skin Portrait
            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 22
                width: 142
                height: 174
                source: scard.portraitSource
                fillMode: Image.PreserveAspectFit
                smooth: true
                cache: false
            }

            // Crisp Bottom Name Plate inside every card
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: scard.isActive ? 2 : 1
                height: 26
                color: scard.isActive ? "#291A10" : "#11131A"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: scard.isActive ? "#66FF8A24" : "#232838"
                }

                Text {
                    anchors.centerIn: parent
                    text: scard.skinName
                    color: scard.isActive ? "#FFB875" : "#D6DCEB"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    font.hintingPreference: Font.PreferFullHinting
                    elide: Text.ElideRight
                    width: parent.width - 14
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        MouseArea {
            id: cardHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: scard.selectSkin()
        }

        // Sharp Voxel Equipped Checkmark Badge in Top-Right
        Rectangle {
            visible: scard.isActive
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 8
            width: 24
            height: 24
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#FF8A24"
                border.color: "#FFD0A3"
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 12
                    height: 10
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = "#080604"
                        ctx.fillRect(1, 5, 2, 2)
                        ctx.fillRect(3, 7, 2, 2)
                        ctx.fillRect(5, 5, 2, 2)
                        ctx.fillRect(7, 3, 2, 2)
                        ctx.fillRect(9, 1, 2, 2)
                    }
                }
            }
        }

        // Remove Button on Hover for Saved Wardrobe Skins
        Rectangle {
            visible: scard.isRemovable && cardHover.containsMouse && !scard.isActive
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 8
            width: 24
            height: 24
            color: "#050608"

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: delHover.containsMouse ? "#C62D39" : "#181B25"
                border.color: "#3A4156"
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "X"
                    color: "#FFFFFF"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                }
            }

            MouseArea {
                id: delHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: scard.deleteSkin()
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 28
        anchors.rightMargin: 24
        anchors.topMargin: 20
        anchors.bottomMargin: 20
        spacing: 28

        // =====================================================================
        // 1. LEFT STUDIO STAGE (In-Game Nametag + 3D Character + Quick Controls)
        // =====================================================================
        ColumnLayout {
            Layout.preferredWidth: 292
            Layout.fillHeight: true
            spacing: 10

            Text {
                text: "Skin selector"
                color: "#F4F5F8"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 18
                font.weight: Font.Normal
                font.hintingPreference: Font.PreferFullHinting
            }

            Item { Layout.preferredHeight: 4 }

            // Authentic In-Game Minecraft Nametag Plate above 3D Player
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: Math.min(264, nametagTxt.implicitWidth + 24)
                implicitHeight: 30
                color: "#8A000000"
                border.color: "#26FFFFFF"
                border.width: 1

                Text {
                    id: nametagTxt
                    anchors.centerIn: parent
                    text: blaze.accountName
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 13
                    font.hintingPreference: Font.PreferFullHinting
                    elide: Text.ElideRight
                    width: Math.min(238, implicitWidth)
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Seamless OpenGL 3D Character Stage
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                HeroViewport {
                    id: studioViewport
                    anchors.fill: parent
                    studioMode: true
                    skinPath: blaze.activeSkinPath
                    capePath: blaze.activeCapePath
                    slimArms: blaze.activeSkinSlim
                    showCape: blaze.activeCapePath.length > 0
                    yawOffset: root.previewYaw
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: function(mouse) {
                        root.dragStartX = mouse.x
                        root.dragStartYaw = root.previewYaw
                    }
                    onPositionChanged: function(mouse) {
                        if (pressed) {
                            root.previewYaw = root.dragStartYaw + (mouse.x - root.dragStartX) * 0.85
                        }
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Drag horizontally to rotate 360°"
                color: "#828A9E"
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                TactileButton {
                    text: "Add / Import"
                    variant: "primary"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: addSkinModal.open()
                }

                TactileButton {
                    text: Math.abs(root.previewYaw % 360) > 90 ? "View Front" : "View Back"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: {
                        root.previewYaw = (Math.abs(root.previewYaw % 360) > 90) ? 0 : 180
                    }
                }
            }
        }

        // =====================================================================
        // 2. RIGHT SCROLLABLE GALLERY: SAVED SKINS, OFFICIAL DEFAULT SKINS, CAPES
        // =====================================================================
        ScrollView {
            id: galleryScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: galleryScroll.availableWidth - 16
                spacing: 20

                // SECTION 1: SAVED SKINS
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    SectionHeader {
                        title: "Saved skins"
                        expanded: root.savedExpanded
                        onToggled: root.savedExpanded = !root.savedExpanded
                    }

                    Flow {
                        visible: root.savedExpanded
                        Layout.fillWidth: true
                        spacing: 12

                        // [+ Add skin / Drag and drop] Beveled Card
                        Rectangle {
                            width: 152
                            height: 204
                            color: "#050608"

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                color: (addCardHover.containsMouse || pngDrop.containsDrag) ? "#212636" : "#161922"
                                border.width: pngDrop.containsDrag ? 2 : 1
                                border.color: pngDrop.containsDrag
                                              ? "#FF8A24"
                                              : (addCardHover.containsMouse ? "#404963" : "#282E3F")
                            }

                            DropArea {
                                id: pngDrop
                                anchors.fill: parent
                                onDropped: function(drop) {
                                    if (drop.hasUrls && drop.urls.length > 0) {
                                        blaze.uploadAndEquipSkin(drop.urls[0].toString(), root.uploadAsSlim)
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 8

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "+"
                                    color: "#FF9838"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 22
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "Add skin"
                                    color: "#F4F5F8"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "PNG or Username"
                                    color: "#828A9E"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            MouseArea {
                                id: addCardHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: addSkinModal.open()
                            }
                        }

                        Repeater {
                            model: blaze.skinWardrobe
                            delegate: SkinPortraitCard {
                                skinName: modelData.name
                                portraitSource: modelData.portraitUrl
                                isActive: Boolean(modelData.active)
                                isRemovable: modelData.id !== "__active_profile__"
                                onSelectSkin: {
                                    root.uploadAsSlim = Boolean(modelData.slim)
                                    blaze.equipWardrobeSkin(modelData.pngPath, Boolean(modelData.slim))
                                }
                                onDeleteSkin: blaze.removeWardrobeSkin(modelData.id)
                            }
                        }
                    }
                }

                // SECTION 2: OFFICIAL MINECRAFT DEFAULT SKINS (All 9 Canonical Characters!)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    SectionHeader {
                        title: "Default skins (Official Minecraft)"
                        expanded: root.defaultsExpanded
                        onToggled: root.defaultsExpanded = !root.defaultsExpanded
                    }

                    Flow {
                        visible: root.defaultsExpanded
                        Layout.fillWidth: true
                        spacing: 12

                        Repeater {
                            model: blaze.defaultSkins
                            delegate: SkinPortraitCard {
                                skinName: modelData.name + (modelData.slim ? " (Slim)" : "")
                                portraitSource: modelData.portraitUrl
                                isActive: Boolean(modelData.active)
                                isRemovable: false
                                onSelectSkin: {
                                    root.uploadAsSlim = Boolean(modelData.slim)
                                    blaze.equipPresetSkin(modelData.id)
                                }
                            }
                        }
                    }
                }

                // SECTION 3: OWNED CAPES
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        SectionHeader {
                            title: "Owned capes (" + blaze.ownedCapes.length + ")"
                            expanded: root.capesExpanded
                            onToggled: root.capesExpanded = !root.capesExpanded
                        }
                        Item { Layout.fillWidth: true }
                        TactileButton {
                            text: "Sync Mojang Capes"
                            variant: "ghost"
                            fontSize: 11
                            enabledButton: !blaze.skinsBusy
                            implicitHeight: 34
                            onClicked: blaze.refreshOwnedCapes()
                        }
                    }

                    Flow {
                        visible: root.capesExpanded
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 152
                            height: 108
                            color: "#050608"
                            readonly property bool noneActive: blaze.activeCapeId.length === 0

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                color: "#171A24"
                                border.width: parent.noneActive ? 2 : 1
                                border.color: parent.noneActive ? "#FF8A24" : "#272C3D"
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 5
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "No cape"
                                    color: "#F4F5F8"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: parent.parent.noneActive ? "EQUIPPED" : "Click to unequip"
                                    color: parent.parent.noneActive ? "#FFB36B" : "#828A9E"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (!parent.noneActive) blaze.equipCape("")
                            }
                        }

                        Repeater {
                            model: blaze.ownedCapes
                            delegate: Rectangle {
                                width: 152
                                height: 108
                                color: "#050608"

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    color: "#171A24"
                                    border.width: modelData.active ? 2 : 1
                                    border.color: modelData.active ? "#FF8A24" : "#272C3D"
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 58
                                        color: "#0D0F15"
                                        border.color: "#272C3D"
                                        border.width: 1
                                        clip: true
                                        Image {
                                            visible: (modelData.fileUrl || "").length > 0
                                            source: modelData.fileUrl || ""
                                            smooth: false
                                            width: 230
                                            height: 115
                                            x: -4; y: -4
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Text {
                                            text: modelData.alias
                                            color: "#F4F5F8"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: modelData.active ? "ACTIVE" : "EQUIP"
                                            color: modelData.active ? "#2AE86E" : "#FF9A3D"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.previewYaw = 180
                                        if (!modelData.active) blaze.equipCape(modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }

                Item { implicitHeight: 24 }
            }
        }
    }

    // =========================================================================
    // BEVELED OREUI ADD / IMPORT SKIN MODAL
    // =========================================================================
    Popup {
        id: addSkinModal
        anchors.centerIn: Overlay.overlay
        width: 456
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: "#C0050608" }

        background: Rectangle {
            color: "#050608"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                color: "#161922"
                border.color: "#343B50"
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Add or Import Skin"
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "Close"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 32
                    onClicked: addSkinModal.close()
                }
            }

            Text {
                text: "ARM MODEL"
                color: "#9AA2B5"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    Layout.fillWidth: true
                    text: "Classic (4px)"
                    variant: !root.uploadAsSlim ? "primary" : "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: root.uploadAsSlim = false
                }
                TactileButton {
                    Layout.fillWidth: true
                    text: "Slim (3px)"
                    variant: root.uploadAsSlim ? "primary" : "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: root.uploadAsSlim = true
                }
            }

            TactileButton {
                Layout.fillWidth: true
                text: "Browse Skin File (.png)..."
                variant: "emerald"
                fontSize: 12
                implicitHeight: 42
                onClicked: {
                    addSkinModal.close()
                    skinPngDlg.open()
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#272C3D" }

            Text {
                text: "IMPORT BY MINECRAFT USERNAME"
                color: "#9AA2B5"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: mcNameInput
                    Layout.fillWidth: true
                    implicitHeight: 40
                    placeholderText: "Enter player username..."
                    placeholderTextColor: "#656C7E"
                    color: "#F4F5F8"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    onAccepted: {
                        if (text.trim().length > 0) {
                            blaze.importSkinFromUsername(text)
                            text = ""
                            addSkinModal.close()
                        }
                    }
                    background: Rectangle {
                        color: "#050608"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 2
                            color: "#0E1016"
                            border.color: mcNameInput.activeFocus ? "#FF8A24" : "#2A3042"
                            border.width: 1
                        }
                    }
                }

                TactileButton {
                    text: "Fetch"
                    variant: "primary"
                    fontSize: 11
                    enabledButton: mcNameInput.text.trim().length > 0
                    implicitHeight: 40
                    onClicked: {
                        blaze.importSkinFromUsername(mcNameInput.text)
                        mcNameInput.text = ""
                        addSkinModal.close()
                    }
                }
            }
        }
    }
}
