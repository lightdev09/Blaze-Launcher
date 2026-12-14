import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import BlazeLauncher

Item {
    id: panel
    objectName: "barAppearance"
    readonly property var saved: blaze.skinWardrobe
    readonly property var defaults: blaze.defaultSkins
    readonly property var capes: blaze.ownedCapes
    readonly property bool online: blaze.hasMicrosoftAccount
    readonly property bool busy: blaze.skinsBusy
    readonly property bool savingCape: blaze.capePending
    readonly property bool savingSkin: blaze.skinPending
    readonly property bool previewing: savingCape || savingSkin
    readonly property var currentSkin: saved.find(s => s.source === blaze.activeSkinPath)
                                       || defaults.find(s => s.source === blaze.activeSkinPath)
    readonly property var currentCape: capes.find(c => c.id === blaze.activeCapeId)
    property string page: saved.length ? "Saved" : "Defaults"
    property bool adding: false
    property bool slim: blaze.activeSkinSlim
    property real yaw: 0
    property string feedback: ""
    property bool failed: false

    function skinName(skin) {
        return blaze.privacyMode && skin.pngPath ? "Custom skin" : skin.name
    }

    function equip(entry) {
        if (!blaze.hasAccount) return
        if (page === "Capes") {
            if ((!busy || savingCape) && entry.id !== blaze.activeCapeId) blaze.equipCape(entry.id)
            return
        }
        if ((busy && !savingSkin) || entry.source === blaze.activeSkinPath) return
        if (page === "Defaults") blaze.equipPresetSkin(entry.id)
        else blaze.equipWardrobeSkin(entry.pngPath, entry.slim)
    }

    onPageChanged: {
        yaw = page === "Capes" ? 180 : 0
        grid.positionViewAtBeginning()
    }
    Behavior on yaw { enabled: !rotate.pressed; NumberAnimation { duration: 270; easing.type: Easing.OutCubic } }
    onBusyChanged: if (busy) feedback = ""
    onSavingSkinChanged: {
        if (savingSkin && adding) {
            adding = false
            page = "Saved"
            grid.positionViewAtBeginning()
        }
    }
    Connections {
        target: blaze
        function onAppearanceResult(success, message) {
            panel.failed = !success
            panel.feedback = message
            if (success && panel.adding) {
                panel.adding = false
                panel.page = "Saved"
                username.clear()
                grid.positionViewAtBeginning()
            }
            feedbackTimer.restart()
        }
    }
    Timer { id: feedbackTimer; interval: panel.failed ? 10000 : 4000; onTriggered: panel.feedback = "" }

    component Caption: Text {
        font.family: blaze.uiFontFamily
        font.pixelSize: 13
        color: blaze.themeTextPrimary
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Action: TactileButton {
        implicitHeight: 34
        variant: "ghost"
        fontSize: 11
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (enabledButton) clicked()
        enabledButton: !panel.busy
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Caption {
                Layout.fillWidth: true
                text: "SKINS & CAPES"
                font.family: blaze.pixelFontFamily
                font.pixelSize: 14
            }
            Action {
                visible: panel.online && !panel.adding
                text: "Sync"
                implicitWidth: 65
                onClicked: blaze.refreshOwnedCapes()
                ToolTip.visible: isHovered
                ToolTip.text: "Refresh this launcher's skin and capes from Minecraft"
            }
            Action {
                visible: blaze.hasAccount
                text: panel.adding ? "Back" : "Add skin"
                implicitWidth: 94
                onClicked: {
                    panel.feedback = ""
                    panel.adding = !panel.adding
                    if (panel.adding) panel.yaw = 0
                    else if (panel.page === "Capes") panel.yaw = 180
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(270, Math.max(132, panel.height * 0.29))
            visible: blaze.hasAccount && !panel.adding
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.color: blaze.themeBorder
            RowLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 10
                Item {
                    Layout.preferredWidth: parent.width * .47
                    Layout.fillHeight: true
                    HeroViewport {
                        anchors.fill: parent
                        studioMode: true
                        skinPath: blaze.activeSkinPath
                        capePath: blaze.activeCapePath
                        slimArms: blaze.activeSkinSlim
                        showCape: blaze.activeCapePath.length > 0
                        yawOffset: panel.yaw
                    }
                    MouseArea {
                        id: rotate
                        anchors.fill: parent
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property real start
                        onPressed: mouse => start = panel.yaw - mouse.x * 1.5
                        onPositionChanged: mouse => { if (pressed) panel.yaw = start + mouse.x * 1.5 }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 5
                    Caption {
                        text: panel.previewing ? "PREVIEW" : "EQUIPPED"
                        color: blaze.accentBright
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                    }
                    Caption {
                        Layout.fillWidth: true
                        font.pixelSize: 16
                        font.bold: true
                        text: panel.currentSkin ? panel.skinName(panel.currentSkin) : "Custom skin"
                    }
                    Caption {
                        Layout.fillWidth: true
                        text: (blaze.activeSkinSlim ? "Slim" : "Classic") + "  ·  " +
                              (panel.currentCape ? panel.currentCape.alias : "No cape")
                        color: blaze.themeTextMuted
                    }
                    Action {
                        Layout.topMargin: 5
                        readonly property bool back: Math.cos(panel.yaw * Math.PI / 180) < 0
                        text: back ? "View front" : "View back"
                        enabledButton: true
                        onClicked: panel.yaw = back ? 0 : 180
                    }
                }
            }
        }

        RowLayout {
            visible: blaze.hasAccount && !panel.adding
            Layout.fillWidth: true
            spacing: 5
            Repeater {
                model: ["Saved", "Defaults", "Capes"]
                Action {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: modelData
                    enabledButton: !panel.busy || panel.previewing
                    variant: panel.page === modelData ? "primary" : "ghost"
                    onClicked: panel.page = modelData
                }
            }
        }

        RowLayout {
            visible: blaze.hasAccount
            Layout.fillWidth: true
            BlazeSpinner { visible: panel.busy && !panel.previewing; size: 18; running: visible }
            Caption {
                Layout.fillWidth: true
                text: panel.savingSkin ? "Saving skin…" : panel.savingCape ? "Saving cape…" :
                      panel.busy ? "Updating…" : panel.feedback || (panel.adding ? "Add a skin" :
                      panel.online ? "Select a card to equip on your Minecraft profile." : "Local preview only")
                color: panel.busy || !panel.feedback ? blaze.themeTextMuted :
                       panel.failed ? blaze.themeDangerFg : blaze.themeSuccessFg
                wrapMode: Text.Wrap
                maximumLineCount: 3
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            GridView {
                id: grid
                anchors.fill: parent
                visible: !panel.adding && blaze.hasAccount
                model: !visible ? [] : panel.page === "Saved" ? panel.saved :
                       panel.page === "Defaults" ? panel.defaults : !panel.online ? [] :
                       [{id: "", alias: "No cape"}].concat(panel.capes)
                cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 116)))
                cellHeight: Math.min(158, cellWidth + 14)
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { width: 5 }
                delegate: Item {
                    id: cell
                    required property var modelData
                    readonly property bool cape: panel.page === "Capes"
                    readonly property bool selected: cape ? modelData.id === blaze.activeCapeId
                                                         : modelData.source === blaze.activeSkinPath
                    readonly property string label: cape ? modelData.alias : panel.skinName(modelData)
                    width: grid.cellWidth
                    height: grid.cellHeight
                    Rectangle {
                        anchors.fill: parent
                        anchors.rightMargin: 6
                        anchors.bottomMargin: 6
                        color: hit.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                        radius: blaze.themeRadiusCard
                        border.width: cell.selected ? 2 : 1
                        border.color: cell.selected ? blaze.accentColor :
                                      hit.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder
                        Image {
                            anchors.fill: parent
                            anchors.margins: 5
                            anchors.bottomMargin: 29
                            asynchronous: true
                            source: cell.modelData.portraitUrl || ""
                            fillMode: Image.PreserveAspectFit
                            cache: false
                        }
                        Caption {
                            visible: !cell.modelData.portraitUrl
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -12
                            text: cell.modelData.id ? "?" : "∅"
                            color: blaze.themeTextMuted
                            font.pixelSize: 32
                        }
                        Rectangle {
                            visible: cell.selected
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 5
                            width: 21
                            height: 21
                            radius: blaze.themeRadiusSmall
                            color: blaze.accentColor
                            Caption { anchors.centerIn: parent; text: "✓"; color: "white"; font.bold: true }
                        }
                        Caption {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 7
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - 14
                            horizontalAlignment: Text.AlignHCenter
                            color: cell.selected ? blaze.accentBright : blaze.themeTextPrimary
                            text: cell.label
                        }
                        MouseArea {
                            id: hit
                            anchors.fill: parent
                            enabled: !panel.busy || (cell.cape ? panel.savingCape : panel.savingSkin)
                            hoverEnabled: true
                            cursorShape: cell.selected ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: panel.equip(cell.modelData)
                            Accessible.role: Accessible.Button
                            Accessible.name: cell.label
                            Accessible.checkable: true
                            Accessible.checked: cell.selected
                            Accessible.onPressAction: panel.equip(cell.modelData)
                            ToolTip.visible: containsMouse && !panel.busy && !panel.feedback
                            ToolTip.delay: 500
                            ToolTip.text: cell.label + (cell.cape ? "" : cell.modelData.slim ? " · Slim" : " · Classic")
                        }
                    }
                }
            }
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 20
                spacing: 12
                visible: !panel.adding && (!blaze.hasAccount || !grid.count)
                Caption {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: !blaze.hasAccount ? "Sign in to change your skin and cape." :
                          panel.page === "Capes" ? "Sign in with Microsoft to use owned capes." :
                          "Add a PNG or import a player's skin to start your wardrobe."
                    color: blaze.themeTextMuted
                }
                Action {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !blaze.hasAccount || panel.page === "Capes"
                    text: "Open launcher"
                    onClicked: blaze.focusMainLauncherWindow()
                }
            }

            Flickable {
                anchors.fill: parent
                visible: panel.adding && blaze.hasAccount
                contentHeight: form.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: form
                    width: parent.width
                    spacing: 12
                    Caption { text: "Upload and equip a PNG"; font.bold: true; font.pixelSize: 15 }
                    RowLayout {
                        Repeater {
                            model: ["Classic", "Slim"]
                            Action {
                                required property int index
                                required property string modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                text: modelData
                                variant: panel.slim === (index === 1) ? "primary" : "ghost"
                                onClicked: panel.slim = index === 1
                            }
                        }
                    }
                    Action {
                        Layout.fillWidth: true
                        text: "Choose PNG…"
                        onClicked: filePicker.open()
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: blaze.themeDivider; Layout.topMargin: 10 }
                    Caption { text: "Save a player's skin"; font.bold: true; font.pixelSize: 15 }
                    TextField {
                        id: username
                        Layout.fillWidth: true
                        selectByMouse: true
                        enabled: !panel.busy
                        placeholderText: "Minecraft username"
                        validator: RegularExpressionValidator { regularExpression: /[A-Za-z0-9_]{1,16}/ }
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 14
                        padding: 10
                        color: blaze.themeTextPrimary
                        placeholderTextColor: blaze.themeTextMuted
                        background: Rectangle {
                            color: blaze.themeBgInput
                            border.color: username.activeFocus ? blaze.accentColor : blaze.themeBorder
                            radius: blaze.themeRadiusControl
                        }
                        onAccepted: if (acceptableInput) blaze.importSkinFromUsername(text)
                    }
                    Action {
                        Layout.fillWidth: true
                        enabledButton: !panel.busy && username.acceptableInput
                        text: "Save to wardrobe"
                        onClicked: blaze.importSkinFromUsername(username.text)
                    }
                }
            }
        }

        Caption {
            Layout.fillWidth: true
            visible: blaze.isRunning && panel.online
            text: "Already in a server? You may need to rejoin to see changes."
            color: blaze.themeTextMuted
            wrapMode: Text.Wrap
            font.pixelSize: 12
        }
    }

    FileDialog {
        id: filePicker
        title: "Choose a skin to equip"
        nameFilters: ["Minecraft skin (*.png)"]
        onAccepted: if (blaze.hasAccount) blaze.uploadAndEquipSkin(selectedFile.toString(), panel.slim)
    }
}
