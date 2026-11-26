import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import BlazeLauncher
import "components"

ApplicationWindow {
    id: win
    visible: true
    width: 1300
    height: 800
    minimumWidth: 1060
    minimumHeight: 680
    title: "Blaze Launcher"
    color: "#0D0E12"
    flags: Qt.Window | Qt.FramelessWindowHint

    property string activeTab: "home"
    readonly property bool isMaximized: win.visibility === Window.Maximized

    readonly property string pageTitle: {
        if (activeTab === "home")     return "Library & Instances"
        if (activeTab === "mods")     return "Discover Content"
        if (activeTab === "skins")    return "Skin & Cape Selector"
        if (activeTab === "worlds")   return "Worlds"
        if (activeTab === "servers")  return "Local Servers"
        if (activeTab === "console")  return "Live Console"
        if (activeTab === "settings") return "Settings"
        return "Blaze Launcher"
    }

    Connections {
        target: blaze
        function onRequestAuthModal() {
            authModal.open()
        }
    }

    // =========================================================================
    // Sleek Left Navigation Icon Rail Button (with Hover Tooltip & Smooth Pill)
    // =========================================================================
    component RailNavButton: Item {
        id: rbtn
        property string tabId: "home"
        property string tipText: "Home"
        property string iconKind: "home"
        readonly property bool selected: win.activeTab === tabId

        Layout.preferredWidth: 42
        Layout.preferredHeight: 42
        Layout.alignment: Qt.AlignHCenter

        // Active Molten Blaze pill indicator on left edge
        Rectangle {
            visible: rbtn.selected
            x: -11
            anchors.verticalCenter: parent.verticalCenter
            width: 4
            height: 22
            radius: 2
            color: "#FF8A24"
        }

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: rbtn.selected
                   ? "#2A1B10"
                   : (rMouse.containsMouse ? "#1B1E26" : "transparent")
            border.width: rbtn.selected ? 1 : 0
            border.color: "#66FF8A24"
            Behavior on color { ColorAnimation { duration: 130 } }

            Canvas {
                anchors.centerIn: parent
                width: 20
                height: 20
                property color fg: rbtn.selected
                                   ? "#FF9838"
                                   : (rMouse.containsMouse ? "#F4F5F8" : "#8A91A2")
                onFgChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = fg
                    ctx.fillStyle = fg
                    ctx.lineWidth = 1.8
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"

                    if (rbtn.iconKind === "home") {
                        // Sleek Play/Library triangle
                        ctx.beginPath()
                        ctx.moveTo(5.5, 3.5)
                        ctx.lineTo(16.5, 10)
                        ctx.lineTo(5.5, 16.5)
                        ctx.closePath()
                        ctx.stroke()
                    } else if (rbtn.iconKind === "mods") {
                        // Discover Compass
                        ctx.beginPath()
                        ctx.arc(10, 10, 7.5, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(13.2, 6.8)
                        ctx.lineTo(11.2, 11.2)
                        ctx.lineTo(6.8, 13.2)
                        ctx.lineTo(8.8, 8.8)
                        ctx.closePath()
                        ctx.stroke()
                    } else if (rbtn.iconKind === "skins") {
                        // T-shirt / Skin icon (matches Modrinth's crisp tee icon)
                        ctx.beginPath()
                        ctx.moveTo(6.5, 3.5)
                        ctx.lineTo(8.2, 5.2)
                        ctx.lineTo(11.8, 5.2)
                        ctx.lineTo(13.5, 3.5)
                        ctx.lineTo(17.5, 6.2)
                        ctx.lineTo(15.5, 9.5)
                        ctx.lineTo(14, 8.5)
                        ctx.lineTo(14, 16.5)
                        ctx.lineTo(6, 16.5)
                        ctx.lineTo(6, 8.5)
                        ctx.lineTo(4.5, 9.5)
                        ctx.lineTo(2.5, 6.2)
                        ctx.closePath()
                        ctx.stroke()
                    } else if (rbtn.iconKind === "worlds") {
                        // Globe / Worlds icon
                        ctx.beginPath()
                        ctx.arc(10, 10, 7.2, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(3, 10); ctx.lineTo(17, 10)
                        ctx.moveTo(10, 2.8)
                        ctx.bezierCurveTo(6.5, 6.5, 6.5, 13.5, 10, 17.2)
                        ctx.moveTo(10, 2.8)
                        ctx.bezierCurveTo(13.5, 6.5, 13.5, 13.5, 10, 17.2)
                        ctx.stroke()
                    } else if (rbtn.iconKind === "servers") {
                        // Stacked server rack
                        ctx.strokeRect(3, 3.5, 14, 5.2)
                        ctx.strokeRect(3, 11.3, 14, 5.2)
                        ctx.fillRect(5.5, 5.4, 2, 1.5)
                        ctx.fillRect(5.5, 13.2, 2, 1.5)
                    } else if (rbtn.iconKind === "console") {
                        ctx.strokeRect(2.5, 3.5, 15, 13)
                        ctx.beginPath()
                        ctx.moveTo(6, 8)
                        ctx.lineTo(8.8, 10.2)
                        ctx.lineTo(6, 12.5)
                        ctx.moveTo(10.5, 12.5)
                        ctx.lineTo(14, 12.5)
                        ctx.stroke()
                    } else if (rbtn.iconKind === "settings") {
                        // Clean horizontal sliders icon
                        ctx.beginPath()
                        ctx.moveTo(3, 6);  ctx.lineTo(17, 6)
                        ctx.moveTo(3, 10); ctx.lineTo(17, 10)
                        ctx.moveTo(3, 14); ctx.lineTo(17, 14)
                        ctx.stroke()
                        ctx.fillStyle = "#0D0E12"
                        ctx.fillRect(10, 4, 4, 4)
                        ctx.fillRect(5, 8, 4, 4)
                        ctx.fillRect(11, 12, 4, 4)
                        ctx.strokeRect(10, 4, 4, 4)
                        ctx.strokeRect(5, 8, 4, 4)
                        ctx.strokeRect(11, 12, 4, 4)
                    }
                }
            }
        }

        MouseArea {
            id: rMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                win.activeTab = rbtn.tabId
                if (rbtn.tabId === "worlds") blaze.refreshWorlds()
            }
        }

        ToolTip.visible: rMouse.containsMouse
        ToolTip.delay: 250
        ToolTip.text: rbtn.tipText
    }

    // Window Control Button
    component WinBtn: Rectangle {
        id: wbtn
        property string kind: "min"
        signal triggered()
        Layout.preferredWidth: 42
        Layout.preferredHeight: 34
        radius: 6
        color: wMouse.containsMouse
               ? (kind === "close" ? "#E03B47" : "#1E212B")
               : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }

        Canvas {
            anchors.centerIn: parent
            width: 11
            height: 11
            property color fg: (wMouse.containsMouse && wbtn.kind === "close") ? "#FFFFFF" : "#9CA3B4"
            onFgChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = fg
                ctx.lineWidth = 1.4
                if (wbtn.kind === "min") {
                    ctx.beginPath()
                    ctx.moveTo(1.5, 6)
                    ctx.lineTo(9.5, 6)
                    ctx.stroke()
                } else if (wbtn.kind === "max") {
                    ctx.strokeRect(1.5, 1.5, 8, 8)
                } else {
                    ctx.beginPath()
                    ctx.moveTo(1.5, 1.5); ctx.lineTo(9.5, 9.5)
                    ctx.moveTo(9.5, 1.5); ctx.lineTo(1.5, 9.5)
                    ctx.stroke()
                }
            }
        }

        MouseArea {
            id: wMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: wbtn.triggered()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // =====================================================================
        // 1. UNIFIED SLEEK TOP HEADER BAR (50px height, Volcanic Graphite)
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 50
            color: "#0D0E12"

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: "#1D2029"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 15
                anchors.rightMargin: 10
                spacing: 12

                // Signature Blaze Flame Vector Emblem + Wordmark
                RowLayout {
                    spacing: 9

                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 9
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#FF9D3B" }
                            GradientStop { position: 1.0; color: "#E65112" }
                        }

                        Canvas {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.fillStyle = "#FFF7EB"
                                // Geometric Nether Blaze flame crown
                                ctx.beginPath()
                                ctx.moveTo(9, 1.5)
                                ctx.lineTo(13.5, 7.5)
                                ctx.lineTo(16, 5.5)
                                ctx.lineTo(14.5, 13.5)
                                ctx.lineTo(9, 16.5)
                                ctx.lineTo(3.5, 13.5)
                                ctx.lineTo(2, 5.5)
                                ctx.lineTo(4.5, 7.5)
                                ctx.closePath()
                                ctx.fill()

                                ctx.fillStyle = "#E85614"
                                ctx.beginPath()
                                ctx.moveTo(9, 7.5)
                                ctx.lineTo(11.5, 11.8)
                                ctx.lineTo(9, 14)
                                ctx.lineTo(6.5, 11.8)
                                ctx.closePath()
                                ctx.fill()
                            }
                        }
                    }

                    Text {
                        text: "blaze"
                        color: "#F6F7FA"
                        font.family: "Segoe UI"
                        font.pixelSize: 18
                        font.weight: Font.Black
                        font.letterSpacing: 0.4
                    }
                }

                // Vertical subtle divider
                Rectangle { width: 1; height: 18; color: "#232733"; Layout.leftMargin: 4; Layout.rightMargin: 2 }

                // Breadcrumb / Active View Title
                Text {
                    text: win.pageTitle
                    color: "#9DA4B5"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                // Draggable Window Space
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    DragHandler {
                        onActiveChanged: if (active) win.startSystemMove()
                    }
                    TapHandler {
                        onDoubleTapped: {
                            if (win.isMaximized) win.showNormal()
                            else win.showMaximized()
                        }
                    }
                }

                // Live Process / Download Activity Pill (Modrinth-style status pill)
                Rectangle {
                    Layout.preferredHeight: 32
                    implicitWidth: Math.min(260, statusPillRow.implicitWidth + 24)
                    radius: 16
                    color: (blaze.isRunning || blaze.serverRunning)
                           ? "#12291B"
                           : (blaze.isBusy ? "#291C10" : "#15171E")
                    border.width: 1
                    border.color: (blaze.isRunning || blaze.serverRunning)
                                  ? "#25B85B"
                                  : (blaze.isBusy ? "#FF8A24" : "#232733")

                    RowLayout {
                        id: statusPillRow
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 7
                            Layout.preferredHeight: 7
                            radius: 4
                            color: (blaze.isRunning || blaze.serverRunning)
                                   ? "#2AE86E"
                                   : (blaze.isBusy ? "#FF9636" : "#5A6072")
                        }

                        Text {
                            text: {
                                if (blaze.isBusy) return blaze.statusText
                                if (blaze.isRunning && blaze.serverRunning) return "Client & Server running"
                                if (blaze.isRunning) return blaze.statusText
                                if (blaze.serverRunning) return "Server online"
                                return "No instances running"
                            }
                            color: (blaze.isRunning || blaze.serverRunning)
                                   ? "#8BF5B1"
                                   : (blaze.isBusy ? "#FFCA99" : "#8E95A6")
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // Playing As Account Selector Pill (Generous width + zero overflow!)
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: Math.min(230, Math.max(158, accContentRow.implicitWidth + 24))
                    radius: 9
                    color: accHover.containsMouse ? "#1D2029" : "#15171E"
                    border.color: accHover.containsMouse ? "#383E4F" : "#252935"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }

                    RowLayout {
                        id: accContentRow
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 10
                        spacing: 9

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 5
                            color: "#222632"
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: "image://blaze/head/" + blaze.skinRevision
                                smooth: false
                                cache: false
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Text {
                                text: blaze.accountName
                                color: "#F4F5F8"
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: blaze.accountType
                                color: "#7F8698"
                                font.family: "Segoe UI"
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Canvas {
                            Layout.preferredWidth: 10
                            Layout.preferredHeight: 6
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.strokeStyle = "#8C93A4"
                                ctx.lineWidth = 1.5
                                ctx.beginPath()
                                ctx.moveTo(1, 1)
                                ctx.lineTo(5, 5)
                                ctx.lineTo(9, 1)
                                ctx.stroke()
                            }
                        }
                    }

                    MouseArea {
                        id: accHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: authModal.open()
                    }
                }

                // Native-style Frameless Window Buttons
                RowLayout {
                    spacing: 2
                    WinBtn { kind: "min"; onTriggered: win.showMinimized() }
                    WinBtn {
                        kind: "max"
                        onTriggered: {
                            if (win.isMaximized) win.showNormal()
                            else win.showMaximized()
                        }
                    }
                    WinBtn { kind: "close"; onTriggered: Qt.quit() }
                }
            }
        }

        // =====================================================================
        // 2. MAIN BODY: LEFT NAVIGATION + QUICK-INSTANCE RAIL | CONTENT STAGE
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Left Icon + Pinned Instances Rail (64px wide, Modrinth-inspired accessibility!)
            Rectangle {
                Layout.preferredWidth: 64
                Layout.fillHeight: true
                color: "#0D0E12"

                Rectangle {
                    anchors.right: parent.right
                    height: parent.height
                    width: 1
                    color: "#1D2029"
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 10
                    anchors.bottomMargin: 12
                    spacing: 6

                    RailNavButton { tabId: "home";    tipText: "Library & Instances"; iconKind: "home" }
                    RailNavButton { tabId: "mods";    tipText: "Discover Mods & Packs"; iconKind: "mods" }
                    RailNavButton { tabId: "skins";   tipText: "Skin & Cape Selector"; iconKind: "skins" }
                    RailNavButton { tabId: "worlds";  tipText: "Singleplayer Worlds"; iconKind: "worlds" }
                    RailNavButton { tabId: "servers"; tipText: "Local Servers";       iconKind: "servers" }
                    RailNavButton { tabId: "console"; tipText: "Game Console";        iconKind: "console" }

                    // Subtle Rail Divider
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        width: 28
                        height: 1
                        color: "#222530"
                    }

                    // Pinned Quick-Instance Dock (1-click jump to any instance from anywhere!)
                    ListView {
                        id: railInstances
                        Layout.preferredWidth: 64
                        Layout.fillHeight: true
                        spacing: 8
                        clip: true
                        model: blaze.instances

                        delegate: Item {
                            width: 64
                            height: 40

                            readonly property bool isSel: Boolean(modelData.selected) && win.activeTab === "home"
                            readonly property bool isRun: Boolean(modelData.running)

                            Rectangle {
                                anchors.centerIn: parent
                                width: 38
                                height: 38
                                radius: isSel ? 10 : 12
                                color: isSel
                                       ? "#2D1D11"
                                       : (instRailMouse.containsMouse ? "#1E222C" : "#161820")
                                border.width: 1.5
                                border.color: isRun
                                              ? "#2AE86E"
                                              : (isSel ? "#FF8A24" : "#272B38")
                                Behavior on radius { NumberAnimation { duration: 120 } }
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.badge || "MC"
                                    color: isSel ? "#FFAE63" : "#D5DAE6"
                                    font.family: "Segoe UI"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }

                                // Running emerald dot
                                Rectangle {
                                    visible: parent.parent.isRun
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: -2
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: "#2AE86E"
                                    border.color: "#0D0E12"
                                    border.width: 2
                                }
                            }

                            MouseArea {
                                id: instRailMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    blaze.selectInstance(modelData.id)
                                    win.activeTab = "home"
                                }
                                onDoubleClicked: blaze.playInstance(modelData.id)
                            }

                            ToolTip.visible: instRailMouse.containsMouse
                            ToolTip.delay: 200
                            ToolTip.text: modelData.name + " (" + modelData.loader + " " + modelData.mcVersion + ")"
                        }
                    }

                    // Quick [+] Create Instance Button right in Rail
                    Item {
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        Layout.alignment: Qt.AlignHCenter

                        Rectangle {
                            anchors.fill: parent
                            radius: 11
                            color: plusMouse.containsMouse ? "#252936" : "#161820"
                            border.color: plusMouse.containsMouse ? "#FF8A24" : "#262A36"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Text {
                                anchors.centerIn: parent
                                text: "+"
                                color: plusMouse.containsMouse ? "#FF9A3D" : "#9CA3B5"
                                font.family: "Segoe UI"
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: plusMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: newInstanceModal.open()
                        }

                        ToolTip.visible: plusMouse.containsMouse
                        ToolTip.delay: 200
                        ToolTip.text: "Create new instance"
                    }

                    RailNavButton { tabId: "settings"; tipText: "Launcher Settings"; iconKind: "settings" }
                }
            }

            // Right Content Area + Toast Banners
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Global Error Banner
                Rectangle {
                    visible: blaze.errorBanner.length > 0
                    Layout.fillWidth: true
                    implicitHeight: 40
                    color: "#2C1217"

                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#E04452" }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 14
                        spacing: 10

                        Text {
                            text: blaze.errorBanner
                            color: "#FFD6DA"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        TactileButton {
                            text: "View Console"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: win.activeTab = "console"
                        }

                        TactileButton {
                            text: "Dismiss"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 26
                            onClicked: blaze.clearError()
                        }
                    }
                }

                // Global Notice Toast Banner
                Rectangle {
                    visible: blaze.noticeBanner.length > 0 && blaze.errorBanner.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 38
                    color: "#241910"

                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#FF8A24" }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 14
                        spacing: 10

                        Text {
                            text: blaze.noticeBanner
                            color: "#FFDAB8"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        TactileButton {
                            text: "OK"
                            variant: "ghost"
                            fontSize: 11
                            implicitHeight: 24
                            onClicked: blaze.clearNotice()
                        }
                    }
                }

                // Fluid Animated Page Stage
                Item {
                    id: pageStage
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    onChildrenChanged: {}
                    Connections {
                        target: win
                        function onActiveTabChanged() {
                            stageFade.restart()
                        }
                    }

                    ParallelAnimation {
                        id: stageFade
                        NumberAnimation {
                            target: stageInner
                            property: "opacity"
                            from: 0.35
                            to: 1.0
                            duration: 150
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: stageInner
                            property: "y"
                            from: 6
                            to: 0
                            duration: 160
                            easing.type: Easing.OutCubic
                        }
                    }

                    Item {
                        id: stageInner
                        anchors.fill: parent

                        HomeView {
                            anchors.fill: parent
                            visible: win.activeTab === "home"
                            onRequestNewInstance: newInstanceModal.open()
                            onRequestOpenTab: function(tabId) {
                                win.activeTab = tabId
                                if (tabId === "worlds") blaze.refreshWorlds()
                            }
                            onRequestBrowseHub: function(projectType) {
                                win.activeTab = "mods"
                                modsHub.openWithType(projectType)
                            }
                            onRequestAdvancedModal: function(sec) {
                                instanceDetailModal.openSection(sec)
                            }
                        }

                        ModsBrowserView {
                            id: modsHub
                            anchors.fill: parent
                            visible: win.activeTab === "mods"
                        }

                        SkinsView {
                            anchors.fill: parent
                            visible: win.activeTab === "skins"
                        }

                        WorldsView {
                            anchors.fill: parent
                            visible: win.activeTab === "worlds"
                        }

                        ServersView {
                            anchors.fill: parent
                            visible: win.activeTab === "servers"
                        }

                        ConsoleView {
                            anchors.fill: parent
                            visible: win.activeTab === "console"
                        }

                        SettingsView {
                            anchors.fill: parent
                            visible: win.activeTab === "settings"
                        }
                    }
                }
            }
        }
    }

    MouseArea {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 12
        height: 12
        cursorShape: Qt.SizeFDiagCursor
        onPressed: win.startSystemResize(Qt.RightEdge | Qt.BottomEdge)
    }

    AuthModal { id: authModal }
    NewInstanceModal { id: newInstanceModal }
    InstanceDetailModal {
        id: instanceDetailModal
        onBrowseHubRequested: function(projectType) {
            win.activeTab = "mods"
            modsHub.openWithType(projectType)
        }
    }
}
