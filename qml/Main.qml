import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import BlazeLauncher
import "components"

ApplicationWindow {
    id: win
    visible: true
    width: 1280
    height: 780
    minimumWidth: 1040
    minimumHeight: 660
    title: "Blaze Launcher"
    color: "#0B0B11"
    flags: Qt.Window | Qt.FramelessWindowHint

    property string activeTab: "home"
    readonly property bool isMaximized: win.visibility === Window.Maximized

    Connections {
        target: blaze
        function onRequestAuthModal() {
            authModal.open()
        }
    }

    // Horizon-style Horizontal Top Navigation Tab Button
    component TopNavTab: Rectangle {
        id: navTab
        property string tabId: "home"
        property string label: "Home"
        property string iconKind: "home"
        readonly property bool selected: win.activeTab === tabId

        Layout.preferredHeight: 38
        Layout.preferredWidth: tabRow.implicitWidth + 26
        radius: 2
        color: selected ? "#1C1838" : (tabMouse.containsMouse ? "#141422" : "transparent")
        border.width: selected ? 1 : 0
        border.color: "#3E3378"

        // Active bottom accent bar
        Rectangle {
            visible: navTab.selected
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 2
            color: "#7C5CFF"
        }

        RowLayout {
            id: tabRow
            anchors.centerIn: parent
            spacing: 8

            Canvas {
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
                property color fg: navTab.selected ? "#B7A4FF" : (tabMouse.containsMouse ? "#F0F0FA" : "#9696B2")
                onFgChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = fg
                    ctx.fillStyle = fg
                    ctx.lineWidth = 1.6
                    ctx.lineJoin = "miter"
                    ctx.lineCap = "square"

                    if (navTab.iconKind === "home") {
                        ctx.beginPath()
                        ctx.moveTo(2, 8)
                        ctx.lineTo(8, 2.5)
                        ctx.lineTo(14, 8)
                        ctx.stroke()
                        ctx.strokeRect(4, 8, 8, 5.5)
                    } else if (navTab.iconKind === "mods") {
                        // Isometric cube icon
                        ctx.beginPath()
                        ctx.moveTo(8, 2)
                        ctx.lineTo(14, 5)
                        ctx.lineTo(14, 11)
                        ctx.lineTo(8, 14)
                        ctx.lineTo(2, 11)
                        ctx.lineTo(2, 5)
                        ctx.closePath()
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(2, 5)
                        ctx.lineTo(8, 8)
                        ctx.lineTo(14, 5)
                        ctx.moveTo(8, 8)
                        ctx.lineTo(8, 14)
                        ctx.stroke()
                    } else if (navTab.iconKind === "worlds") {
                        ctx.strokeRect(2.5, 2.5, 11, 11)
                        ctx.fillRect(2.5, 2.5, 11, 3.5)
                        ctx.beginPath()
                        ctx.moveTo(6, 9)
                        ctx.lineTo(10, 9)
                        ctx.stroke()
                    } else if (navTab.iconKind === "skins") {
                        // Player chestplate / skin silhouette
                        ctx.beginPath()
                        ctx.moveTo(5, 2.5)
                        ctx.lineTo(11, 2.5)
                        ctx.lineTo(14, 5.5)
                        ctx.lineTo(12, 8)
                        ctx.lineTo(11.5, 13.5)
                        ctx.lineTo(4.5, 13.5)
                        ctx.lineTo(4, 8)
                        ctx.lineTo(2, 5.5)
                        ctx.closePath()
                        ctx.stroke()
                    } else if (navTab.iconKind === "servers") {
                        // Stacked server blades
                        ctx.strokeRect(2, 2.5, 12, 4.5)
                        ctx.strokeRect(2, 9, 12, 4.5)
                        ctx.fillRect(4, 4, 2, 1.5)
                        ctx.fillRect(4, 10.5, 2, 1.5)
                    } else if (navTab.iconKind === "console") {
                        ctx.strokeRect(2, 2.5, 12, 11)
                        ctx.beginPath()
                        ctx.moveTo(4.5, 6)
                        ctx.lineTo(7, 8)
                        ctx.lineTo(4.5, 10)
                        ctx.moveTo(8.5, 10)
                        ctx.lineTo(11.5, 10)
                        ctx.stroke()
                    }
                }
            }

            Text {
                text: navTab.label
                color: navTab.selected ? "#FFFFFF" : (tabMouse.containsMouse ? "#ECECF8" : "#A6A6C2")
                font.family: blaze.pixelFontFamily
                font.pixelSize: 12
            }
        }

        MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                win.activeTab = navTab.tabId
                if (navTab.tabId === "worlds") blaze.refreshWorlds()
            }
        }
    }

    // Slim Frameless Window Control Button
    component WinBtn: Rectangle {
        id: wbtn
        property string kind: "min"
        signal triggered()
        Layout.preferredWidth: 38
        Layout.preferredHeight: 28
        radius: 0
        color: wMouse.containsMouse
               ? (kind === "close" ? "#D63644" : "#1C1C2C")
               : "transparent"

        Canvas {
            anchors.centerIn: parent
            width: 10
            height: 10
            property color fg: (wMouse.containsMouse && wbtn.kind === "close") ? "#FFFFFF" : "#9E9EB8"
            onFgChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = fg
                ctx.lineWidth = 1.4
                if (wbtn.kind === "min") {
                    ctx.beginPath()
                    ctx.moveTo(1, 5.5)
                    ctx.lineTo(9, 5.5)
                    ctx.stroke()
                } else if (wbtn.kind === "max") {
                    ctx.strokeRect(1.5, 1.5, 7, 7)
                } else {
                    ctx.beginPath()
                    ctx.moveTo(1.5, 1.5)
                    ctx.lineTo(8.5, 8.5)
                    ctx.moveTo(8.5, 1.5)
                    ctx.lineTo(1.5, 8.5)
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
        // 1. SLIM FRAMELESS WINDOW TITLEBAR (28px, matches Horizon top strip)
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            color: "#07070C"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                spacing: 8

                // Mini pixel Blaze emblem
                Rectangle {
                    Layout.preferredWidth: 12
                    Layout.preferredHeight: 12
                    color: "#7C5CFF"
                    Rectangle {
                        x: 3; y: 3; width: 6; height: 6
                        color: "#FFC266"
                    }
                }

                Text {
                    text: "Blaze Launcher"
                    color: "#9898B2"
                    font.family: "Segoe UI"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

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

                WinBtn {
                    kind: "min"
                    onTriggered: win.showMinimized()
                }
                WinBtn {
                    kind: "max"
                    onTriggered: {
                        if (win.isMaximized) win.showNormal()
                        else win.showMaximized()
                    }
                }
                WinBtn {
                    kind: "close"
                    onTriggered: Qt.quit()
                }
            }
        }

        // =====================================================================
        // 2. HORIZONTAL TOP NAVIGATION BAR (Home | Mods | Worlds | Skins | Servers | Console)
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 50
            color: "#0D0D15"

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: "#1F1F30"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 12
                spacing: 6

                TopNavTab { tabId: "home";    label: "Home";    iconKind: "home" }
                TopNavTab { tabId: "mods";    label: "Mods";    iconKind: "mods" }
                TopNavTab { tabId: "worlds";  label: "Worlds";  iconKind: "worlds" }
                TopNavTab { tabId: "skins";   label: "Skins";   iconKind: "skins" }
                TopNavTab { tabId: "servers"; label: "Servers"; iconKind: "servers" }
                TopNavTab { tabId: "console"; label: "Console"; iconKind: "console" }

                Item { Layout.fillWidth: true }

                // Account Pill (Right side of Top Nav, sharp pixel head with smooth: false!)
                Rectangle {
                    Layout.preferredHeight: 38
                    implicitWidth: accRow.implicitWidth + 20
                    radius: 2
                    color: accMouse.containsMouse ? "#191928" : "#12121E"
                    border.color: accMouse.containsMouse ? "#453B7D" : "#242438"
                    border.width: 1

                    RowLayout {
                        id: accRow
                        anchors.centerIn: parent
                        spacing: 9

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 1
                            color: "#1E1E2E"
                            border.color: "#343450"
                            border.width: 1

                            Image {
                                anchors.fill: parent
                                anchors.margins: 1
                                source: "image://blaze/head/" + blaze.skinRevision
                                smooth: false
                                cache: false
                            }
                        }

                        ColumnLayout {
                            spacing: 0
                            Text {
                                text: blaze.accountName
                                color: "#F4F4FC"
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }
                            Text {
                                text: blaze.accountType
                                color: "#8888A4"
                                font.family: "Segoe UI"
                                font.pixelSize: 10
                            }
                        }
                    }

                    MouseArea {
                        id: accMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: authModal.open()
                    }
                }

                // Settings Square Icon Button (Rightmost in Top Nav, matches Horizon sliders icon)
                Rectangle {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 2
                    readonly property bool isSettings: win.activeTab === "settings"
                    color: isSettings ? "#1C1838" : (setMouse.containsMouse ? "#191928" : "#12121E")
                    border.color: isSettings ? "#7C5CFF" : "#242438"
                    border.width: 1

                    Canvas {
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        property color fg: parent.isSettings ? "#C2B2FF" : "#B0B0CA"
                        onFgChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.strokeStyle = fg
                            ctx.fillStyle = fg
                            ctx.lineWidth = 1.5
                            // 3 vertical sliders icon (exact Horizon settings icon)
                            ctx.beginPath()
                            ctx.moveTo(3.5, 2); ctx.lineTo(3.5, 14)
                            ctx.moveTo(8,   2); ctx.lineTo(8,   14)
                            ctx.moveTo(12.5,2); ctx.lineTo(12.5,14)
                            ctx.stroke()
                            ctx.fillRect(2, 5, 3, 2)
                            ctx.fillRect(6.5, 9, 3, 2)
                            ctx.fillRect(11, 4, 3, 2)
                        }
                    }

                    MouseArea {
                        id: setMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.activeTab = "settings"
                    }
                }
            }
        }

        // =====================================================================
        // 3. DISMISSIBLE GLOBAL ERROR OR SUCCESS NOTICE BANNERS
        // =====================================================================
        Rectangle {
            visible: blaze.errorBanner.length > 0
            Layout.fillWidth: true
            implicitHeight: 36
            color: "#2C1117"

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: "#D94350"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 10

                Text {
                    text: blaze.errorBanner
                    color: "#FFD4D8"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                TactileButton {
                    text: "Open Console"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 24
                    onClicked: win.activeTab = "console"
                }

                TactileButton {
                    text: "Dismiss"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 24
                    onClicked: blaze.clearError()
                }
            }
        }

        Rectangle {
            visible: blaze.noticeBanner.length > 0 && blaze.errorBanner.length === 0
            Layout.fillWidth: true
            implicitHeight: 34
            color: "#15122E"

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: "#6945FF"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 10

                Text {
                    text: blaze.noticeBanner
                    color: "#D5CAFF"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                TactileButton {
                    text: "OK"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 22
                    onClicked: blaze.clearNotice()
                }
            }
        }

        // =====================================================================
        // 4. ACTIVE VIEW CONTENT AREA
        // =====================================================================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            HomeView {
                anchors.fill: parent
                visible: win.activeTab === "home"
                onRequestNewInstance: newInstanceModal.open()
                onRequestOpenTab: function(tabId) {
                    win.activeTab = tabId
                    if (tabId === "worlds") blaze.refreshWorlds()
                }
                onRequestEditInstance: instanceDetailModal.openSection("mods")
                onRequestExportInstance: instanceDetailModal.openSection("export")
            }

            WorldsView {
                anchors.fill: parent
                visible: win.activeTab === "worlds"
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

            ConsoleView {
                anchors.fill: parent
                visible: win.activeTab === "console"
            }

            SettingsView {
                anchors.fill: parent
                visible: win.activeTab === "settings"
            }

            // Placeholder view wired to be replaced immediately in Phase E
            Rectangle {
                anchors.fill: parent
                visible: win.activeTab === "servers"
                color: "#0C0C12"

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 8
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Quick Server Manager"
                        color: "#F4F4FC"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 18
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Module active in upcoming build phase."
                        color: "#8888A4"
                        font.pixelSize: 12
                    }
                }
            }
        }
    }

    // Frameless Window Resize Grips
    MouseArea {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 10
        height: 10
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
