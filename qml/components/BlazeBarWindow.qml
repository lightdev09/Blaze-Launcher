import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

Window {
    id: barWin
    title: "Blaze Bar"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"
    visible: blaze.blazeBarVisible

    readonly property bool dockLeft: blaze.blazeBarEdge === "left"
    readonly property int drawerWidth: 504
    x: Screen.virtualX
    y: Screen.virtualY
    width: Screen.width > 0 ? Screen.width : 1920
    height: Screen.height > 0 ? Screen.height : 1080

    onVisibleChanged: {
        if (visible) {
            requestActivate()
            barKeyScope.forceActiveFocus()
        }
    }

    onClosing: function(close) {
        close.accepted = false
        blaze.hideBlazeBar()
    }

    property string consoleFilter: ""
    property bool showHotkeyEditor: false
    property string serverCmdInput: ""

    readonly property var activeInst: blaze.activeBarInstance || ({})
    readonly property var filteredBarLogs: {
        var src = blaze.logs || []
        var q = barWin.consoleFilter.trim().toLowerCase()
        var start = Math.max(0, src.length - 250)
        var out = []
        for (var i = start; i < src.length; ++i) {
            var line = String(src[i])
            if (q.length === 0 || line.toLowerCase().indexOf(q) >= 0) {
                out.push(line)
            }
        }
        return out
    }

    component BarRailBtn: Item {
        id: brb
        property string tabId: ""
        property string tip: ""
        property string iconKind: ""
        readonly property bool selected: blaze.blazeBarActiveTab === tabId
        Layout.fillWidth: true
        Layout.preferredHeight: 42

        HoverHandler { id: brbHover }

        Rectangle {
            x: barWin.dockLeft ? 0 : (parent.width - width)
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: brb.selected ? 22 : 0
            radius: 1
            color: blaze.accentBright
            Behavior on height { NumberAnimation { duration: 120 } }
        }

        Rectangle {
            anchors.centerIn: parent
            width: 36
            height: 36
            radius: blaze.isModernTheme ? 10 : blaze.themeRadiusControl
            color: brb.selected
                   ? blaze.accentTint
                   : (brbHover.hovered ? blaze.themeBgCardHover : "transparent")
            border.color: brb.selected ? blaze.accentBright : (brbHover.hovered ? blaze.themeBorderStrong : "transparent")
            border.width: 1

            Canvas {
                anchors.centerIn: parent
                width: 18
                height: 18
                property color fg: brb.selected
                                   ? blaze.accentSoft
                                   : (brbHover.hovered ? blaze.themeTextPrimary : blaze.themeTextMuted)
                onFgChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = fg
                    ctx.fillStyle = fg
                    ctx.lineWidth = 1.6
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"

                    if (brb.iconKind === "overview") {
                        ctx.strokeRect(2.5, 2.5, 5.5, 5.5)
                        ctx.strokeRect(10, 2.5, 5.5, 5.5)
                        ctx.strokeRect(2.5, 10, 5.5, 5.5)
                        ctx.strokeRect(10, 10, 5.5, 5.5)
                    } else if (brb.iconKind === "hub") {
                        ctx.beginPath()
                        ctx.arc(7.8, 7.8, 4.6, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(11.3, 11.3); ctx.lineTo(15.5, 15.5)
                        ctx.stroke()
                    } else if (brb.iconKind === "console") {
                        ctx.strokeRect(2.2, 3, 13.6, 12)
                        ctx.beginPath()
                        ctx.moveTo(5.2, 7.2); ctx.lineTo(7.8, 9.2); ctx.lineTo(5.2, 11.2)
                        ctx.moveTo(9.4, 11.2); ctx.lineTo(12.8, 11.2)
                        ctx.stroke()
                    } else if (brb.iconKind === "perf") {
                        ctx.beginPath()
                        ctx.moveTo(2, 11); ctx.lineTo(5.5, 11); ctx.lineTo(7.8, 4.5)
                        ctx.lineTo(10.6, 13.8); ctx.lineTo(12.8, 9); ctx.lineTo(16, 9)
                        ctx.stroke()
                    } else if (brb.iconKind === "files") {
                        ctx.beginPath()
                        ctx.moveTo(2.5, 4.5); ctx.lineTo(7.2, 4.5); ctx.lineTo(8.8, 6.2)
                        ctx.lineTo(15.5, 6.2); ctx.lineTo(15.5, 14); ctx.lineTo(2.5, 14)
                        ctx.closePath()
                        ctx.stroke()
                    } else if (brb.iconKind === "server") {
                        ctx.strokeRect(2.5, 3.2, 13, 4.6)
                        ctx.strokeRect(2.5, 10.2, 13, 4.6)
                        ctx.fillRect(4.8, 4.9, 1.8, 1.4)
                        ctx.fillRect(4.8, 11.9, 1.8, 1.4)
                    } else if (brb.iconKind === "notes") {
                        ctx.strokeRect(3.2, 2.2, 11.6, 13.6)
                        ctx.beginPath()
                        ctx.moveTo(5.8, 6.2); ctx.lineTo(12.2, 6.2)
                        ctx.moveTo(5.8, 9.2); ctx.lineTo(12.2, 9.2)
                        ctx.moveTo(5.8, 12.2); ctx.lineTo(10.0, 12.2)
                        ctx.stroke()
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: blaze.blazeBarActiveTab = brb.tabId
        }

        ToolTip.visible: brbHover.hovered
        ToolTip.delay: 350
        ToolTip.text: brb.tip
    }

    // Full-Screen Dim Scrim + Full-Height Docked Blaze Bar Drawer
    FocusScope {
        id: barKeyScope
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: blaze.hideBlazeBar()

        // Dimmed backdrop over Minecraft (0%..70% configurable; clicking outside closes Blaze Bar)
        Rectangle {
            id: dimScrim
            anchors.fill: parent
            color: "#000000"
            opacity: Math.max(0.0, Math.min(0.70, Number(blaze.blazeBarDimPercent || 0) / 100.0))
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: blaze.hideBlazeBar()
        }

        Rectangle {
            id: shellCard
            x: barWin.dockLeft ? 0 : (parent.width - width)
            y: 0
            width: barWin.drawerWidth
            height: parent.height
            color: "#F50B0F17"
            border.color: blaze.privacyMode ? "#D97724" : blaze.themeBorderStrong
            border.width: 1

            // Prevent clicks inside the sidebar from falling through to the dismiss scrim
            MouseArea { anchors.fill: parent }

            // Crisp 2px accent edge strip facing the game screen (explicit x/width so it NEVER stretches!)
            Rectangle {
                z: 20
                x: barWin.dockLeft ? (parent.width - width) : 0
                y: 0
                width: 2
                height: parent.height
                color: blaze.privacyMode ? "#F59E0B" : blaze.accentBright
                opacity: 0.92
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // =============================================================
                // TOP OVERLAY HEADER
                // =============================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    color: "#F20E131E"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        Image {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            source: "qrc:/qt/qml/BlazeLauncher/assets/icons/blaze_launcher.png"
                            fillMode: Image.PreserveAspectFit
                            smooth: false
                        }

                        Text {
                            text: "BLAZE BAR"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 12
                            font.letterSpacing: 1
                        }

                        Rectangle {
                            implicitWidth: hkPillTxt.implicitWidth + 10
                            implicitHeight: 18
                            radius: 3
                            color: blaze.themeBgInput
                            border.color: blaze.themeBorder
                            border.width: 1
                            Text {
                                id: hkPillTxt
                                anchors.centerIn: parent
                                text: blaze.blazeBarHotkey
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Streamer / Privacy Panic Button
                        TactileButton {
                            text: blaze.privacyMode ? "PRIVACY ON" : "Privacy"
                            variant: blaze.privacyMode ? "danger" : "ghost"
                            fontSize: 9
                            implicitHeight: 28
                            onClicked: blaze.togglePrivacyMode()
                        }

                        // Dock Left / Right toggle
                        TactileButton {
                            text: barWin.dockLeft ? ">>" : "<<"
                            variant: "ghost"
                            fontSize: 9
                            implicitWidth: 30
                            implicitHeight: 28
                            onClicked: blaze.setBlazeBarEdge(barWin.dockLeft ? "right" : "left")
                        }

                        // Close Overlay (returns focus to Minecraft)
                        TactileButton {
                            text: ""
                            iconKind: "close"
                            variant: "ghost"
                            implicitWidth: 28
                            implicitHeight: 28
                            onClicked: blaze.hideBlazeBar()
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: blaze.themeDivider
                    }
                }

                // Active Privacy Warning Strip
                Rectangle {
                    visible: blaze.privacyMode
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    color: "#2C180B"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        Text {
                            text: "STREAMER PRIVACY ACTIVE — IPs, paths & account details masked (" + blaze.privacyHotkey + ")"
                            color: "#FFCA63"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // =============================================================
                // BODY: CONTENT PANE + OUTER-EDGE ICON RAIL
                // (Rail always sits on the outer edge of the screen: right when docked right, left when docked left)
                // =============================================================
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Outer-Edge Mini-Rail
                    Rectangle {
                        id: barTabRail
                        x: barWin.dockLeft ? 0 : (parent.width - width)
                        y: 0
                        width: 52
                        height: parent.height
                        color: "#FA090C12"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: 4

                            BarRailBtn { tabId: "overview"; iconKind: "overview"; tip: "Quick Actions & Session" }
                            BarRailBtn { tabId: "hub"; iconKind: "hub"; tip: "Modrinth / CurseForge Hub" }
                            BarRailBtn { tabId: "console"; iconKind: "console"; tip: "Live Console" }
                            BarRailBtn { tabId: "perf"; iconKind: "perf"; tip: "Performance Analyzer" }
                            BarRailBtn { tabId: "files"; iconKind: "files"; tip: "Files & Screenshots" }
                            BarRailBtn { tabId: "server"; iconKind: "server"; tip: "Local Server Control" }
                            BarRailBtn { tabId: "notes"; iconKind: "notes"; tip: "Scratchpad, Macros & Helper" }

                            Item { Layout.fillHeight: true }
                        }

                        Rectangle {
                            x: barWin.dockLeft ? (parent.width - 1) : 0
                            y: 0
                            width: 1
                            height: parent.height
                            color: blaze.themeDivider
                        }
                    }

                    // Active Content Area (fills side facing Minecraft)
                    Item {
                        x: barWin.dockLeft ? barTabRail.width : 0
                        y: 0
                        width: parent.width - barTabRail.width
                        height: parent.height

                        // -----------------------------------------------------
                        // TAB 1: OVERVIEW & QUICK ACTIONS (LIVE)
                        // -----------------------------------------------------
                        ScrollView {
                            visible: blaze.blazeBarActiveTab === "overview"
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            background: Item {}

                            ColumnLayout {
                                width: parent.width - 24
                                x: 12
                                y: 12
                                spacing: 12

                                // Active Playing / Selected Instance Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: instCardCol.implicitHeight + 22
                                    radius: blaze.themeRadiusCard
                                    color: "#121722"
                                    border.color: Boolean(barWin.activeInst.isRunning) ? "#27B85A" : blaze.themeBorder
                                    border.width: Boolean(barWin.activeInst.isRunning) ? 2 : 1

                                    ColumnLayout {
                                        id: instCardCol
                                        anchors.fill: parent
                                        anchors.margins: 11
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 44
                                                Layout.preferredHeight: 44
                                                radius: blaze.themeRadiusSmall
                                                color: "#0C0F16"
                                                border.color: Boolean(barWin.activeInst.isRunning) ? "#28D46A" : blaze.themeBorder
                                                border.width: Boolean(barWin.activeInst.isRunning) ? 2 : 1
                                                clip: true
                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 2
                                                    source: barWin.activeInst.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                                    smooth: false
                                                    fillMode: Image.PreserveAspectCrop
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Text {
                                                        text: barWin.activeInst.name || "No Instance Selected"
                                                        color: blaze.themeTextPrimary
                                                        font.family: blaze.pixelFontFamily
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }
                                                    Rectangle {
                                                        implicitWidth: stTxt.implicitWidth + 10
                                                        implicitHeight: 17
                                                        radius: 3
                                                        color: Boolean(barWin.activeInst.isRunning) ? "#10281B" : blaze.themeBgInput
                                                        border.color: Boolean(barWin.activeInst.isRunning) ? "#2D8A56" : blaze.themeBorder
                                                        border.width: 1
                                                        Text {
                                                            id: stTxt
                                                            anchors.centerIn: parent
                                                            text: Boolean(barWin.activeInst.isRunning) ? "RUNNING" : "IDLE"
                                                            color: Boolean(barWin.activeInst.isRunning) ? "#6CF5A8" : blaze.themeTextMuted
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 8
                                                            font.weight: Font.Bold
                                                        }
                                                    }
                                                }
                                                Text {
                                                    text: (barWin.activeInst.loader || "Vanilla") + " " + (barWin.activeInst.mcVersion || "") +
                                                          "  |  " + Number(barWin.activeInst.modCount || 0) + " mods  |  " +
                                                          (Number(barWin.activeInst.ramMb || 4096) / 1024).toFixed(1) + " GB"
                                                    color: blaze.themeTextMuted
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            TactileButton {
                                                Layout.fillWidth: true
                                                text: Boolean(barWin.activeInst.isRunning) ? "Stop Game" : "Launch"
                                                variant: Boolean(barWin.activeInst.isRunning) ? "danger" : "emerald"
                                                fontSize: 10
                                                implicitHeight: 32
                                                enabledButton: Boolean(barWin.activeInst.valid) && (!blaze.isBusy || Boolean(barWin.activeInst.isRunning))
                                                onClicked: {
                                                    if (Boolean(barWin.activeInst.isRunning)) {
                                                        blaze.stopInstance(barWin.activeInst.id)
                                                    } else {
                                                        blaze.playInstance(barWin.activeInst.id)
                                                    }
                                                }
                                            }

                                            TactileButton {
                                                text: "Folder"
                                                variant: "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                enabledButton: Boolean(barWin.activeInst.valid)
                                                onClicked: blaze.openInstanceFolder(barWin.activeInst.id)
                                            }

                                            TactileButton {
                                                text: "Open Launcher"
                                                variant: "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: blaze.focusMainLauncherWindow()
                                            }
                                        }
                                    }
                                }

                                // Quick Actions Grid
                                Text {
                                    text: "QUICK ACTIONS"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    TactileButton {
                                        Layout.fillWidth: true
                                        text: "Quick Snapshot"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 36
                                        enabledButton: Boolean(barWin.activeInst.valid) && !blaze.snapshotsBusy
                                        onClicked: blaze.createInstanceSnapshot("Quick Snapshot (Blaze Bar)")
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        text: "Copy Latest Shot"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        enabledButton: Boolean(barWin.activeInst.valid)
                                        onClicked: blaze.copyLatestScreenshot()
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        text: blaze.privacyMode ? "Disable Privacy" : "Privacy Panic"
                                        variant: blaze.privacyMode ? "danger" : "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: blaze.togglePrivacyMode()
                                    }

                                    TactileButton {
                                        Layout.fillWidth: true
                                        text: "Live Console"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: blaze.blazeBarActiveTab = "console"
                                    }
                                }

                                // Local Server Quick Status Card
                                Rectangle {
                                    visible: Boolean(blaze.selectedServerConfig && blaze.selectedServerConfig.id)
                                    Layout.fillWidth: true
                                    implicitHeight: srvQuickCol.implicitHeight + 20
                                    radius: blaze.themeRadiusCard
                                    color: "#121722"
                                    border.color: blaze.serverRunning ? "#27B85A" : blaze.themeBorder
                                    border.width: 1

                                    ColumnLayout {
                                        id: srvQuickCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Rectangle {
                                                width: 8; height: 8; radius: 4
                                                color: blaze.serverRunning ? "#2AE86E" : "#646D82"
                                            }
                                            Text {
                                                text: "SERVER: " + ((blaze.selectedServerConfig && blaze.selectedServerConfig.name) || "Local Server")
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            TactileButton {
                                                text: blaze.serverRunning ? "Stop" : "Start"
                                                variant: blaze.serverRunning ? "danger" : "emerald"
                                                fontSize: 9
                                                implicitHeight: 26
                                                enabledButton: !blaze.serverBusy
                                                onClicked: blaze.serverRunning ? blaze.stopSelectedServer() : blaze.startSelectedServer()
                                            }
                                        }

                                        Text {
                                            visible: blaze.serverTunnelAddress.length > 0
                                            text: "Tunnel: " + (blaze.privacyMode ? "[Hidden Tunnel]" : blaze.serverTunnelAddress)
                                            color: blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // Live Notice Feedback Banner inside Bar
                                Rectangle {
                                    visible: blaze.noticeBanner.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: noticeTxt.implicitHeight + 14
                                    radius: 4
                                    color: "#10281B"
                                    border.color: "#2D8A56"
                                    border.width: 1
                                    Text {
                                        id: noticeTxt
                                        anchors.fill: parent
                                        anchors.margins: 7
                                        text: blaze.sanitizePrivacyText(blaze.noticeBanner)
                                        color: "#6CF5A8"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                // Overlay Hotkey & Dock Settings Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: hkCol.implicitHeight + 20
                                    radius: blaze.themeRadiusCard
                                    color: "#10141E"
                                    border.color: blaze.themeBorderSubtle
                                    border.width: 1

                                    ColumnLayout {
                                        id: hkCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: "HOTKEYS & DOCK"
                                                color: blaze.themeTextMuted
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 9
                                                Layout.fillWidth: true
                                            }
                                            TactileButton {
                                                text: barWin.showHotkeyEditor ? "Done" : "Edit Hotkeys"
                                                variant: "ghost"
                                                fontSize: 9
                                                implicitHeight: 24
                                                onClicked: {
                                                    barWin.showHotkeyEditor = !barWin.showHotkeyEditor
                                                    if (barWin.showHotkeyEditor) {
                                                        barHkInput.text = blaze.blazeBarHotkey
                                                        privHkInput.text = blaze.privacyHotkey
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: !barWin.showHotkeyEditor
                                            text: "Toggle Bar: " + blaze.blazeBarHotkey +
                                                  (blaze.blazeBarHotkeyOk ? "" : " (in use)") +
                                                  "   |   Privacy: " + blaze.privacyHotkey
                                            color: blaze.themeTextSecondary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }

                                        ColumnLayout {
                                            visible: barWin.showHotkeyEditor
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Text { text: "Blaze Bar:"; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10; Layout.preferredWidth: 74 }
                                                TextField {
                                                    id: barHkInput
                                                    Layout.fillWidth: true
                                                    implicitHeight: 30
                                                    text: blaze.blazeBarHotkey
                                                    placeholderText: "Alt+B"
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    background: Rectangle { color: blaze.themeBgInput; border.color: barHkInput.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1; radius: 4 }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Text { text: "Privacy:"; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 10; Layout.preferredWidth: 74 }
                                                TextField {
                                                    id: privHkInput
                                                    Layout.fillWidth: true
                                                    implicitHeight: 30
                                                    text: blaze.privacyHotkey
                                                    placeholderText: "Alt+Shift+P"
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    background: Rectangle { color: blaze.themeBgInput; border.color: privHkInput.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1; radius: 4 }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Item { Layout.fillWidth: true }
                                                TactileButton {
                                                    text: "Save Hotkeys"
                                                    variant: "emerald"
                                                    fontSize: 9
                                                    implicitHeight: 28
                                                    onClicked: {
                                                        if (blaze.setBlazeBarHotkeys(barHkInput.text, privHkInput.text)) {
                                                            barWin.showHotkeyEditor = false
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Item { Layout.preferredHeight: 10 }
                            }
                        }

                        // -----------------------------------------------------
                        // TAB 3: LIVE CONSOLE (LIVE WITH PRIVACY MASKING)
                        // -----------------------------------------------------
                        ColumnLayout {
                            visible: blaze.blazeBarActiveTab === "console"
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                TextField {
                                    id: barConsoleSearch
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    placeholderText: "Filter live logs..."
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    leftPadding: 10
                                    onTextChanged: barWin.consoleFilter = text
                                    background: Rectangle { color: blaze.themeBgInput; border.color: barConsoleSearch.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1; radius: 4 }
                                }
                                TactileButton {
                                    text: "Clear"
                                    variant: "ghost"
                                    fontSize: 9
                                    implicitHeight: 32
                                    onClicked: blaze.clearLogs()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 5
                                color: "#090C12"
                                border.color: blaze.themeBorder
                                border.width: 1

                                ListView {
                                    id: barLogList
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    clip: true
                                    spacing: 2
                                    model: barWin.filteredBarLogs
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    onCountChanged: Qt.callLater(function() { barLogList.positionViewAtEnd() })

                                    delegate: Text {
                                        width: ListView.view ? ListView.view.width - 10 : 400
                                        text: modelData
                                        color: {
                                            var s = String(modelData)
                                            if (s.indexOf("ERROR") >= 0 || s.indexOf("FATAL") >= 0 || s.indexOf("Exception") >= 0) return "#FF7A85"
                                            if (s.indexOf("WARN") >= 0) return "#FFCA63"
                                            if (s.indexOf("[BLAZE]") >= 0 || s.indexOf("[SYNC]") >= 0) return "#6CF5A8"
                                            return "#C8D1E6"
                                        }
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }
                            }
                        }

                        // -----------------------------------------------------
                        // TAB 6: LOCAL SERVER QUICK CONTROL (LIVE)
                        // -----------------------------------------------------
                        ColumnLayout {
                            visible: blaze.blazeBarActiveTab === "server"
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    text: (blaze.selectedServerConfig && blaze.selectedServerConfig.name)
                                          ? blaze.selectedServerConfig.name
                                          : "No Local Server Configured"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                TactileButton {
                                    visible: Boolean(blaze.selectedServerConfig && blaze.selectedServerConfig.id)
                                    text: blaze.serverRunning ? "Stop Server" : "Start Server"
                                    variant: blaze.serverRunning ? "danger" : "emerald"
                                    fontSize: 10
                                    implicitHeight: 30
                                    enabledButton: !blaze.serverBusy
                                    onClicked: blaze.serverRunning ? blaze.stopSelectedServer() : blaze.startSelectedServer()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 5
                                color: "#090C12"
                                border.color: blaze.themeBorder
                                border.width: 1

                                ListView {
                                    id: barSrvLogList
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    clip: true
                                    spacing: 2
                                    model: blaze.serverLogs
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    onCountChanged: Qt.callLater(function() { barSrvLogList.positionViewAtEnd() })

                                    delegate: Text {
                                        width: ListView.view ? ListView.view.width - 10 : 400
                                        text: modelData
                                        color: "#C8D1E6"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }
                            }

                            RowLayout {
                                visible: blaze.serverRunning
                                Layout.fillWidth: true
                                spacing: 6
                                TextField {
                                    id: barSrvCmdField
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    placeholderText: "Send server command (e.g. say hello, list)..."
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 11
                                    leftPadding: 10
                                    onAccepted: {
                                        if (text.trim().length > 0) {
                                            blaze.sendServerCommand(text.trim())
                                            text = ""
                                        }
                                    }
                                    background: Rectangle { color: blaze.themeBgInput; border.color: barSrvCmdField.activeFocus ? blaze.accentBright : blaze.themeBorder; border.width: 1; radius: 4 }
                                }
                                TactileButton {
                                    text: "Send"
                                    variant: "primary"
                                    fontSize: 10
                                    implicitHeight: 34
                                    onClicked: {
                                        if (barSrvCmdField.text.trim().length > 0) {
                                            blaze.sendServerCommand(barSrvCmdField.text.trim())
                                            barSrvCmdField.text = ""
                                        }
                                    }
                                }
                            }
                        }

                        // -----------------------------------------------------
                        // MODULAR SLOTS FOR NEXT STAGES (HUB / PERF / FILES / NOTES)
                        // -----------------------------------------------------
                        ColumnLayout {
                            visible: blaze.blazeBarActiveTab === "hub" ||
                                     blaze.blazeBarActiveTab === "perf" ||
                                     blaze.blazeBarActiveTab === "files" ||
                                     blaze.blazeBarActiveTab === "notes"
                            anchors.centerIn: parent
                            width: parent.width - 48
                            spacing: 8

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: {
                                    if (blaze.blazeBarActiveTab === "hub") return "IN-BAR CONTENT HUB & DROP ZONE"
                                    if (blaze.blazeBarActiveTab === "perf") return "PERFORMANCE ANALYZER"
                                    if (blaze.blazeBarActiveTab === "files") return "INSTANCE FILES & SCREENSHOTS"
                                    return "SCRATCHPAD, MACROS & PLAYTHROUGH HELPER"
                                }
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 12
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: {
                                    if (blaze.blazeBarActiveTab === "hub")
                                        return "Modrinth & CurseForge browser, drag-and-drop (.jar, .zip, .litematic, URLs), and next-launch mod queue slot ready."
                                    if (blaze.blazeBarActiveTab === "perf")
                                        return "Live JVM CPU, RAM/Heap, GPU, and exception-spam / freeze watchdog slot ready."
                                    if (blaze.blazeBarActiveTab === "files")
                                        return "In-bar instance file manager and live F2 screenshot watcher slot ready."
                                    return "Per-world Markdown notes, coordinate calculator, command macros, potion/command crafter, and vanilla recipe browser slot ready."
                                }
                                color: blaze.themeTextMuted
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8
                                visible: blaze.blazeBarActiveTab === "files" && Boolean(barWin.activeInst.valid)
                                TactileButton {
                                    text: "Open Instance Folder"
                                    variant: "ghost"
                                    fontSize: 10
                                    implicitHeight: 32
                                    onClicked: blaze.openInstanceFolder(barWin.activeInst.id)
                                }
                                TactileButton {
                                    text: "Copy Latest Screenshot"
                                    variant: "primary"
                                    fontSize: 10
                                    implicitHeight: 32
                                    onClicked: blaze.copyLatestScreenshot()
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // BOTTOM STATUS FOOTER
                // =============================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    color: "#F2090C12"

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        color: blaze.themeDivider
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: blaze.privacyMode ? "Account: [Hidden]" : ("Account: " + blaze.accountName)
                            color: blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "Esc to close"
                            color: blaze.themeTextDim
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }
    }
}
