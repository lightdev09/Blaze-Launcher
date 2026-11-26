import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import BlazeLauncher
import "components"

ApplicationWindow {
    id: win
    visible: true
    width: 1280
    height: 780
    minimumWidth: 1020
    minimumHeight: 660
    title: "Blaze Launcher"
    color: "#111318"
    flags: Qt.Window | Qt.FramelessWindowHint

    property string activeTab: "home"
    readonly property bool isMaximized: win.visibility === Window.Maximized

    Connections {
        target: blaze
        function onRequestAuthModal() {
            authModal.open()
        }
    }

    // Minimal vector sidebar nav button (zero emoji placeholders)
    component NavRailButton: Item {
        id: navBtn
        property string tabId: ""
        property string label: ""
        property string iconKind: "home"
        readonly property bool selected: win.activeTab === tabId

        Layout.preferredWidth: 56
        Layout.preferredHeight: 50
        Layout.alignment: Qt.AlignHCenter

        Rectangle {
            anchors.fill: parent
            radius: 13
            color: navBtn.selected ? "#232938" : (navMouse.containsMouse ? "#1C212D" : "transparent")
            border.width: navBtn.selected ? 1 : 0
            border.color: "#88FF8F33"
            Behavior on color { ColorAnimation { duration: 120 } }

            // Active amber left pill accent
            Rectangle {
                visible: navBtn.selected
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: -10
                width: 4
                height: 24
                radius: 2
                color: "#FF9638"
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 3

                Canvas {
                    id: iconCanvas
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    Layout.alignment: Qt.AlignHCenter
                    property color strokeColor: navBtn.selected ? "#FFB15C" : (navMouse.containsMouse ? "#EEF2F9" : "#8892A6")
                    onStrokeColorChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = strokeColor
                        ctx.fillStyle = strokeColor
                        ctx.lineWidth = 1.8
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"

                        if (navBtn.iconKind === "home") {
                            ctx.beginPath()
                            ctx.moveTo(3, 10)
                            ctx.lineTo(10, 3.5)
                            ctx.lineTo(17, 10)
                            ctx.stroke()
                            ctx.strokeRect(5.5, 10, 9, 6.5)
                        } else if (navBtn.iconKind === "instances") {
                            ctx.strokeRect(3.5, 3.5, 5.5, 5.5)
                            ctx.strokeRect(11, 3.5, 5.5, 5.5)
                            ctx.strokeRect(3.5, 11, 5.5, 5.5)
                            ctx.strokeRect(11, 11, 5.5, 5.5)
                        } else if (navBtn.iconKind === "worlds") {
                            ctx.beginPath()
                            ctx.arc(10, 10, 6.8, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(3.5, 10)
                            ctx.lineTo(16.5, 10)
                            ctx.moveTo(10, 3.2)
                            ctx.bezierCurveTo(6.5, 6.5, 6.5, 13.5, 10, 16.8)
                            ctx.moveTo(10, 3.2)
                            ctx.bezierCurveTo(13.5, 6.5, 13.5, 13.5, 10, 16.8)
                            ctx.stroke()
                        } else if (navBtn.iconKind === "cosmetics") {
                            ctx.beginPath()
                            ctx.moveTo(6, 4)
                            ctx.lineTo(14, 4)
                            ctx.lineTo(17, 7.5)
                            ctx.lineTo(14.5, 9.5)
                            ctx.lineTo(14, 16.5)
                            ctx.lineTo(6, 16.5)
                            ctx.lineTo(5.5, 9.5)
                            ctx.lineTo(3, 7.5)
                            ctx.closePath()
                            ctx.stroke()
                        } else if (navBtn.iconKind === "emotes") {
                            ctx.beginPath()
                            ctx.arc(10, 5.5, 2.5, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(10, 8.5)
                            ctx.lineTo(10, 13.5)
                            ctx.moveTo(5.5, 10)
                            ctx.lineTo(10, 10.5)
                            ctx.lineTo(15.5, 7)
                            ctx.moveTo(10, 13.5)
                            ctx.lineTo(7, 17)
                            ctx.moveTo(10, 13.5)
                            ctx.lineTo(13, 17)
                            ctx.stroke()
                        } else if (navBtn.iconKind === "scripts") {
                            ctx.strokeRect(3, 4, 5, 4)
                            ctx.strokeRect(12, 12, 5, 4)
                            ctx.beginPath()
                            ctx.moveTo(8, 6)
                            ctx.bezierCurveTo(12, 6, 8, 14, 12, 14)
                            ctx.stroke()
                        } else if (navBtn.iconKind === "console") {
                            ctx.strokeRect(2.5, 3.5, 15, 13)
                            ctx.beginPath()
                            ctx.moveTo(5.5, 8)
                            ctx.lineTo(8.5, 10.5)
                            ctx.lineTo(5.5, 13)
                            ctx.moveTo(10.5, 13)
                            ctx.lineTo(14.5, 13)
                            ctx.stroke()
                        } else if (navBtn.iconKind === "settings") {
                            ctx.beginPath()
                            ctx.arc(10, 10, 3.2, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(10, 10, 6.8, 0, Math.PI * 2)
                            ctx.stroke()
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: navBtn.label
                    color: navBtn.selected ? "#FFD8A8" : "#7F899C"
                    font.family: "Segoe UI"
                    font.pixelSize: 10
                    font.weight: navBtn.selected ? Font.DemiBold : Font.Normal
                }
            }
        }

        MouseArea {
            id: navMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                win.activeTab = navBtn.tabId
                if (navBtn.tabId === "worlds") blaze.refreshWorlds()
            }
        }
    }

    // Frameless dark window control button
    component WindowCtrlBtn: Rectangle {
        id: ctrl
        property string kind: "min" // "min", "max", "close"
        signal triggered()

        Layout.preferredWidth: 38
        Layout.preferredHeight: 30
        radius: 8
        color: ctrlMouse.containsMouse
               ? (kind === "close" ? "#D63A46" : "#252B38")
               : "transparent"
        Behavior on color { ColorAnimation { duration: 90 } }

        Canvas {
            anchors.centerIn: parent
            width: 12
            height: 12
            property color fg: ctrlMouse.containsMouse && ctrl.kind === "close" ? "#FFFFFF" : "#AEB8CA"
            onFgChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = fg
                ctx.lineWidth = 1.5
                ctx.lineCap = "round"
                if (ctrl.kind === "min") {
                    ctx.beginPath()
                    ctx.moveTo(1.5, 6.5)
                    ctx.lineTo(10.5, 6.5)
                    ctx.stroke()
                } else if (ctrl.kind === "max") {
                    ctx.strokeRect(2, 2, 8, 8)
                } else {
                    ctx.beginPath()
                    ctx.moveTo(2.2, 2.2)
                    ctx.lineTo(9.8, 9.8)
                    ctx.moveTo(9.8, 2.2)
                    ctx.lineTo(2.2, 9.8)
                    ctx.stroke()
                }
            }
        }

        MouseArea {
            id: ctrlMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ctrl.triggered()
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ==================== LEFT NAVIGATION RAIL ====================
        Rectangle {
            Layout.preferredWidth: 78
            Layout.fillHeight: true
            color: "#151820"

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: "#232836"
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 12
                anchors.bottomMargin: 14
                spacing: 6

                // Blaze Brand Mark (also drags window when grabbed)
                Rectangle {
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: 10
                    radius: 13
                    border.width: 1
                    border.color: "#66FFC987"
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#FFA240" }
                        GradientStop { position: 1.0; color: "#EB4F24" }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "B"
                        color: "#FFFBF2"
                        font.family: "Bahnschrift"
                        font.pixelSize: 24
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: win.startSystemMove()
                    }
                }

                NavRailButton { tabId: "home"; label: "Home"; iconKind: "home" }
                NavRailButton { tabId: "instances"; label: "Play"; iconKind: "instances" }
                NavRailButton { tabId: "worlds"; label: "Worlds"; iconKind: "worlds" }

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 1
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    color: "#262C3A"
                }

                NavRailButton { tabId: "cosmetics"; label: "Skins"; iconKind: "cosmetics" }
                NavRailButton { tabId: "emotes"; label: "Emotes"; iconKind: "emotes" }
                NavRailButton { tabId: "scripts"; label: "Scripts"; iconKind: "scripts" }

                Item { Layout.fillHeight: true }

                NavRailButton { tabId: "console"; label: "Logs"; iconKind: "console" }
                NavRailButton { tabId: "settings"; label: "Config"; iconKind: "settings" }
            }
        }

        // ==================== MAIN CONTENT AREA ====================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Custom Frameless Dark Titlebar (Drag + Double-Click Maximize + Native Controls)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                color: "#13161D"

                // Drag area behind topbar items
                MouseArea {
                    anchors.fill: parent
                    onPressed: win.startSystemMove()
                    onDoubleClicked: {
                        if (win.isMaximized) win.showNormal()
                        else win.showMaximized()
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: "#202531"
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 22
                    anchors.rightMargin: 12
                    spacing: 12

                    Text {
                        text: "BLAZE LAUNCHER"
                        color: "#FFF6E8"
                        font.family: "Bahnschrift"
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                    }

                    Rectangle {
                        radius: 99
                        color: "#1D222E"
                        border.color: "#2C3344"
                        border.width: 1
                        implicitWidth: manLbl.implicitWidth + 20
                        implicitHeight: 24
                        Text {
                            id: manLbl
                            anchors.centerIn: parent
                            text: blaze.manifestStatus
                            color: "#AEB8CA"
                            font.pixelSize: 11
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        radius: 99
                        color: blaze.isRunning ? "#143523" : "#1B202A"
                        border.color: blaze.isRunning ? "#2BD66F" : "#2B3242"
                        border.width: 1
                        implicitWidth: stLbl.implicitWidth + 22
                        implicitHeight: 28

                        RowLayout {
                            id: stLbl
                            anchors.centerIn: parent
                            spacing: 7
                            Rectangle {
                                width: 7
                                height: 7
                                radius: 4
                                color: blaze.isRunning ? "#38EB7F" : (blaze.isBusy ? "#FF9A3C" : "#6F7B91")
                            }
                            Text {
                                text: blaze.statusText
                                color: blaze.isRunning ? "#8AF8B5" : "#CCD4E2"
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    // Window control separator
                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 20
                        color: "#262C3A"
                    }

                    WindowCtrlBtn {
                        kind: "min"
                        onTriggered: win.showMinimized()
                    }
                    WindowCtrlBtn {
                        kind: "max"
                        onTriggered: {
                            if (win.isMaximized) win.showNormal()
                            else win.showMaximized()
                        }
                    }
                    WindowCtrlBtn {
                        kind: "close"
                        onTriggered: win.close()
                    }
                }
            }

            // Error Banner (dismissible)
            Rectangle {
                visible: blaze.errorBanner.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 22
                Layout.rightMargin: 22
                Layout.topMargin: 12
                implicitHeight: errRow.implicitHeight + 18
                radius: 11
                color: "#36171C"
                border.color: "#E04F5F"
                border.width: 1

                RowLayout {
                    id: errRow
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        text: blaze.errorBanner
                        color: "#FFD1D6"
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                    }
                    TactileButton {
                        text: "Logs"
                        variant: "ghost"
                        implicitWidth: 64
                        implicitHeight: 28
                        onClicked: win.activeTab = "console"
                    }
                    TactileButton {
                        text: "Dismiss"
                        variant: "ghost"
                        implicitWidth: 74
                        implicitHeight: 28
                        onClicked: blaze.clearError()
                    }
                }
            }

            // ==================== TAB STACK ====================
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: {
                    if (win.activeTab === "home") return 0
                    if (win.activeTab === "instances") return 1
                    if (win.activeTab === "worlds") return 2
                    if (win.activeTab === "cosmetics") return 3
                    if (win.activeTab === "emotes") return 4
                    if (win.activeTab === "scripts") return 5
                    if (win.activeTab === "console") return 6
                    return 7
                }

                // ---------- TAB 0: HOME ----------
                ScrollView {
                    clip: true
                    contentWidth: availableWidth

                    RowLayout {
                        width: parent.width
                        spacing: 20

                        // Left Main Column (Hero + Progress + Instances)
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 22
                            Layout.topMargin: 20
                            Layout.bottomMargin: 22
                            spacing: 16

                            // LIVE 4x MSAA 3D HERO CARD (Dawn Client + Official MC)
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 336

                                Rectangle {
                                    id: heroMask
                                    anchors.fill: parent
                                    radius: 16
                                    visible: false
                                    layer.enabled: true
                                }

                                Item {
                                    id: heroContent
                                    anchors.fill: parent
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: heroMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }

                                    HeroViewport {
                                        anchors.fill: parent
                                        skinPath: blaze.activeSkinPath
                                    }

                                    // Top-left floating greeting badge
                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 14
                                        radius: 99
                                        color: "#C812151C"
                                        border.color: "#38FFFFFF"
                                        border.width: 1
                                        implicitWidth: greetText.implicitWidth + 24
                                        implicitHeight: 28

                                        Text {
                                            id: greetText
                                            anchors.centerIn: parent
                                            text: "WELCOME BACK, " + blaze.accountName.toUpperCase()
                                            color: "#FFE0B3"
                                            font.family: "Bahnschrift"
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            font.letterSpacing: 0.9
                                        }
                                    }

                                    // Bottom floating dark glass launch bar
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 14
                                        height: 66
                                        radius: 13
                                        color: "#E412151C"
                                        border.color: "#2AFFFFFF"
                                        border.width: 1

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 12

                                            Rectangle {
                                                Layout.preferredWidth: 42
                                                Layout.preferredHeight: 42
                                                radius: 9
                                                color: "#1E2430"
                                                border.color: "#FF9B3E"
                                                border.width: 2
                                                clip: true

                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 2
                                                    source: "image://blaze/head/" + blaze.skinRevision
                                                    smooth: false
                                                    fillMode: Image.PreserveAspectFit
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    text: blaze.selectedName
                                                    color: "#FFF7EB"
                                                    font.family: "Segoe UI"
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                }
                                                Text {
                                                    text: blaze.selectedLoader + " " + blaze.selectedVersion +
                                                          "  |  " + blaze.selectedRamMb + " MB RAM"
                                                    color: "#A9B4C7"
                                                    font.pixelSize: 12
                                                }
                                            }

                                            TactileButton {
                                                visible: !blaze.isRunning && !blaze.isBusy
                                                text: "PLAY"
                                                variant: "emerald"
                                                fontSize: 16
                                                cornerRadius: 11
                                                implicitWidth: 168
                                                implicitHeight: 44
                                                onClicked: blaze.playSelected()
                                            }

                                            TactileButton {
                                                visible: blaze.isBusy
                                                text: "CANCEL"
                                                variant: "danger"
                                                fontSize: 15
                                                cornerRadius: 11
                                                implicitWidth: 168
                                                implicitHeight: 44
                                                onClicked: blaze.stopOrCancel()
                                            }

                                            TactileButton {
                                                visible: blaze.isRunning
                                                text: "STOP"
                                                variant: "danger"
                                                fontSize: 16
                                                cornerRadius: 11
                                                implicitWidth: 168
                                                implicitHeight: 44
                                                onClicked: blaze.stopOrCancel()
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 16
                                    color: "transparent"
                                    border.color: "#333B4D"
                                    border.width: 1
                                }
                            }

                            // Smooth Download / Prepare Progress Bar
                            Rectangle {
                                visible: blaze.isBusy
                                Layout.fillWidth: true
                                implicitHeight: 60
                                radius: 12
                                color: "#181C24"
                                border.color: "#2B3344"
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: blaze.statusText
                                            color: "#D8E0EC"
                                            font.pixelSize: 12
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: blaze.progressPercent + "%"
                                            color: "#FFD291"
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 9
                                        radius: 5
                                        color: "#0D1015"
                                        clip: true

                                        Rectangle {
                                            width: parent.width * (blaze.progressPercent / 100.0)
                                            height: parent.height
                                            radius: 5
                                            Behavior on width { NumberAnimation { duration: 150 } }
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: "#FF9636" }
                                                GradientStop { position: 1.0; color: "#32DC73" }
                                            }
                                        }
                                    }
                                }
                            }

                            // Your Profiles Header (Worlds live cleanly in their own Worlds tab!)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Text {
                                    text: "Profiles"
                                    color: "#FFF6E8"
                                    font.family: "Bahnschrift"
                                    font.pixelSize: 18
                                    font.weight: Font.Bold
                                    Layout.fillWidth: true
                                }
                                TactileButton {
                                    text: "Worlds (" + blaze.totalWorldCount + ")"
                                    variant: "ghost"
                                    implicitWidth: 112
                                    implicitHeight: 36
                                    onClicked: {
                                        blaze.refreshWorlds()
                                        win.activeTab = "worlds"
                                    }
                                }
                                TactileButton {
                                    text: "+ New Instance"
                                    variant: "amber"
                                    implicitWidth: 138
                                    implicitHeight: 36
                                    onClicked: newInstModal.open()
                                }
                            }

                            // Instance Cards List
                            Repeater {
                                model: blaze.instances
                                delegate: InstanceCard {
                                    instData: modelData
                                    showDelete: false
                                    onSelectRequested: (id) => blaze.selectInstance(id)
                                    onPlayRequested: (id) => blaze.playInstance(id)
                                    onStopRequested: blaze.stopOrCancel()
                                    onFolderRequested: (id) => blaze.openInstanceFolder(id)
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }

                        // Right Column (Account + Free Creator Suite)
                        ColumnLayout {
                            Layout.preferredWidth: 296
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 20
                            Layout.rightMargin: 22
                            Layout.bottomMargin: 22
                            spacing: 14

                            // Playing As Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: accCardCol.implicitHeight + 30
                                radius: 14
                                color: "#181C24"
                                border.color: "#262C3A"
                                border.width: 1

                                ColumnLayout {
                                    id: accCardCol
                                    anchors.fill: parent
                                    anchors.margins: 15
                                    spacing: 10

                                    Text {
                                        text: "PLAYING AS"
                                        color: "#8792A6"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 0.8
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 58
                                        radius: 11
                                        color: "#12151C"
                                        border.color: "#262C3A"
                                        border.width: 1

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 38
                                                Layout.preferredHeight: 38
                                                radius: 8
                                                color: "#1F2532"
                                                border.color: "#FF9B3E"
                                                border.width: 1
                                                clip: true

                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 1
                                                    source: "image://blaze/head/" + blaze.skinRevision
                                                    smooth: false
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    text: blaze.accountName
                                                    color: "#FAF4EA"
                                                    font.pixelSize: 14
                                                    font.weight: Font.Bold
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    text: blaze.accountType
                                                    color: "#8E99AD"
                                                    font.pixelSize: 12
                                                }
                                            }
                                        }
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        text: "Accounts & Sign In"
                                        variant: "amber"
                                        implicitHeight: 38
                                        onClicked: authModal.open()
                                    }
                                }
                            }

                            // Free Creator Suite Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: suiteCol.implicitHeight + 30
                                radius: 14
                                color: "#181C24"
                                border.color: "#262C3A"
                                border.width: 1

                                ColumnLayout {
                                    id: suiteCol
                                    anchors.fill: parent
                                    anchors.margins: 15
                                    spacing: 10

                                    Text {
                                        text: "FREE CREATOR SUITE"
                                        color: "#8792A6"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 0.8
                                    }

                                    Repeater {
                                        model: [
                                            { tag: "PHASE 2  |  100% FREE", title: "Cosmetic Studio", desc: "Paint skins, capes & animated capes in 3D with zero paywalls.", tab: "cosmetics" },
                                            { tag: "PHASE 3  |  100% FREE", title: "Emote Studio", desc: "Keyframe custom player animations with visibility filters.", tab: "emotes" },
                                            { tag: "PHASE 4  |  OPEN FORMAT", title: "Visual Script Maker", desc: "Build Datapacks & small mods visually with node graphs.", tab: "scripts" }
                                        ]
                                        delegate: Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: promoInner.implicitHeight + 22
                                            radius: 12
                                            color: promoMa.containsMouse ? "#1B202B" : "#13161E"
                                            border.color: promoMa.containsMouse ? "#88FF9436" : "#272E3D"
                                            border.width: 1

                                            ColumnLayout {
                                                id: promoInner
                                                anchors.fill: parent
                                                anchors.margins: 11
                                                spacing: 4

                                                Rectangle {
                                                    radius: 5
                                                    color: "#382413"
                                                    implicitWidth: tagTxt.implicitWidth + 12
                                                    implicitHeight: 18
                                                    Text {
                                                        id: tagTxt
                                                        anchors.centerIn: parent
                                                        text: modelData.tag
                                                        color: "#FFC278"
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                    }
                                                }
                                                Text {
                                                    text: modelData.title
                                                    color: "#FAF4EA"
                                                    font.pixelSize: 13
                                                    font.weight: Font.Bold
                                                }
                                                Text {
                                                    text: modelData.desc
                                                    color: "#94A0B5"
                                                    font.pixelSize: 12
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            MouseArea {
                                                id: promoMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.activeTab = modelData.tab
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------- TAB 1: INSTANCES ----------
                ScrollView {
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width - 44
                        x: 22
                        y: 20
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "All Instances"
                                color: "#FFF6E8"
                                font.family: "Bahnschrift"
                                font.pixelSize: 22
                                font.weight: Font.Bold
                                Layout.fillWidth: true
                            }
                            TactileButton {
                                text: "Refresh Versions"
                                variant: "ghost"
                                implicitWidth: 136
                                implicitHeight: 36
                                onClicked: blaze.refreshVersions()
                            }
                            TactileButton {
                                text: "+ New Instance"
                                variant: "amber"
                                implicitWidth: 138
                                implicitHeight: 36
                                onClicked: newInstModal.open()
                            }
                        }

                        Repeater {
                            model: blaze.instances
                            delegate: InstanceCard {
                                instData: modelData
                                showDelete: true
                                onSelectRequested: (id) => blaze.selectInstance(id)
                                onPlayRequested: (id) => blaze.playInstance(id)
                                onStopRequested: blaze.stopOrCancel()
                                onFolderRequested: (id) => blaze.openInstanceFolder(id)
                                onDeleteRequested: (id) => blaze.deleteInstance(id)
                            }
                        }
                    }
                }

                // ---------- TAB 2: WORLDS (GROUPED PER INSTANCE) ----------
                WorldsView {}

                // ---------- TABS 3-5: ROADMAP STUDIOS ----------
                Item {
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 24
                        height: 230
                        radius: 16
                        border.color: "#313A4D"
                        border.width: 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#202533" }
                            GradientStop { position: 1.0; color: "#151922" }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 26
                            spacing: 10
                            Text { text: "PHASE 2 ROADMAP  |  100% FREE"; color: "#FFC278"; font.pixelSize: 11; font.weight: Font.Bold }
                            Text { text: "Cosmetic Studio (Skins, Capes & Animated Capes)"; color: "#FFF6E8"; font.family: "Bahnschrift"; font.pixelSize: 23; font.weight: Font.Bold }
                            Text {
                                Layout.fillWidth: true
                                text: "Paint skins and animated cape frames directly on the live 3D OpenGL player rig, paired with our open-source companion mod featuring per-player visibility filters and zero paywalls."
                                color: "#ADB7C9"
                                font.pixelSize: 14
                                wrapMode: Text.WordWrap
                            }
                            Item { Layout.fillHeight: true }
                            TactileButton { text: "Back to Home"; variant: "amber"; implicitWidth: 148; onClicked: win.activeTab = "home" }
                        }
                    }
                }

                Item {
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 24
                        height: 230
                        radius: 16
                        border.color: "#313A4D"
                        border.width: 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#202533" }
                            GradientStop { position: 1.0; color: "#151922" }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 26
                            spacing: 10
                            Text { text: "PHASE 3 ROADMAP  |  100% FREE"; color: "#FFC278"; font.pixelSize: 11; font.weight: Font.Bold }
                            Text { text: "3D Emote Studio"; color: "#FFF6E8"; font.family: "Bahnschrift"; font.pixelSize: 23; font.weight: Font.Bold }
                            Text {
                                Layout.fillWidth: true
                                text: "Keyframe custom Steve/Alex limb animations right inside Blaze Launcher's OpenGL viewport and play them in-game with friends for free."
                                color: "#ADB7C9"
                                font.pixelSize: 14
                                wrapMode: Text.WordWrap
                            }
                            Item { Layout.fillHeight: true }
                            TactileButton { text: "Back to Home"; variant: "amber"; implicitWidth: 148; onClicked: win.activeTab = "home" }
                        }
                    }
                }

                Item {
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 24
                        height: 230
                        radius: 16
                        border.color: "#313A4D"
                        border.width: 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#202533" }
                            GradientStop { position: 1.0; color: "#151922" }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 26
                            spacing: 10
                            Text { text: "PHASE 4 & 5 ROADMAP  |  OPEN FORMATS"; color: "#FFC278"; font.pixelSize: 11; font.weight: Font.Bold }
                            Text { text: "Visual Script Maker & Bedrock Add-on Loader"; color: "#FFF6E8"; font.family: "Bahnschrift"; font.pixelSize: 23; font.weight: Font.Bold }
                            Text {
                                Layout.fillWidth: true
                                text: "Node-based visual scripting exporting standard vanilla Datapacks and lightweight Fabric/NeoForge mods, followed by our Bedrock Add-on compatibility module."
                                color: "#ADB7C9"
                                font.pixelSize: 14
                                wrapMode: Text.WordWrap
                            }
                            Item { Layout.fillHeight: true }
                            TactileButton { text: "Back to Home"; variant: "amber"; implicitWidth: 148; onClicked: win.activeTab = "home" }
                        }
                    }
                }

                // ---------- TAB 6: LIVE CONSOLE ----------
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 22
                        Layout.rightMargin: 22
                        Layout.topMargin: 20

                        Text {
                            text: "Live Launcher & Game Console"
                            color: "#FFF6E8"
                            font.family: "Bahnschrift"
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            Layout.fillWidth: true
                        }
                        TactileButton {
                            text: "Copy Logs"
                            variant: "ghost"
                            implicitWidth: 96
                            implicitHeight: 34
                            onClicked: blaze.copyToClipboard(blaze.logs.join("\n"))
                        }
                        TactileButton {
                            text: "Open Data Folder"
                            variant: "ghost"
                            implicitWidth: 136
                            implicitHeight: 34
                            onClicked: blaze.openDataDir()
                        }
                        TactileButton {
                            text: "Clear"
                            variant: "ghost"
                            implicitWidth: 74
                            implicitHeight: 34
                            onClicked: blaze.clearLogs()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 22
                        Layout.rightMargin: 22
                        Layout.bottomMargin: 22
                        radius: 12
                        color: "#0C0F14"
                        border.color: "#242A38"
                        border.width: 1
                        clip: true

                        ListView {
                            id: logList
                            anchors.fill: parent
                            anchors.margins: 12
                            model: blaze.logs
                            spacing: 2
                            ScrollBar.vertical: ScrollBar {}
                            onCountChanged: positionViewAtEnd()

                            delegate: Text {
                                width: logList.width - 14
                                text: modelData
                                color: modelData.indexOf("ERROR") >= 0 || modelData.indexOf("Exception") >= 0
                                       ? "#FF9AA4"
                                       : (modelData.indexOf("[BLAZE]") === 0 ? "#FFD291" : "#C5D0E0")
                                font.family: "Consolas"
                                font.pixelSize: 12
                                wrapMode: Text.WrapAnywhere
                            }
                        }
                    }
                }

                // ---------- TAB 7: SETTINGS ----------
                ScrollView {
                    clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width - 44
                        x: 22
                        y: 20
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Launcher Settings"
                                color: "#FFF6E8"
                                font.family: "Bahnschrift"
                                font.pixelSize: 22
                                font.weight: Font.Bold
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: blaze.settingsNotice.length > 0
                                text: blaze.settingsNotice
                                color: "#76F4A7"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }
                            TactileButton {
                                text: "Save Settings"
                                variant: "emerald"
                                implicitWidth: 128
                                implicitHeight: 36
                                onClicked: blaze.saveSettings(
                                               clientIdField.text,
                                               Math.round(cfgRamSlider.value),
                                               customJavaField.text,
                                               snapSwitch.checked)
                            }
                        }

                        // Microsoft Auth Settings
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: authCfgCol.implicitHeight + 30
                            radius: 14
                            color: "#181C24"
                            border.color: "#262C3A"
                            border.width: 1

                            ColumnLayout {
                                id: authCfgCol
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 8

                                Text { text: "MICROSOFT / MOJANG AUTHENTICATION"; color: "#8792A6"; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 0.7 }
                                Text { text: "Azure Application (Client) ID (required by Mojang via aka.ms/mce-reviewappid)"; color: "#C2CBD9"; font.pixelSize: 12 }

                                TextField {
                                    id: clientIdField
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    text: blaze.msClientId
                                    color: "#FAF4EA"
                                    placeholderText: "Paste your approved Azure Client ID..."
                                    placeholderTextColor: "#6B758A"
                                    font.pixelSize: 13
                                    leftPadding: 12
                                    background: Rectangle {
                                        radius: 9
                                        color: "#0E1117"
                                        border.color: clientIdField.activeFocus ? "#FF9436" : "#2D3546"
                                        border.width: 1
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "Microsoft requires custom Minecraft launchers to whitelist their Azure Client ID."
                                        color: "#8E99AD"
                                        font.pixelSize: 12
                                        Layout.fillWidth: true
                                    }
                                    TactileButton {
                                        text: "Open Approval Form"
                                        variant: "ghost"
                                        implicitWidth: 152
                                        implicitHeight: 32
                                        onClicked: blaze.openUrl("https://aka.ms/mce-reviewappid")
                                    }
                                }
                            }
                        }

                        // Memory & Versions
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: memCfgCol.implicitHeight + 30
                            radius: 14
                            color: "#181C24"
                            border.color: "#262C3A"
                            border.width: 1

                            ColumnLayout {
                                id: memCfgCol
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 10

                                Text { text: "MEMORY & VERSIONS"; color: "#8792A6"; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 0.7 }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Default Instance RAM Allocation"; color: "#C2CBD9"; font.pixelSize: 13; Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(cfgRamSlider.value) + " MB (" + (Math.round(cfgRamSlider.value) / 1024.0).toFixed(1) + " GB)"
                                        color: "#FFD291"
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }
                                }

                                Slider {
                                    id: cfgRamSlider
                                    Layout.fillWidth: true
                                    from: 1024
                                    to: 16384
                                    stepSize: 512
                                    value: blaze.defaultRamMb

                                    background: Rectangle {
                                        x: cfgRamSlider.leftPadding
                                        y: cfgRamSlider.topPadding + cfgRamSlider.availableHeight / 2 - height / 2
                                        width: cfgRamSlider.availableWidth
                                        height: 6
                                        radius: 3
                                        color: "#0E1117"
                                        Rectangle {
                                            width: cfgRamSlider.visualPosition * parent.width
                                            height: parent.height
                                            radius: 3
                                            color: "#FF9436"
                                        }
                                    }
                                    handle: Rectangle {
                                        x: cfgRamSlider.leftPadding + cfgRamSlider.visualPosition * (cfgRamSlider.availableWidth - width)
                                        y: cfgRamSlider.topPadding + cfgRamSlider.availableHeight / 2 - height / 2
                                        implicitWidth: 18
                                        implicitHeight: 18
                                        radius: 9
                                        color: "#FFF4E3"
                                        border.color: "#FF9436"
                                        border.width: 2
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Show Minecraft Snapshots in Version Picker"; color: "#C2CBD9"; font.pixelSize: 13; Layout.fillWidth: true }
                                    Switch {
                                        id: snapSwitch
                                        checked: blaze.showSnapshots
                                        indicator: Rectangle {
                                            implicitWidth: 44
                                            implicitHeight: 24
                                            radius: 12
                                            color: snapSwitch.checked ? "#26BF63" : "#242A38"
                                            border.color: snapSwitch.checked ? "#46EC88" : "#374054"
                                            border.width: 1
                                            Behavior on color { ColorAnimation { duration: 120 } }

                                            Rectangle {
                                                x: snapSwitch.checked ? parent.width - width - 3 : 3
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 18
                                                height: 18
                                                radius: 9
                                                color: "#FFF7EB"
                                                Behavior on x { NumberAnimation { duration: 120 } }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Java Runtimes
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: javaCfgCol.implicitHeight + 30
                            radius: 14
                            color: "#181C24"
                            border.color: "#262C3A"
                            border.width: 1

                            ColumnLayout {
                                id: javaCfgCol
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "JAVA RUNTIMES (AUTO-MANAGED)"; color: "#8792A6"; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 0.7; Layout.fillWidth: true }
                                    TactileButton {
                                        text: "Rescan Java"
                                        variant: "ghost"
                                        implicitWidth: 104
                                        implicitHeight: 30
                                        onClicked: blaze.rescanJava()
                                    }
                                }

                                Text {
                                    text: "Custom Java Override (leave blank to auto-match local Java or auto-download Mojang's JRE)"
                                    color: "#95A0B3"
                                    font.pixelSize: 12
                                }

                                TextField {
                                    id: customJavaField
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    text: blaze.customJavaPath
                                    color: "#FAF4EA"
                                    placeholderText: "Automatic (recommended)"
                                    placeholderTextColor: "#6B758A"
                                    font.pixelSize: 13
                                    leftPadding: 12
                                    background: Rectangle {
                                        radius: 9
                                        color: "#0E1117"
                                        border.color: customJavaField.activeFocus ? "#FF9436" : "#2D3546"
                                        border.width: 1
                                    }
                                }

                                Repeater {
                                    model: blaze.javaRuntimes
                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 50
                                        radius: 10
                                        color: "#12151C"
                                        border.color: "#262C3A"
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            anchors.topMargin: 7
                                            anchors.bottomMargin: 7
                                            spacing: 1
                                            Text { text: modelData.label; color: "#FAF4EA"; font.pixelSize: 13; font.weight: Font.Bold }
                                            Text { text: modelData.path; color: "#8B95A8"; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                        }
                                    }
                                }
                            }
                        }

                        Item { implicitHeight: 16 }
                    }
                }
            }
        }
    }

    // Subtle crisp frameless window outer frame + native OS resize edges
    Rectangle {
        visible: !win.isMaximized
        anchors.fill: parent
        color: "transparent"
        border.color: "#2E3546"
        border.width: 1
        z: 90
    }

    // Native OS edge resize zones (active when not maximized)
    MouseArea {
        visible: !win.isMaximized; z: 100
        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 5
        cursorShape: Qt.SizeHorCursor
        onPressed: win.startSystemResize(Qt.LeftEdge)
    }
    MouseArea {
        visible: !win.isMaximized; z: 100
        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 5
        cursorShape: Qt.SizeHorCursor
        onPressed: win.startSystemResize(Qt.RightEdge)
    }
    MouseArea {
        visible: !win.isMaximized; z: 100
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 5
        cursorShape: Qt.SizeVerCursor
        onPressed: win.startSystemResize(Qt.TopEdge)
    }
    MouseArea {
        visible: !win.isMaximized; z: 100
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 5
        cursorShape: Qt.SizeVerCursor
        onPressed: win.startSystemResize(Qt.BottomEdge)
    }
    MouseArea {
        visible: !win.isMaximized; z: 101
        anchors.right: parent.right; anchors.bottom: parent.bottom; width: 12; height: 12
        cursorShape: Qt.SizeFDiagCursor
        onPressed: win.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
    }
    MouseArea {
        visible: !win.isMaximized; z: 101
        anchors.left: parent.left; anchors.bottom: parent.bottom; width: 12; height: 12
        cursorShape: Qt.SizeBDiagCursor
        onPressed: win.startSystemResize(Qt.LeftEdge | Qt.BottomEdge)
    }

    AuthModal { id: authModal }
    NewInstanceModal { id: newInstModal }
}
