import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Rectangle {
    id: root
    color: blaze.themeBgPage

    property bool uploadAsSlim: blaze.activeSkinSlim
    property real previewYaw: 0
    property real dragStartX: 0
    property real dragStartYaw: 0
    property bool savedExpanded: true
    property bool defaultsExpanded: true
    property bool capesExpanded: true

    Loader {
        id: skinPngDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerSkinDlg
                FileDialog {
                    id: innerSkinDlg
                    title: "Select Minecraft Skin (.png)"
                    nameFilters: ["Minecraft Skin PNG (*.png)"]
                    onAccepted: {
                        blaze.uploadAndEquipSkin(selectedFile.toString(), root.uploadAsSlim)
                        Qt.callLater(function() { skinPngDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { skinPngDlg.active = false })
                }
            }
        }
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
                Layout.alignment: Qt.AlignVCenter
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
                Layout.alignment: Qt.AlignVCenter
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sh.toggled()
        }
    }

    // Beveled OreUI 3D Portrait Skin Card (HoverHandler prevents child delete button from stealing hover!)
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
        color: blaze.themeBgFrame
        clip: true

        HoverHandler { id: cardHover }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: cardHover.hovered ? blaze.themeBgCardHover : "#171A24"
            border.width: scard.isActive ? 2 : 1
            border.color: scard.isActive
                          ? blaze.accentBright
                          : (cardHover.hovered ? "#3E465E" : blaze.themeBorder)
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
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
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
                    color: scard.isActive ? "#FFB875" : blaze.themeTextSecondary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    font.hintingPreference: Font.PreferFullHinting
                    elide: Text.ElideRight
                    width: parent.width - 14
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // Main card click selects skin
        MouseArea {
            anchors.fill: parent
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
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: blaze.accentBright
                border.color: blaze.accentSoft
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 10
                    height: 8
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = "#080604"
                        ctx.fillRect(0, 4, 2, 2)
                        ctx.fillRect(2, 6, 2, 2)
                        ctx.fillRect(4, 4, 2, 2)
                        ctx.fillRect(6, 2, 2, 2)
                        ctx.fillRect(8, 0, 2, 2)
                    }
                }
            }
        }

        // Reliable Remove Button in Top-Left for ANY Saved Wardrobe Skin (stays visible while hovered!)
        Rectangle {
            id: removeBadge
            visible: scard.isRemovable && cardHover.hovered
            z: 5
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 8
            width: 26
            height: 26
            color: blaze.themeBgFrame

            HoverHandler { id: delHover }

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: delHover.hovered ? "#C62D39" : "#181B25"
                border.color: delHover.hovered ? "#FF828C" : blaze.themeBorderStrong
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = "#FFFFFF"
                        ctx.fillRect(1, 1, 2, 2)
                        ctx.fillRect(7, 1, 2, 2)
                        ctx.fillRect(3, 3, 4, 4)
                        ctx.fillRect(1, 7, 2, 2)
                        ctx.fillRect(7, 7, 2, 2)
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: scard.deleteSkin()
            }

            ToolTip.visible: delHover.hovered
            ToolTip.delay: 200
            ToolTip.text: "Remove skin"
        }
    }

    // Beveled OreUI 3D Portrait Cape Card (matches SkinPortraitCard proportions & styling)
    component CapePortraitCard: Rectangle {
        id: ccard
        property string capeName: "Cape"
        property string portraitSource: ""
        property bool isActive: false
        property bool isNoneCard: false
        signal selectCape()

        width: 152
        height: 204
        color: blaze.themeBgFrame
        clip: true

        HoverHandler { id: capeCardHover }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: capeCardHover.hovered ? blaze.themeBgCardHover : "#171A24"
            border.width: ccard.isActive ? 2 : 1
            border.color: ccard.isActive
                          ? blaze.accentBright
                          : (capeCardHover.hovered ? "#3E465E" : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 100 } }

            // Top bevel highlight strip
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 2
                color: ccard.isActive ? "#FFB87A" : "#242A3A"
            }

            // Soft spotlight gradient behind 3D cape
            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                gradient: Gradient {
                    GradientStop { position: 0.0; color: ccard.isActive ? "#1EFF8A24" : "#0AFFFFFF" }
                    GradientStop { position: 0.65; color: "#00000000" }
                    GradientStop { position: 1.0; color: "#33000000" }
                }
            }

            // 3D Shaded Angled Cape Portrait (for owned capes)
            Image {
                visible: !ccard.isNoneCard && ccard.portraitSource.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 22
                width: 142
                height: 174
                source: ccard.portraitSource
                fillMode: Image.PreserveAspectFit
                smooth: true
                cache: false
            }

            // Minimal pixel cape-off emblem for "No cape" card (matches Add skin card aesthetic)
            ColumnLayout {
                visible: ccard.isNoneCard
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -12
                spacing: 10

                Canvas {
                    Layout.alignment: Qt.AlignHCenter
                    width: 44
                    height: 60
                    property bool act: ccard.isActive
                    onActChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        // Subtle pixel outline of a cape slab
                        ctx.strokeStyle = act ? "#FF9A3D" : "#4A536B"
                        ctx.lineWidth = 2
                        ctx.strokeRect(7, 5, 30, 50)
                        ctx.fillStyle = act ? "#1EFF8A24" : "#121621"
                        ctx.fillRect(8, 6, 28, 48)
                        // Pixel diagonal slash across center
                        ctx.fillStyle = act ? "#FFB875" : "#6F7890"
                        for (var i = 0; i < 12; ++i) {
                            ctx.fillRect(10 + i * 2, 18 + i * 2, 3, 3)
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: ccard.isActive ? "Active" : "Unequip cape"
                    color: ccard.isActive ? blaze.accentSoft : "#828A9E"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                }
            }

            // Crisp Bottom Name Plate inside every cape card
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: ccard.isActive ? 2 : 1
                height: 26
                color: ccard.isActive ? "#291A10" : "#11131A"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: ccard.isActive ? "#66FF8A24" : "#232838"
                }

                Text {
                    anchors.centerIn: parent
                    text: ccard.capeName
                    color: ccard.isActive ? "#FFB875" : blaze.themeTextSecondary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    font.hintingPreference: Font.PreferFullHinting
                    elide: Text.ElideRight
                    width: parent.width - 14
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // Main card click selects cape
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: ccard.selectCape()
        }

        // Sharp Voxel Equipped Checkmark Badge in Top-Right
        Rectangle {
            visible: ccard.isActive
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 8
            width: 24
            height: 24
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusControl
                color: blaze.accentBright
                border.color: blaze.accentSoft
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 10
                    height: 8
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = "#080604"
                        ctx.fillRect(0, 4, 2, 2)
                        ctx.fillRect(2, 6, 2, 2)
                        ctx.fillRect(4, 4, 2, 2)
                        ctx.fillRect(6, 2, 2, 2)
                        ctx.fillRect(8, 0, 2, 2)
                    }
                }
            }
        }

        ToolTip.visible: capeCardHover.hovered && !ccard.isNoneCard
        ToolTip.delay: 450
        ToolTip.text: ccard.capeName
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 28
        anchors.rightMargin: 24
        anchors.topMargin: 20
        anchors.bottomMargin: 20
        spacing: 28

        // =====================================================================
        // 1. LEFT STUDIO STAGE (In-Game Nametag + 3D Character + View Toggle)
        // =====================================================================
        ColumnLayout {
            Layout.preferredWidth: 292
            Layout.fillHeight: true
            spacing: 10

            Text {
                text: "Skin selector"
                color: blaze.themeTextPrimary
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
                    color: blaze.themeTextPrimary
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

            TactileButton {
                Layout.alignment: Qt.AlignHCenter
                text: Math.abs(root.previewYaw % 360) > 90 ? "View Front" : "View Back"
                variant: "ghost"
                fontSize: 11
                implicitWidth: 140
                implicitHeight: 38
                onClicked: {
                    root.previewYaw = (Math.abs(root.previewYaw % 360) > 90) ? 0 : 180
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

                        // [+ Add skin / PNG or Username] Beveled Card
                        Rectangle {
                            width: 152
                            height: 204
                            color: blaze.themeBgFrame

                            HoverHandler { id: addCardHover }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: (addCardHover.hovered || pngDrop.containsDrag) ? blaze.themeBgCardHover : blaze.themeBgCard
                                border.width: pngDrop.containsDrag ? 2 : 1
                                border.color: pngDrop.containsDrag
                                              ? blaze.accentBright
                                              : (addCardHover.hovered ? "#404963" : "#282E3F")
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

                                Canvas {
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 18
                                    height: 18
                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = blaze.accentBright
                                        ctx.fillRect(8, 2, 2, 14)
                                        ctx.fillRect(2, 8, 14, 2)
                                    }
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "Add skin"
                                    color: blaze.themeTextPrimary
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
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: addSkinModal.open()
                            }
                        }

                        Repeater {
                            model: blaze.skinWardrobe
                            delegate: SkinPortraitCard {
                                skinName: modelData.name
                                portraitSource: modelData.portraitUrl
                                isActive: modelData.source === blaze.activeSkinPath
                                isRemovable: !blaze.skinPending && modelData.id !== "__active_profile__"
                                onSelectSkin: {
                                    root.uploadAsSlim = Boolean(modelData.slim)
                                    blaze.equipWardrobeSkin(modelData.pngPath, Boolean(modelData.slim))
                                }
                                onDeleteSkin: blaze.removeWardrobeSkin(modelData.id)
                            }
                        }
                    }
                }

                // SECTION 2: OFFICIAL MINECRAFT DEFAULT SKINS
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
                                isActive: modelData.source === blaze.activeSkinPath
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
                        RowLayout {
                            visible: blaze.skinsBusy
                            spacing: 6
                            BlazeSpinner { size: 22; running: blaze.skinsBusy }
                            Text {
                                text: "Syncing..."
                                color: blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                            }
                        }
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

                        CapePortraitCard {
                            capeName: "No cape"
                            isNoneCard: true
                            isActive: blaze.activeCapeId.length === 0
                            onSelectCape: {
                                root.previewYaw = 180
                                if (blaze.activeCapeId.length > 0) blaze.equipCape("")
                            }
                        }

                        Repeater {
                            model: blaze.ownedCapes
                            delegate: CapePortraitCard {
                                capeName: modelData.alias
                                portraitSource: modelData.portraitUrl || ""
                                isActive: modelData.id === blaze.activeCapeId
                                onSelectCape: {
                                    root.previewYaw = 180
                                    if (!isActive) blaze.equipCape(modelData.id)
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

        contentItem: ColumnLayout {
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Add or Import Skin"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    ToolTip.visible: isHovered
                    ToolTip.delay: 300
                    ToolTip.text: "Close"
                    onClicked: addSkinModal.close()
                }
            }

            Text {
                text: "ARM MODEL"
                color: blaze.themeTextMuted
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

            Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeBorder }

            Text {
                text: "IMPORT BY MINECRAFT USERNAME"
                color: blaze.themeTextMuted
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
                    placeholderTextColor: blaze.themeTextDim
                    color: blaze.themeTextPrimary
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
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput
                            border.color: mcNameInput.activeFocus ? blaze.accentBright : blaze.themeBorder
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
