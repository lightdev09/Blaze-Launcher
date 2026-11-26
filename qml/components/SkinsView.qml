import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: root
    color: "#0C0C12"

    property bool uploadAsSlim: blaze.activeSkinSlim
    property real previewYaw: 0
    property real dragStartX: 0
    property real dragStartYaw: 0

    FileDialog {
        id: skinPngDlg
        title: "Choose Minecraft Skin (.png, 64x64 or 64x32)"
        nameFilters: ["Minecraft Skin PNG (*.png)"]
        onAccepted: blaze.uploadAndEquipSkin(selectedFile.toString(), root.uploadAsSlim)
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 18

        // =====================================================================
        // LEFT COLUMN: LIVE 360-DEGREE 3D SKIN & CAPE PREVIEW + UPLOAD CONTROLS
        // =====================================================================
        Rectangle {
            Layout.preferredWidth: 340
            Layout.fillHeight: true
            radius: 2
            color: "#11111B"
            border.color: "#242438"
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: blaze.accountName
                        color: "#F4F4FC"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 15
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                    Text {
                        text: "Drag to rotate"
                        color: "#8585A4"
                        font.pixelSize: 11
                    }
                }

                // Interactive 4x MSAA 3D Viewport
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 2
                    color: "#090910"
                    border.color: "#2B274A"
                    border.width: 1
                    clip: true

                    HeroViewport {
                        id: skinViewport
                        anchors.fill: parent
                        skinPath: blaze.activeSkinPath
                        capePath: blaze.activeCapePath
                        slimArms: root.uploadAsSlim
                        showCape: blaze.activeCapePath.length > 0 || !blaze.hasAccount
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

                    // Quick Front / Back (Cape) camera angle buttons
                    RowLayout {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottomMargin: 10
                        spacing: 6

                        TactileButton {
                            text: "Front"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: root.previewYaw = 0
                        }
                        TactileButton {
                            text: "Back (Cape)"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: root.previewYaw = 180
                        }
                    }
                }

                // Arm Model Selector (Classic 4px Steve vs Slim 3px Alex)
                Text {
                    text: "ARM MODEL VARIANT"
                    color: "#9494B2"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.9
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    TactileButton {
                        Layout.fillWidth: true
                        text: "Classic (4px)"
                        variant: !root.uploadAsSlim ? "primary" : "ghost"
                        implicitHeight: 32
                        onClicked: root.uploadAsSlim = false
                    }
                    TactileButton {
                        Layout.fillWidth: true
                        text: "Slim (3px)"
                        variant: root.uploadAsSlim ? "primary" : "ghost"
                        implicitHeight: 32
                        onClicked: root.uploadAsSlim = true
                    }
                }

                TactileButton {
                    Layout.fillWidth: true
                    text: blaze.skinsBusy ? "Applying..." : "Choose & Equip Skin (.png)"
                    variant: "emerald"
                    pixelFont: true
                    fontSize: 11
                    enabledButton: !blaze.skinsBusy
                    implicitHeight: 38
                    onClicked: skinPngDlg.open()
                }
            }
        }

        // =====================================================================
        // RIGHT COLUMN: QUICK SKIN WARDROBE + OWNED CAPES EQUIPPER
        // =====================================================================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 14

            // 1. SKIN WARDROBE CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 2
                color: "#11111B"
                border.color: "#242438"
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Skin Wardrobe"
                                color: "#F4F4FC"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 15
                            }
                            Text {
                                text: "Quickly switch between saved skins or import any Java player's skin by username."
                                color: "#8888A4"
                                font.pixelSize: 12
                            }
                        }

                        TextField {
                            id: usernameSkinField
                            Layout.preferredWidth: 190
                            implicitHeight: 34
                            placeholderText: "Import by MC username..."
                            placeholderTextColor: "#62627E"
                            color: "#F4F4FC"
                            font.pixelSize: 12
                            leftPadding: 10
                            onAccepted: {
                                blaze.importSkinFromUsername(usernameSkinField.text)
                                usernameSkinField.text = ""
                            }
                            background: Rectangle {
                                radius: 2
                                color: "#090910"
                                border.color: usernameSkinField.activeFocus ? "#7C5CFF" : "#27273C"
                                border.width: 1
                            }
                        }

                        TactileButton {
                            text: "Import"
                            variant: "primary"
                            enabledButton: !blaze.skinsBusy && usernameSkinField.text.trim().length > 0
                            implicitHeight: 34
                            onClicked: {
                                blaze.importSkinFromUsername(usernameSkinField.text)
                                usernameSkinField.text = ""
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 2
                        color: "#090910"
                        border.color: "#202032"
                        border.width: 1

                        GridView {
                            id: wardrobeGrid
                            anchors.fill: parent
                            anchors.margins: 8
                            cellWidth: 196
                            cellHeight: 68
                            clip: true
                            model: blaze.skinWardrobe

                            delegate: Item {
                                width: wardrobeGrid.cellWidth
                                height: wardrobeGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 2
                                    color: "#13131F"
                                    border.color: "#28283E"
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        // Crisp 8x8 face crop from the skin PNG!
                                        Rectangle {
                                            Layout.preferredWidth: 36
                                            Layout.preferredHeight: 36
                                            radius: 2
                                            color: "#1E1E30"
                                            border.color: "#363652"
                                            border.width: 1
                                            clip: true

                                            Image {
                                                source: modelData.fileUrl
                                                smooth: false
                                                // Scale 64x64 skin by 4.5x so the 8x8 face at (8,8) fills 36x36!
                                                width: 288
                                                height: 288
                                                x: -36
                                                y: -36
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: modelData.name
                                                color: "#F4F4FC"
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: modelData.slim ? "Slim (3px)" : "Classic (4px)"
                                                color: "#8888A4"
                                                font.pixelSize: 10
                                            }
                                        }

                                        TactileButton {
                                            text: "Equip"
                                            variant: "primary"
                                            fontSize: 10
                                            enabledButton: !blaze.skinsBusy
                                            implicitWidth: 52
                                            implicitHeight: 26
                                            onClicked: {
                                                root.uploadAsSlim = Boolean(modelData.slim)
                                                blaze.equipWardrobeSkin(modelData.pngPath, Boolean(modelData.slim))
                                            }
                                        }

                                        TactileButton {
                                            text: "X"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitWidth: 24
                                            implicitHeight: 26
                                            onClicked: blaze.removeWardrobeSkin(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: blaze.skinWardrobe.length === 0
                            anchors.centerIn: parent
                            width: parent.width - 36
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: "Your Skin Wardrobe is empty. Click 'Choose & Equip Skin (.png)' or type any Minecraft username above to save skins for instant switching."
                            color: "#7E7E9A"
                            font.pixelSize: 12
                        }
                    }
                }
            }

            // 2. OWNED CAPES EQUIPPER CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 210
                radius: 2
                color: "#11111B"
                border.color: "#242438"
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Owned Capes (" + blaze.ownedCapes.length + ")"
                                color: "#F4F4FC"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 14
                            }
                            Text {
                                text: "Equip or unequip official capes owned by your Microsoft Minecraft account."
                                color: "#8888A4"
                                font.pixelSize: 12
                            }
                        }

                        TactileButton {
                            visible: blaze.activeCapeId.length > 0
                            text: "Unequip Cape"
                            variant: "ghost"
                            enabledButton: !blaze.skinsBusy
                            implicitHeight: 30
                            onClicked: blaze.equipCape("")
                        }

                        TactileButton {
                            text: "Sync Capes"
                            variant: "ghost"
                            enabledButton: !blaze.skinsBusy
                            implicitHeight: 30
                            onClicked: blaze.refreshOwnedCapes()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 2
                        color: "#090910"
                        border.color: "#202032"
                        border.width: 1

                        ListView {
                            id: capesList
                            visible: blaze.ownedCapes.length > 0
                            anchors.fill: parent
                            anchors.margins: 8
                            orientation: ListView.Horizontal
                            spacing: 8
                            clip: true
                            model: blaze.ownedCapes

                            delegate: Rectangle {
                                width: 176
                                height: capesList.height
                                radius: 2
                                color: modelData.active ? "#1D1838" : "#13131F"
                                border.color: modelData.active ? "#7C5CFF" : "#28283E"
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 10

                                    // Crisp front 10x16 crop from the 64x32 Cape PNG!
                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 54
                                        radius: 2
                                        color: "#1A1A2B"
                                        border.color: "#343450"
                                        border.width: 1
                                        clip: true

                                        Image {
                                            visible: (modelData.fileUrl || "").length > 0
                                            source: modelData.fileUrl || ""
                                            smooth: false
                                            width: 218
                                            height: 109
                                            x: -3
                                            y: -3
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            text: modelData.alias
                                            color: "#F4F4FC"
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        TactileButton {
                                            text: modelData.active ? "Equipped" : "Equip"
                                            variant: modelData.active ? "emerald" : "primary"
                                            fontSize: 10
                                            enabledButton: !blaze.skinsBusy && !modelData.active
                                            implicitHeight: 26
                                            Layout.fillWidth: true
                                            onClicked: {
                                                root.previewYaw = 180
                                                blaze.equipCape(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: blaze.ownedCapes.length === 0
                            anchors.centerIn: parent
                            width: parent.width - 36
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: blaze.accountType === "Microsoft Account"
                                  ? "No owned capes reported on this Microsoft account yet (click 'Sync Capes' to refresh)."
                                  : "Sign in with a Microsoft Minecraft account to view and equip your owned Mojang capes."
                            color: "#7E7E9A"
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }
}
