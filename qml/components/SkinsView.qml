import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: root
    color: "#121317"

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

    // Collapsible Section Header (matches Modrinth's `^ Saved skins` / `^ Default skins`)
    component SectionHeader: Item {
        id: sh
        property string title: ""
        property bool expanded: true
        signal toggled()

        Layout.fillWidth: true
        implicitHeight: 30

        RowLayout {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Canvas {
                width: 12
                height: 12
                property bool exp: sh.expanded
                onExpChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = "#AEB5C6"
                    ctx.lineWidth = 1.8
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    if (exp) {
                        ctx.moveTo(2, 8); ctx.lineTo(6, 4); ctx.lineTo(10, 8)
                    } else {
                        ctx.moveTo(2, 4); ctx.lineTo(6, 8); ctx.lineTo(10, 4)
                    }
                    ctx.stroke()
                }
            }

            Text {
                text: sh.title
                color: "#EAECEF"
                font.family: "Segoe UI"
                font.pixelSize: 15
                font.weight: Font.Bold
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sh.toggled()
        }
    }

    // Modrinth-Caliber 3D Portrait Skin Card
    component SkinPortraitCard: Rectangle {
        id: scard
        property string skinName: "Steve"
        property string portraitSource: ""
        property bool isActive: false
        property bool isRemovable: false
        signal selectSkin()
        signal deleteSkin()

        width: 154
        height: 204
        radius: 14
        color: cardHover.containsMouse ? "#20232E" : "#181A22"
        border.width: isActive ? 2 : 1
        border.color: isActive
                      ? "#E8EAEE"
                      : (cardHover.containsMouse ? "#383E50" : "#252936")
        clip: true
        Behavior on color { ColorAnimation { duration: 120 } }

        // Soft top spotlight inside portrait card
        Rectangle {
            anchors.fill: parent
            radius: 14
            gradient: Gradient {
                GradientStop { position: 0.0; color: scard.isActive ? "#18FFFFFF" : "#0AFFFFFF" }
                GradientStop { position: 0.65; color: "#00000000" }
                GradientStop { position: 1.0; color: "#28000000" }
            }
        }

        // 3D Shaded Upper-Body Portrait Image (with 3D Crown/Hat & Jacket!)
        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -4
            width: 150
            height: 184
            source: scard.portraitSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            cache: false
        }

        // Subtle name label on hover at bottom
        Rectangle {
            visible: cardHover.containsMouse
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 30
            color: "#CC101217"

            Text {
                anchors.centerIn: parent
                text: scard.skinName
                color: "#F4F5F8"
                font.pixelSize: 12
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                width: parent.width - 16
                horizontalAlignment: Text.AlignHCenter
            }
        }

        MouseArea {
            id: cardHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: scard.selectSkin()
        }

        // Crisp White Active Checkmark Circle in Top-Right (exact Modrinth polish!)
        Rectangle {
            visible: scard.isActive
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 10
            width: 24
            height: 24
            radius: 12
            color: "#F4F5F8"

            Canvas {
                anchors.centerIn: parent
                width: 12
                height: 12
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = "#111318"
                    ctx.lineWidth = 2.2
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    ctx.moveTo(2, 6.5)
                    ctx.lineTo(5, 9.5)
                    ctx.lineTo(10, 3)
                    ctx.stroke()
                }
            }
        }

        // Subtle Remove Button on Hover for Saved Wardrobe Skins
        Rectangle {
            visible: scard.isRemovable && cardHover.containsMouse && !scard.isActive
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 8
            width: 24
            height: 24
            radius: 7
            color: delHover.containsMouse ? "#DC3E4B" : "#CC14161D"
            border.color: "#363B4B"
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: "x"
                color: "#FFFFFF"
                font.pixelSize: 12
                font.weight: Font.Bold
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
        anchors.topMargin: 22
        anchors.bottomMargin: 20
        spacing: 28

        // =====================================================================
        // 1. LEFT BORDERLESS STUDIO STAGE (Nametag + 3D Character + Edit Skin)
        // =====================================================================
        ColumnLayout {
            Layout.preferredWidth: 290
            Layout.fillHeight: true
            spacing: 10

            Text {
                text: "Skin selector"
                color: "#F4F5F8"
                font.family: "Segoe UI"
                font.pixelSize: 22
                font.weight: Font.Bold
            }

            Item { Layout.preferredHeight: 6 }

            // Authentic In-Game Minecraft Translucent Nametag Plate above character!
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: Math.min(260, nametagTxt.implicitWidth + 24)
                implicitHeight: 30
                radius: 5
                color: "#7A000000"
                border.color: "#22FFFFFF"
                border.width: 1

                Text {
                    id: nametagTxt
                    anchors.centerIn: parent
                    text: blaze.accountName
                    color: "#EAECEF"
                    font.family: "Consolas"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                }
            }

            // Clean Studio 3D Character Stage (no grass blocks, soft shadow, 2nd layer crown/jacket!)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                HeroViewport {
                    id: studioViewport
                    anchors.fill: parent
                    studioMode: true
                    skinPath: blaze.activeSkinPath
                    capePath: blaze.activeCapePath
                    slimArms: root.uploadAsSlim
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

            // Drag to rotate hint
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "Drag horizontally to rotate 360°"
                color: "#7D8496"
                font.pixelSize: 12
            }

            // Bottom Studio Controls Row
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                TactileButton {
                    text: "Add / Import Skin"
                    variant: "ghost"
                    cornerRadius: 9
                    implicitHeight: 36
                    onClicked: addSkinModal.open()
                }

                TactileButton {
                    text: Math.abs(root.previewYaw % 360) > 90 ? "View Front" : "View Back"
                    variant: "ghost"
                    cornerRadius: 9
                    implicitHeight: 36
                    onClicked: {
                        root.previewYaw = (Math.abs(root.previewYaw % 360) > 90) ? 0 : 180
                    }
                }
            }
        }

        // =====================================================================
        // 2. RIGHT SCROLLABLE GALLERY: SAVED SKINS, DEFAULT SKINS, OWNED CAPES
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

                // -------------------------------------------------------------
                // SECTION 1: SAVED SKINS (+ Drag & Drop Add Skin Card!)
                // -------------------------------------------------------------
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
                        spacing: 14

                        // Card 0: [+ Add skin / Drag and drop] (Exact Modrinth UX!)
                        Rectangle {
                            width: 154
                            height: 204
                            radius: 14
                            color: (addCardHover.containsMouse || pngDrop.containsDrag) ? "#212531" : "#181A22"
                            border.width: pngDrop.containsDrag ? 2 : 1
                            border.color: pngDrop.containsDrag
                                          ? "#FF8A24"
                                          : (addCardHover.containsMouse ? "#3A4052" : "#252936")
                            Behavior on color { ColorAnimation { duration: 120 } }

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
                                    color: "#EAECEF"
                                    font.family: "Segoe UI"
                                    font.pixelSize: 28
                                    font.weight: Font.Light
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "Add skin"
                                    color: "#F4F5F8"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "Drag and drop"
                                    color: "#7F8698"
                                    font.pixelSize: 11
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

                        // User's Saved Wardrobe Skins (3D Shaded Upper-Body Portraits!)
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

                // -------------------------------------------------------------
                // SECTION 2: DEFAULT SKINS (8 Rich Built-In 3D Portraits!)
                // -------------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    SectionHeader {
                        title: "Default skins"
                        expanded: root.defaultsExpanded
                        onToggled: root.defaultsExpanded = !root.defaultsExpanded
                    }

                    Flow {
                        visible: root.defaultsExpanded
                        Layout.fillWidth: true
                        spacing: 14

                        Repeater {
                            model: blaze.defaultSkins
                            delegate: SkinPortraitCard {
                                skinName: modelData.name
                                portraitSource: modelData.portraitUrl
                                isActive: blaze.activeSkinPath.endsWith("preset_" + modelData.id + ".png") ||
                                          (blaze.activeSkinPath.length === 0 && modelData.id === "steve")
                                isRemovable: false
                                onSelectSkin: {
                                    root.uploadAsSlim = Boolean(modelData.slim)
                                    blaze.equipPresetSkin(modelData.id)
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // SECTION 3: OWNED CAPES (Quick Equip / Unequip)
                // -------------------------------------------------------------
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
                            fontSize: 12
                            enabledButton: !blaze.skinsBusy
                            implicitHeight: 32
                            onClicked: blaze.refreshOwnedCapes()
                        }
                    }

                    Flow {
                        visible: root.capesExpanded
                        Layout.fillWidth: true
                        spacing: 12

                        // "No Cape" Card
                        Rectangle {
                            width: 154
                            height: 112
                            radius: 12
                            readonly property bool noneActive: blaze.activeCapeId.length === 0
                            color: "#181A22"
                            border.width: noneActive ? 2 : 1
                            border.color: noneActive ? "#E8EAEE" : "#252936"

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "No cape"
                                    color: "#F4F5F8"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: parent.parent.noneActive ? "Equipped" : "Click to unequip"
                                    color: "#7F8698"
                                    font.pixelSize: 11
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
                                width: 154
                                height: 112
                                radius: 12
                                color: "#181A22"
                                border.width: modelData.active ? 2 : 1
                                border.color: modelData.active ? "#E8EAEE" : "#252936"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 58
                                        radius: 4
                                        color: "#111319"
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
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: modelData.active ? "Active" : "Equip"
                                            color: modelData.active ? "#2AE86E" : "#FF9A3D"
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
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
    // SLEEK ADD / IMPORT SKIN MODAL (Upload PNG, Import by Username, Arm Model)
    // =========================================================================
    Popup {
        id: addSkinModal
        anchors.centerIn: Overlay.overlay
        width: 440
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        Overlay.modal: Rectangle { color: "#B807080B" }

        background: Rectangle {
            color: "#181A22"
            radius: 14
            border.color: "#2E3344"
            border.width: 1
        }

        contentItem: ColumnLayout {
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Add or Import Skin"
                    color: "#F4F5F8"
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: "Close"
                    variant: "ghost"
                    implicitHeight: 30
                    onClicked: addSkinModal.close()
                }
            }

            Text {
                text: "Arm Model"
                color: "#AEB5C6"
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TactileButton {
                    Layout.fillWidth: true
                    text: "Classic (4px Wide)"
                    variant: !root.uploadAsSlim ? "primary" : "ghost"
                    implicitHeight: 36
                    onClicked: root.uploadAsSlim = false
                }
                TactileButton {
                    Layout.fillWidth: true
                    text: "Slim (3px Thin)"
                    variant: root.uploadAsSlim ? "primary" : "ghost"
                    implicitHeight: 36
                    onClicked: root.uploadAsSlim = true
                }
            }

            TactileButton {
                Layout.fillWidth: true
                text: "Browse Skin File (.png)..."
                variant: "emerald"
                implicitHeight: 40
                onClicked: {
                    addSkinModal.close()
                    skinPngDlg.open()
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#262A38" }

            Text {
                text: "Or Import by Minecraft Java Username"
                color: "#AEB5C6"
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: mcNameInput
                    Layout.fillWidth: true
                    implicitHeight: 38
                    placeholderText: "Enter player username (e.g. Technoblade)..."
                    placeholderTextColor: "#656C7E"
                    color: "#F4F5F8"
                    font.pixelSize: 13
                    leftPadding: 12
                    onAccepted: {
                        if (text.trim().length > 0) {
                            blaze.importSkinFromUsername(text)
                            text = ""
                            addSkinModal.close()
                        }
                    }
                    background: Rectangle {
                        radius: 8
                        color: "#101217"
                        border.color: mcNameInput.activeFocus ? "#FF8A24" : "#2A2E3D"
                        border.width: 1
                    }
                }

                TactileButton {
                    text: "Fetch Skin"
                    variant: "primary"
                    enabledButton: mcNameInput.text.trim().length > 0
                    implicitHeight: 38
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
