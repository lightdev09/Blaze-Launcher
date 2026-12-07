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
    color: blaze.themeBgWindow
    flags: Qt.Window | Qt.FramelessWindowHint

    property string activeTab: "home"
    property bool viewingInstancePage: false
    property bool browsingInstanceContent: false
    property bool projectDetailScopedToInstance: true
    property bool projectDetailScopedToServer: false
    property string pendingHostServerInstanceId: ""
    property string pendingHostServerWorldFolder: ""
    property var projectNavStack: []

    function openHostServerModal(instanceId, worldFolder) {
        win.pendingHostServerInstanceId = instanceId || ""
        win.pendingHostServerWorldFolder = worldFolder || ""
        win.projectNavStack = []
        win.browsingInstanceContent = false
        win.viewingInstancePage = false
        win.activeTab = "servers"
        if (serversViewLoader.item && win.pendingHostServerInstanceId.length > 0) {
            var idToHost = win.pendingHostServerInstanceId
            var wfToHost = win.pendingHostServerWorldFolder
            win.pendingHostServerInstanceId = ""
            win.pendingHostServerWorldFolder = ""
            Qt.callLater(function() {
                if (serversViewLoader.item) serversViewLoader.item.openCreateFromInstance(idToHost, wfToHost)
            })
        }
    }
    readonly property bool viewingProjectDetail: projectNavStack.length > 0
    readonly property bool isMaximized: win.visibility === Window.Maximized

    readonly property string currentPageKey: {
        if (viewingProjectDetail) return "detail:" + projectNavStack.length
        if (activeTab === "home") {
            if (browsingInstanceContent) return "home:browse"
            if (viewingInstancePage) return "home:instance"
            return "home:dash"
        }
        return activeTab
    }

    function syncDiscordUiContext() {
        if (viewingProjectDetail && projectNavStack.length > 0) {
            var top = projectNavStack[projectNavStack.length - 1]
            blaze.setDiscordUiContext("project", top.projectType || "mod", top.title || "")
            return
        }
        if (activeTab === "home") {
            if (browsingInstanceContent) {
                var bt = (instanceContentBrowserLoader.item && instanceContentBrowserLoader.item.activeType)
                         ? instanceContentBrowserLoader.item.activeType : "mod"
                blaze.setDiscordUiContext("instance_browse", bt)
            } else if (viewingInstancePage) {
                var st = (homeViewLoader.item && homeViewLoader.item.activeSubTab)
                         ? homeViewLoader.item.activeSubTab : "mods"
                blaze.setDiscordUiContext("instance", st)
            } else {
                blaze.setDiscordUiContext("home")
            }
            return
        }
        if (activeTab === "mods") {
            var dt = (modsHubLoader.item && modsHubLoader.item.activeType)
                     ? modsHubLoader.item.activeType : "mod"
            blaze.setDiscordUiContext("discover", dt)
            return
        }
        blaze.setDiscordUiContext(activeTab)
    }

    onCurrentPageKeyChanged: syncDiscordUiContext()
    Component.onCompleted: syncDiscordUiContext()

    Timer {
        id: gcTimer
        interval: 320
        repeat: false
        property bool pendingClearPortraits: false
        onTriggered: {
            var clr = pendingClearPortraits
            pendingClearPortraits = false
            blaze.trimUiMemory(clr)
        }
    }

    function openInstanceContentBrowser(projectType, worldFolder) {
        projectNavStack = []
        activeTab = "home"
        viewingInstancePage = true
        browsingInstanceContent = true
        if (instanceContentBrowserLoader.item) {
            instanceContentBrowserLoader.item.openForSelected(projectType || "mod", worldFolder || "")
        }
    }

    function openProjectDetail(platform, projectId, title, iconKey, projectType, scopedToInstance, scopedToServer) {
        if (!projectId || projectId.length === 0) return
        if (scopedToInstance !== undefined) {
            projectDetailScopedToInstance = Boolean(scopedToInstance)
        }
        projectDetailScopedToServer = Boolean(scopedToServer)
        var next = projectNavStack.slice()
        next.push({
            platform: platform || "modrinth",
            projectId: projectId,
            title: title || "",
            iconKey: iconKey || "",
            projectType: projectType || "mod"
        })
        projectNavStack = next
        if (projectDetailLoader.item) {
            projectDetailLoader.item.resetViewState()
        }
        blaze.fetchProjectDetails(platform || "modrinth", projectId, title || "", iconKey || "", projectType || "mod")
    }

    function closeOrPopProjectDetail() {
        if (projectNavStack.length <= 1) {
            projectNavStack = []
            blaze.clearProjectDetailsCache()
            gcTimer.restart()
            return
        }
        var next = projectNavStack.slice(0, projectNavStack.length - 1)
        projectNavStack = next
        var top = next[next.length - 1]
        if (projectDetailLoader.item) {
            projectDetailLoader.item.resetViewState()
        }
        blaze.fetchProjectDetails(top.platform, top.projectId, top.title, top.iconKey, top.projectType)
    }

    function clearProjectDetail() {
        projectNavStack = []
        blaze.clearProjectDetailsCache()
        gcTimer.restart()
    }

    readonly property string pageTitle: {
        if (viewingProjectDetail)     return "PROJECT DETAILS"
        if (activeTab === "home") {
            if (browsingInstanceContent) return "ADD INSTANCE CONTENT"
            if (viewingInstancePage)     return "INSTANCE — " + blaze.selectedName.toUpperCase()
            return "HOME"
        }
        if (activeTab === "mods")     return "DISCOVER CONTENT"
        if (activeTab === "skins")    return "SKIN & CAPE SELECTOR"
        if (activeTab === "worlds")   return "QUICK PLAY"
        if (activeTab === "servers")  return "LOCAL SERVERS"
        if (activeTab === "console")  return "LIVE CONSOLE"
        if (activeTab === "settings") return "LAUNCHER SETTINGS"
        return "BLAZE LAUNCHER"
    }

    Connections {
        target: blaze
        function onRequestAuthModal() {
            authModal.open()
        }
        function onRequestMinimizeWindow() {
            win.showMinimized()
        }
        function onRequestRefocusWindow() {
            if (win.visibility === Window.Minimized) {
                win.showNormal()
            }
            win.raise()
            win.requestActivate()
        }
        function onRequestOpenConsoleTab() {
            win.projectNavStack = []
            win.browsingInstanceContent = false
            win.viewingInstancePage = false
            win.activeTab = "console"
        }
        function onRequestOpenCrashDiagnosisModal() {
            crashDiagnosisModal.open()
        }
        function onDependencyPromptReady(promptData) {
            dependencyPromptModal.openWithData(promptData)
        }
    }

    // =========================================================================
    // Beveled Left Navigation Icon Rail Button (Dead-Center 20x20 Icons)
    // =========================================================================
    component RailNavButton: Item {
        id: rbtn
        property string tabId: "home"
        property string tipText: "Home"
        property string iconKind: "home"
        readonly property bool selected: (tabId === "home")
                                         ? (win.activeTab === "home" && !win.viewingInstancePage && !win.browsingInstanceContent && !win.viewingProjectDetail)
                                         : (win.activeTab === tabId && !win.viewingProjectDetail)

        Layout.preferredWidth: 44
        Layout.preferredHeight: 44
        Layout.alignment: Qt.AlignHCenter

        // Active Molten Blaze bar on left rail edge (Volcanic & Classic only; Modern uses Modrinth circular pill)
        Rectangle {
            visible: rbtn.tabId === "settings" && !blaze.isModernTheme
            x: -11
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: rbtn.selected ? 26 : 0
            opacity: rbtn.selected ? 1.0 : 0.0
            color: blaze.accentBright
            Behavior on height { NumberAnimation { duration: 130; easing.type: Easing.OutQuart } }
            Behavior on opacity { NumberAnimation { duration: 100 } }
        }

        Rectangle {
            anchors.fill: parent
            color: (rbtn.selected || rMouse.containsMouse) ? blaze.themeBgFrame : "transparent"
            radius: blaze.isModernTheme ? Math.round(width / 2) : blaze.themeRadiusControl
            Behavior on color { ColorAnimation { duration: 110 } }

            Rectangle {
                id: navFace
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? Math.round(width / 2) : blaze.themeRadiusControl
                color: rbtn.selected
                       ? blaze.accentTint
                       : (rMouse.containsMouse ? blaze.themeBgCardHover : "transparent")
                border.width: blaze.isModernTheme
                              ? (rbtn.selected ? 1 : 0)
                              : ((rbtn.selected || rMouse.containsMouse) ? 1 : 0)
                border.color: rbtn.selected ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright) : blaze.themeBorderStrong
                Behavior on color { ColorAnimation { duration: 110 } }
                Behavior on border.color { ColorAnimation { duration: 110 } }

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    property color fg: rbtn.selected
                                       ? (blaze.isModernTheme ? blaze.accentBright : blaze.accentSoft)
                                       : (rMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                    property bool volcanic: blaze.isVolcanicTheme
                    property color bgFill: navFace.color
                    onFgChanged: requestPaint()
                    onVolcanicChanged: requestPaint()
                    onBgFillChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = fg
                        ctx.fillStyle = fg

                        if (volcanic) {
                            ctx.lineWidth = 1.8
                            ctx.lineCap = "square"
                            ctx.lineJoin = "miter"

                            if (rbtn.iconKind === "home") {
                                ctx.beginPath()
                                ctx.moveTo(2.5, 9.5); ctx.lineTo(10, 3); ctx.lineTo(17.5, 9.5)
                                ctx.moveTo(4.5, 8.5); ctx.lineTo(4.5, 16.5); ctx.lineTo(15.5, 16.5); ctx.lineTo(15.5, 8.5)
                                ctx.stroke()
                                ctx.strokeRect(8.5, 11.5, 3, 5)
                            } else if (rbtn.iconKind === "mods") {
                                // Volcanic voxel magnifying glass + pixel discovery sparkle
                                ctx.strokeRect(3.2, 3.4, 8.8, 8.8)
                                ctx.beginPath()
                                ctx.moveTo(12.2, 12.4); ctx.lineTo(16.6, 16.8)
                                ctx.stroke()
                                ctx.fillRect(15.0, 2.2, 1.8, 4.6)
                                ctx.fillRect(13.6, 3.6, 4.6, 1.8)
                            } else if (rbtn.iconKind === "skins") {
                                // Volcanic mini Minecraft player silhouette (clean blocky head + full-body outline)
                                ctx.lineWidth = 1.6
                                ctx.strokeRect(7.0, 2.0, 6.0, 4.8)
                                ctx.beginPath()
                                ctx.moveTo(4.0, 8.8)
                                ctx.lineTo(16.0, 8.8)
                                ctx.lineTo(16.0, 13.2)
                                ctx.lineTo(13.2, 13.2)
                                ctx.lineTo(13.2, 17.8)
                                ctx.lineTo(10.8, 17.8)
                                ctx.lineTo(10.8, 14.0)
                                ctx.lineTo(9.2, 14.0)
                                ctx.lineTo(9.2, 17.8)
                                ctx.lineTo(6.8, 17.8)
                                ctx.lineTo(6.8, 13.2)
                                ctx.lineTo(4.0, 13.2)
                                ctx.closePath()
                                ctx.stroke()
                            } else if (rbtn.iconKind === "worlds") {
                                // Volcanic Quick Play: angular octagon with crisp centered play triangle
                                ctx.beginPath()
                                ctx.moveTo(6.6, 3.0); ctx.lineTo(13.4, 3.0); ctx.lineTo(17.0, 6.6); ctx.lineTo(17.0, 13.4)
                                ctx.lineTo(13.4, 17.0); ctx.lineTo(6.6, 17.0); ctx.lineTo(3.0, 13.4); ctx.lineTo(3.0, 6.6)
                                ctx.closePath()
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(8.2, 6.6)
                                ctx.lineTo(13.8, 10.0)
                                ctx.lineTo(8.2, 13.4)
                                ctx.closePath()
                                ctx.fill()
                            } else if (rbtn.iconKind === "servers") {
                                ctx.strokeRect(3, 3.5, 14, 5)
                                ctx.strokeRect(3, 11.5, 14, 5)
                                ctx.fillRect(5.5, 5.2, 2, 1.6)
                                ctx.fillRect(5.5, 13.2, 2, 1.6)
                            } else if (rbtn.iconKind === "console") {
                                ctx.strokeRect(3, 3.5, 14, 13)
                                ctx.beginPath()
                                ctx.moveTo(6, 7.8); ctx.lineTo(8.8, 10); ctx.lineTo(6, 12.2)
                                ctx.moveTo(10.5, 12.2); ctx.lineTo(14, 12.2)
                                ctx.stroke()
                            } else if (rbtn.iconKind === "settings") {
                                ctx.beginPath()
                                ctx.moveTo(3, 6);  ctx.lineTo(17, 6)
                                ctx.moveTo(3, 10); ctx.lineTo(17, 10)
                                ctx.moveTo(3, 14); ctx.lineTo(17, 14)
                                ctx.stroke()
                                ctx.fillStyle = "#0B0D12"
                                ctx.fillRect(10, 4, 4, 4); ctx.fillRect(5, 8, 4, 4); ctx.fillRect(11, 12, 4, 4)
                                ctx.strokeRect(10, 4, 4, 4); ctx.strokeRect(5, 8, 4, 4); ctx.strokeRect(11, 12, 4, 4)
                            }
                        } else {
                            // Crisp smooth Lucide-style vector icons for Classic & Modern
                            ctx.lineWidth = 1.65
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"

                            if (rbtn.iconKind === "home") {
                                ctx.beginPath()
                                ctx.moveTo(2.8, 9.5); ctx.lineTo(10, 3.2); ctx.lineTo(17.2, 9.5)
                                ctx.moveTo(4.6, 8.6); ctx.lineTo(4.6, 16.4); ctx.lineTo(15.4, 16.4); ctx.lineTo(15.4, 8.6)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(8.2, 16.4); ctx.lineTo(8.2, 11.6); ctx.lineTo(11.8, 11.6); ctx.lineTo(11.8, 16.4)
                                ctx.stroke()
                            } else if (rbtn.iconKind === "mods") {
                                // Original Blaze Discover icon: Magnifying glass + 4-point sparkle star
                                ctx.beginPath()
                                ctx.arc(8.6, 8.8, 4.9, 0, Math.PI * 2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(12.2, 12.4); ctx.lineTo(16.4, 16.6)
                                ctx.stroke()
                                // Crisp 4-point discovery sparkle (top-right)
                                ctx.lineWidth = 1.35
                                ctx.beginPath()
                                ctx.moveTo(15.6, 2.4); ctx.lineTo(15.6, 6.2)
                                ctx.moveTo(13.7, 4.3); ctx.lineTo(17.5, 4.3)
                                ctx.stroke()
                            } else if (rbtn.iconKind === "skins") {
                                // Smooth mini Minecraft player silhouette (rounded blocky head + clean full-body outline)
                                ctx.lineWidth = 1.55
                                ctx.beginPath()
                                ctx.roundedRect(7.0, 2.0, 6.0, 4.8, 1.4, 1.4)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(4.2, 8.8)
                                ctx.lineTo(15.8, 8.8)
                                ctx.lineTo(15.8, 13.2)
                                ctx.lineTo(13.2, 13.2)
                                ctx.lineTo(13.2, 17.6)
                                ctx.lineTo(10.8, 17.6)
                                ctx.lineTo(10.8, 14.0)
                                ctx.lineTo(9.2, 14.0)
                                ctx.lineTo(9.2, 17.6)
                                ctx.lineTo(6.8, 17.6)
                                ctx.lineTo(6.8, 13.2)
                                ctx.lineTo(4.2, 13.2)
                                ctx.closePath()
                                ctx.stroke()
                            } else if (rbtn.iconKind === "worlds") {
                                // Clean Quick Play icon: circle with centered play triangle
                                ctx.beginPath()
                                ctx.arc(10, 10, 7.0, 0, Math.PI * 2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(8.3, 6.8)
                                ctx.lineTo(13.7, 10.0)
                                ctx.lineTo(8.3, 13.2)
                                ctx.closePath()
                                ctx.fill()
                            } else if (rbtn.iconKind === "servers") {
                                // Rounded stacked server blades with circular LEDs
                                ctx.beginPath()
                                ctx.roundedRect(3, 3.6, 14, 5.2, 1.8, 1.8)
                                ctx.roundedRect(3, 11.2, 14, 5.2, 1.8, 1.8)
                                ctx.stroke()
                                ctx.beginPath(); ctx.arc(6.2, 6.2, 1.0, 0, Math.PI * 2); ctx.fill()
                                ctx.beginPath(); ctx.arc(6.2, 13.8, 1.0, 0, Math.PI * 2); ctx.fill()
                            } else if (rbtn.iconKind === "console") {
                                ctx.beginPath()
                                ctx.roundedRect(2.8, 3.8, 14.4, 12.4, 2.2, 2.2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(6.0, 8.0); ctx.lineTo(8.8, 10.2); ctx.lineTo(6.0, 12.4)
                                ctx.moveTo(10.6, 12.4); ctx.lineTo(14.0, 12.4)
                                ctx.stroke()
                            } else if (rbtn.iconKind === "settings") {
                                // Smooth circular cog gear (Modrinth style)
                                ctx.beginPath()
                                ctx.arc(10, 10, 2.8, 0, Math.PI * 2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.arc(10, 10, 5.6, 0, Math.PI * 2)
                                ctx.stroke()
                                for (var g = 0; g < 8; ++g) {
                                    var ga = g * Math.PI / 4
                                    ctx.beginPath()
                                    ctx.moveTo(10 + Math.cos(ga) * 5.6, 10 + Math.sin(ga) * 5.6)
                                    ctx.lineTo(10 + Math.cos(ga) * 7.5, 10 + Math.sin(ga) * 7.5)
                                    ctx.stroke()
                                }
                            }
                        }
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
                win.projectNavStack = []
                win.browsingInstanceContent = false
                win.viewingInstancePage = false
                win.activeTab = rbtn.tabId
                if (rbtn.tabId === "worlds") blaze.refreshWorlds()
            }
        }

        ToolTip.visible: rMouse.containsMouse
        ToolTip.delay: 220
        ToolTip.text: rbtn.tipText
    }

    // Sharp Window Control Button
    component WinBtn: Rectangle {
        id: wbtn
        property string kind: "min"
        signal triggered()
        Layout.preferredWidth: 42
        Layout.preferredHeight: 34
        radius: blaze.isModernTheme ? 8 : blaze.themeRadiusSmall
        color: wMouse.containsMouse
               ? (kind === "close" ? "#C62D39" : blaze.themeBgCardHover)
               : "transparent"

        Canvas {
            anchors.centerIn: parent
            width: 12
            height: 12
            property color fg: (wMouse.containsMouse && wbtn.kind === "close") ? "#FFFFFF" : blaze.themeTextMuted
            onFgChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = fg
                ctx.lineWidth = 1.5
                if (wbtn.kind === "min") {
                    ctx.beginPath()
                    ctx.moveTo(2, 6)
                    ctx.lineTo(10, 6)
                    ctx.stroke()
                } else if (wbtn.kind === "max") {
                    ctx.strokeRect(2, 2, 8, 8)
                } else {
                    ctx.beginPath()
                    ctx.moveTo(2, 2); ctx.lineTo(10, 10)
                    ctx.moveTo(10, 2); ctx.lineTo(2, 10)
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

    // Translucent ambient backdrop glow for Modern glass theme (dynamically matches active accent color)
    Canvas {
        visible: blaze.themeGlassMode
        anchors.fill: parent
        property string acc: blaze.accentColor
        property bool light: blaze.isLightTheme
        onAccChanged: requestPaint()
        onLightChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)

            var hex = (acc || "#DC4E02").replace("#", "")
            var r = 220, g = 78, b = 2
            if (hex.length === 6) {
                var pr = parseInt(hex.substring(0, 2), 16)
                var pg = parseInt(hex.substring(2, 4), 16)
                var pb = parseInt(hex.substring(4, 6), 16)
                if (!isNaN(pr) && !isNaN(pg) && !isNaN(pb)) {
                    r = pr; g = pg; b = pb
                }
            }

            var g1 = ctx.createRadialGradient(width * 0.14, height * 0.08, 10, width * 0.14, height * 0.08, width * 0.56)
            g1.addColorStop(0.0, "rgba(" + r + "," + g + "," + b + "," + (light ? "0.14" : "0.22") + ")")
            g1.addColorStop(0.55, "rgba(" + r + "," + g + "," + b + "," + (light ? "0.05" : "0.08") + ")")
            g1.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
            ctx.fillStyle = g1
            ctx.fillRect(0, 0, width, height)

            var r2 = Math.min(255, Math.round(r * 0.85 + 32))
            var g2c = Math.min(255, Math.round(g * 0.85 + 32))
            var b2 = Math.min(255, Math.round(b * 0.85 + 32))
            var g2 = ctx.createRadialGradient(width * 0.88, height * 0.82, 10, width * 0.88, height * 0.82, width * 0.48)
            g2.addColorStop(0.0, "rgba(" + r2 + "," + g2c + "," + b2 + "," + (light ? "0.10" : "0.14") + ")")
            g2.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
            ctx.fillStyle = g2
            ctx.fillRect(0, 0, width, height)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // =====================================================================
        // 1. UNIFIED OREUI TOP HEADER BAR (52px height, seamless flow in Modern)
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            color: blaze.isModernTheme ? "transparent" : blaze.themeBgWindow

            Rectangle {
                visible: !blaze.isModernTheme
                anchors.bottom: parent.bottom
                width: parent.width
                height: 2
                color: blaze.themeBgFrame
            }
            Rectangle {
                visible: !blaze.isModernTheme
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2
                width: parent.width
                height: 1
                color: blaze.themeBgCardHover
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 13
                anchors.rightMargin: 10
                spacing: 12

                // Blaze Launcher Brand Icon + JetBrains Mono Wordmark
                RowLayout {
                    spacing: 10

                    Image {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        Layout.alignment: Qt.AlignVCenter
                        source: "qrc:/qt/qml/BlazeLauncher/assets/icons/blaze_launcher.png"
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                    }

                    Text {
                        text: "BLAZE LAUNCHER"
                        color: blaze.themeTextPrimary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        Layout.alignment: Qt.AlignVCenter
                    }
                }

                Rectangle { Layout.preferredWidth: 2; Layout.preferredHeight: 18; color: blaze.themeBorderSubtle; Layout.leftMargin: 2; Layout.rightMargin: 2 }

                Text {
                    text: win.pageTitle
                    color: blaze.themeTextMuted
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                    font.hintingPreference: Font.PreferFullHinting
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

                // Live Process / Download Activity Box
                Rectangle {
                    id: topActivityPill
                    readonly property bool taskBusy: blaze.downloadActive || blaze.isBusy || blaze.serverBusy
                    readonly property int taskPct: blaze.downloadActive ? blaze.modsProgress : (blaze.isBusy ? blaze.progressPercent : -1)
                    Layout.preferredHeight: 36
                    implicitWidth: Math.min(310, Math.max(186, statusPillRow.implicitWidth + 28))
                    color: blaze.themeBgFrame
                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusCard
                        color: (blaze.isRunning || blaze.serverRunning)
                               ? blaze.themeSuccessBg
                               : (topActivityPill.taskBusy ? blaze.accentTint : blaze.themeBgPopup)
                        border.width: 1
                        border.color: (blaze.isRunning || blaze.serverRunning)
                                      ? "#25B85B"
                                      : (topActivityPill.taskBusy ? blaze.accentBright : blaze.themeBorder)
                        clip: true

                        // Subtle embedded bottom progress fill strip inside header pill
                        Rectangle {
                            visible: topActivityPill.taskBusy && topActivityPill.taskPct >= 0
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            height: 2
                            width: Math.max(0, Math.min(parent.width, parent.width * (topActivityPill.taskPct / 100.0)))
                            color: blaze.accentBright
                            Behavior on width { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                        }
                    }

                    RowLayout {
                        id: statusPillRow
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        BlazeSpinner {
                            visible: topActivityPill.taskBusy
                            size: 20
                            running: topActivityPill.taskBusy
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Rectangle {
                            visible: !topActivityPill.taskBusy
                            Layout.preferredWidth: 8
                            Layout.preferredHeight: 8
                            Layout.alignment: Qt.AlignVCenter
                            radius: blaze.isVolcanicTheme ? 0 : 4
                            color: (blaze.isRunning || blaze.serverRunning)
                                   ? "#2AE86E"
                                   : blaze.themeTextDim
                        }

                        Text {
                            text: {
                                if (blaze.downloadActive) {
                                    var st = blaze.modsStatus.length > 0 ? blaze.modsStatus : (blaze.modsActivityTitle || "Downloading...")
                                    return blaze.modsProgress >= 0 ? (st + " (" + blaze.modsProgress + "%)") : st
                                }
                                if (blaze.isBusy) {
                                    return blaze.progressPercent > 0
                                           ? (blaze.statusText + " (" + blaze.progressPercent + "%)")
                                           : blaze.statusText
                                }
                                if (blaze.serverBusy) return blaze.serverStatus.length > 0 ? blaze.serverStatus : "Preparing server..."
                                if (blaze.isRunning && blaze.serverRunning) {
                                    return blaze.runningCount > 1
                                           ? (blaze.runningCount + " Clients & Server")
                                           : "Client & Server running"
                                }
                                if (blaze.isRunning) {
                                    return blaze.runningCount > 1
                                           ? (blaze.runningCount + " instances running")
                                           : blaze.statusText
                                }
                                if (blaze.serverRunning) return "Server online"
                                return "No instances running"
                            }
                            color: (blaze.isRunning || blaze.serverRunning)
                                   ? "#8BF5B1"
                                   : (topActivityPill.taskBusy ? blaze.accentSoft : blaze.themeTextMuted)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: blaze.runningCount > 0
                        cursorShape: blaze.runningCount > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (runningInstancesPopup.opened) runningInstancesPopup.close()
                            else runningInstancesPopup.open()
                        }
                    }

                    ToolTip.visible: pillHover.hovered && blaze.runningCount > 0
                    ToolTip.delay: 250
                    ToolTip.text: "Click to view or stop running instances"
                    HoverHandler { id: pillHover }

                    Popup {
                        id: runningInstancesPopup
                        x: Math.min(0, topActivityPill.width - width)
                        y: topActivityPill.height + 6
                        width: 332
                        padding: 12
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                        background: Rectangle {
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgPopup
                                border.color: "#25B85B"
                                border.width: 1
                            }
                        }

                        contentItem: ColumnLayout {
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "Running Instances (" + blaze.runningCount + ")"
                                    color: "#8BF5B1"
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 11
                                    Layout.fillWidth: true
                                }
                                TactileButton {
                                    visible: blaze.runningCount > 1
                                    text: "Stop All"
                                    variant: "danger"
                                    fontSize: 9
                                    implicitHeight: 26
                                    onClicked: {
                                        blaze.stopAllInstances()
                                        runningInstancesPopup.close()
                                    }
                                }
                            }

                            Repeater {
                                model: blaze.runningInstances
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    color: blaze.themeBgFrame
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: blaze.themeBgCardHover
                                        border.color: blaze.themeBorder
                                        border.width: 1
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        spacing: 8
                                        Image {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            source: modelData.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                            fillMode: Image.PreserveAspectFit
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                text: modelData.name || "Instance"
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: (modelData.loader || "Vanilla") + " " + (modelData.mcVersion || "")
                                                color: blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                            }
                                        }
                                        TactileButton {
                                            text: "Stop"
                                            variant: "danger"
                                            fontSize: 9
                                            implicitHeight: 28
                                            onClicked: {
                                                blaze.stopInstance(modelData.id)
                                                if (blaze.runningCount <= 1) runningInstancesPopup.close()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Blaze Bar Quick Launch & Privacy Mode Toggle Pills
                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 6

                    TactileButton {
                        visible: blaze.privacyMode
                        text: "PRIVACY ON"
                        variant: "danger"
                        fontSize: 9
                        implicitHeight: 32
                        onClicked: blaze.togglePrivacyMode()
                    }

                    TactileButton {
                        text: "Blaze Bar"
                        variant: blaze.blazeBarVisible ? "primary" : "ghost"
                        fontSize: 9
                        implicitHeight: 32
                        onClicked: blaze.toggleBlazeBar()
                    }
                }

                // Playing As Account Selector Box
                Rectangle {
                    Layout.preferredHeight: 38
                    Layout.preferredWidth: Math.min(244, Math.max(168, accContentRow.implicitWidth + 28))
                    color: blaze.themeBgFrame
                    radius: blaze.isModernTheme ? 10 : blaze.themeRadiusCard

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.isModernTheme ? 10 : blaze.themeRadiusCard
                        color: accHover.containsMouse ? blaze.themeBgCardHover : blaze.themeBgPopup
                        border.color: accHover.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder
                        border.width: 1
                    }

                    RowLayout {
                        id: accContentRow
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 12
                        spacing: 9

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            Layout.alignment: Qt.AlignVCenter
                            color: blaze.themeBgFrame
                            clip: true

                            Image {
                                anchors.fill: parent
                                anchors.margins: 1
                                source: "image://blaze/head/" + blaze.skinRevision
                                smooth: false
                                cache: false
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 1

                            Text {
                                text: blaze.privacyMode ? "Hidden Account" : blaze.accountName
                                color: blaze.themeTextPrimary
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 11
                                font.hintingPreference: Font.PreferFullHinting
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: blaze.accountType
                                color: "#858D9F"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Canvas {
                            Layout.preferredWidth: 12
                            Layout.preferredHeight: 8
                            Layout.alignment: Qt.AlignVCenter
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.fillStyle = "#969EB2"
                                ctx.fillRect(1, 1, 2, 2)
                                ctx.fillRect(3, 3, 2, 2)
                                ctx.fillRect(5, 5, 2, 2)
                                ctx.fillRect(7, 3, 2, 2)
                                ctx.fillRect(9, 1, 2, 2)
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

                // Frameless Window Controls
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
        // 2. MAIN BODY: LEFT NAVIGATION + INSTANCE LOGOS SIDEBAR | STAGE
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Rectangle {
                Layout.preferredWidth: 66
                Layout.fillHeight: true
                color: blaze.isModernTheme ? "transparent" : blaze.themeBgWindow

                Rectangle {
                    visible: !blaze.isModernTheme
                    anchors.right: parent.right
                    height: parent.height
                    width: 2
                    color: blaze.themeBgFrame
                }
                Rectangle {
                    visible: !blaze.isModernTheme
                    anchors.right: parent.right
                    anchors.rightMargin: 2
                    height: parent.height
                    width: 1
                    color: blaze.themeBgCardHover
                }

                // Gliding Active Rail Indicator Bar (Volcanic & Classic only; Modern uses circular pill)
                Rectangle {
                    visible: !blaze.isModernTheme
                    readonly property int topRailIndex: {
                        if (win.viewingProjectDetail) return -1
                        if (win.activeTab === "home") return (!win.viewingInstancePage && !win.browsingInstanceContent) ? 0 : -1
                        if (win.activeTab === "worlds") return 1
                        if (win.activeTab === "mods") return 2
                        if (win.activeTab === "skins") return 3
                        if (win.activeTab === "servers") return 4
                        if (win.activeTab === "console") return 5
                        return -1
                    }
                    x: 0
                    y: topRailIndex >= 0 ? (10 + topRailIndex * 50 + 9) : y
                    width: 3
                    height: 26
                    opacity: topRailIndex >= 0 ? 1.0 : 0.0
                    color: blaze.accentBright
                    Behavior on y { NumberAnimation { duration: 155; easing.type: Easing.OutQuart } }
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 10
                    anchors.bottomMargin: 12
                    spacing: 6

                    RailNavButton { tabId: "home";    tipText: "Home";                  iconKind: "home" }
                    RailNavButton { tabId: "worlds";  tipText: "Quick Play";            iconKind: "worlds" }
                    RailNavButton { tabId: "mods";    tipText: "Discover Mods & Packs"; iconKind: "mods" }
                    RailNavButton { tabId: "skins";   tipText: "Skin & Cape Selector";  iconKind: "skins" }
                    RailNavButton { tabId: "servers"; tipText: "Local Servers";         iconKind: "servers" }
                    RailNavButton { tabId: "console"; tipText: "Launcher Console";      iconKind: "console" }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 2
                        color: blaze.themeBgCardHover
                    }

                    // Single Canonical Instance Sidebar (Displays Official MC Logo or Custom Instance Logo!)
                    ListView {
                        id: railInstances
                        Layout.preferredWidth: 66
                        Layout.fillHeight: true
                        spacing: 8
                        clip: true
                        model: blaze.instances

                        delegate: Item {
                            id: railDel
                            width: 66
                            height: 44

                            readonly property bool isSel: Boolean(modelData.selected) && win.activeTab === "home" && win.viewingInstancePage && !win.viewingProjectDetail
                            readonly property bool isRun: Boolean(modelData.running)
                            readonly property bool hasMpUpd: Boolean(modelData.hasModpackUpdate) || Boolean(modelData.hasSyncUpdate)

                            // Left active indicator bar for selected instance
                            Rectangle {
                                x: 0
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: railDel.isSel ? 24 : 0
                                opacity: railDel.isSel ? 1.0 : 0.0
                                color: blaze.accentBright
                                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 130 } }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 42
                                height: 42
                                color: blaze.themeBgFrame

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: railDel.isSel
                                           ? blaze.accentTint
                                           : (instRailMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
                                    border.width: railDel.isSel ? 2 : 1
                                    border.color: railDel.isRun
                                                  ? "#2AE86E"
                                                  : (railDel.isSel ? blaze.accentBright : (instRailMouse.containsMouse ? "#3B4359" : blaze.themeBorder))
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                    Behavior on border.color { ColorAnimation { duration: 110 } }

                                    Image {
                                        anchors.centerIn: parent
                                        width: 28
                                        height: 28
                                        sourceSize: Qt.size(56, 56)
                                        asynchronous: true
                                        source: modelData.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }

                                Rectangle {
                                    visible: railDel.isRun
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    width: 10
                                    height: 10
                                    color: "#2AE86E"
                                    border.color: blaze.themeBgFrame
                                    border.width: 2
                                }

                                Rectangle {
                                    visible: railDel.hasMpUpd
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    width: 10
                                    height: 10
                                    color: "#F09B24"
                                    border.color: blaze.themeBgFrame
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
                                    win.projectNavStack = []
                                    win.browsingInstanceContent = false
                                    win.viewingInstancePage = true
                                    win.activeTab = "home"
                                }
                                onDoubleClicked: blaze.playInstance(modelData.id)
                            }

                            ToolTip.visible: instRailMouse.containsMouse
                            ToolTip.delay: 200
                            ToolTip.text: modelData.name + " (" + modelData.loader + " " + modelData.mcVersion + ")" +
                                          (railDel.hasMpUpd ? (" — Update available: " + (modelData.modpackLatestVersion || "new version")) : "")
                        }
                    }

                    // Quick [+] Create Instance Button (Dead-Center Symmetric Pixel Plus)
                    Item {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        Layout.alignment: Qt.AlignHCenter

                        Rectangle {
                            anchors.fill: parent
                            color: blaze.themeBgFrame
                            radius: blaze.isModernTheme ? Math.round(width / 2) : blaze.themeRadiusControl

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.isModernTheme ? Math.round(width / 2) : blaze.themeRadiusControl
                                color: plusMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard
                                border.color: plusMouse.containsMouse ? blaze.accentBright : blaze.themeBorder
                                border.width: 1

                                Canvas {
                                    anchors.centerIn: parent
                                    width: 16
                                    height: 16
                                    property color fg: plusMouse.containsMouse ? blaze.accentSoft : blaze.themeTextMuted
                                    property bool volcanic: blaze.isVolcanicTheme
                                    onFgChanged: requestPaint()
                                    onVolcanicChanged: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        if (volcanic) {
                                            ctx.fillStyle = fg
                                            ctx.fillRect(7, 2, 2, 12)
                                            ctx.fillRect(2, 7, 12, 2)
                                        } else {
                                            ctx.strokeStyle = fg
                                            ctx.lineWidth = 1.7
                                            ctx.lineCap = "round"
                                            ctx.beginPath()
                                            ctx.moveTo(8, 3); ctx.lineTo(8, 13)
                                            ctx.moveTo(3, 8); ctx.lineTo(13, 8)
                                            ctx.stroke()
                                        }
                                    }
                                }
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

            // Right Content Area + Toast Banners (Inset Rounded Top-Left Glass Stage in Modern)
            Item {
                id: stageShell
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                // Modern Seamless Inset Stage Surface (smooth 16px top-left curve; flush right & bottom)
                Rectangle {
                    visible: blaze.isModernTheme
                    anchors.fill: parent
                    anchors.rightMargin: -16
                    anchors.bottomMargin: -16
                    radius: 16
                    color: blaze.isLightTheme ? "#D8F6F8FC" : "#B80D1016"
                }

                // Modern Continuous Top + Left Curved Hairline Border
                Rectangle {
                    visible: blaze.isModernTheme
                    z: 80
                    anchors.fill: parent
                    anchors.rightMargin: -16
                    anchors.bottomMargin: -16
                    radius: 16
                    color: "transparent"
                    border.width: 1
                    border.color: blaze.isLightTheme ? "#220F172A" : "#1CFFFFFF"
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: blaze.isModernTheme ? 1 : 0
                    anchors.leftMargin: blaze.isModernTheme ? 1 : 0
                    spacing: 0

                // Global Error Banner (smooth slide-down & fade)
                Rectangle {
                    readonly property bool shown: blaze.errorBanner.length > 0
                    visible: Layout.preferredHeight > 0.5
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 42 : 0
                    opacity: shown ? 1.0 : 0.0
                    clip: true
                    color: "#2C1116"
                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: "#C62D39" }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 42
                        anchors.leftMargin: 18
                        anchors.rightMargin: 14
                        spacing: 10

                        Text {
                            text: blaze.errorBanner
                            color: "#FFD6DA"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        TactileButton {
                            text: "Console"
                            variant: "ghost"
                            fontSize: 10
                            implicitHeight: 28
                            onClicked: win.activeTab = "console"
                        }

                        TactileButton {
                            text: ""
                            iconKind: "close"
                            variant: "ghost"
                            implicitWidth: 28
                            implicitHeight: 28
                            ToolTip.visible: isHovered
                            ToolTip.delay: 300
                            ToolTip.text: "Dismiss"
                            onClicked: blaze.clearError()
                        }
                    }
                }

                // Global Notice Toast Banner (smooth slide-down & fade)
                Rectangle {
                    readonly property bool shown: blaze.noticeBanner.length > 0 && blaze.errorBanner.length === 0
                    visible: Layout.preferredHeight > 0.5
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 40 : 0
                    opacity: shown ? 1.0 : 0.0
                    clip: true
                    color: "#24180F"
                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: blaze.accentBright }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        anchors.leftMargin: 18
                        anchors.rightMargin: 14
                        spacing: 10

                        Text {
                            text: blaze.noticeBanner
                            color: "#FFDAB8"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        TactileButton {
                            text: ""
                            iconKind: "close"
                            variant: "ghost"
                            implicitWidth: 28
                            implicitHeight: 28
                            ToolTip.visible: isHovered
                            ToolTip.delay: 300
                            ToolTip.text: "Dismiss"
                            onClicked: blaze.clearNotice()
                        }
                    }
                }

                // Crisp Directional GPU Page Stage (horizontal depth nav, subtle vertical rail switch, zero black-flash)
                Item {
                    id: pageStage
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    property string prevPageKey: "home:dash"

                    function pageMeta(key) {
                        if (key.indexOf("detail:") === 0) return { depth: 2 + parseInt(key.substring(7), 10), rail: -1 }
                        if (key === "home:browse") return { depth: 2, rail: 0 }
                        if (key === "home:instance") return { depth: 1, rail: 0 }
                        if (key === "home:dash") return { depth: 0, rail: 0 }
                        if (key === "mods") return { depth: 0, rail: 1 }
                        if (key === "skins") return { depth: 0, rail: 2 }
                        if (key === "worlds") return { depth: 0, rail: 3 }
                        if (key === "servers") return { depth: 0, rail: 4 }
                        if (key === "console") return { depth: 0, rail: 5 }
                        if (key === "settings") return { depth: 0, rail: 6 }
                        return { depth: 0, rail: 0 }
                    }

                    Connections {
                        target: win
                        function onCurrentPageKeyChanged() {
                            var cur = pageStage.pageMeta(win.currentPageKey)
                            var prev = pageStage.pageMeta(pageStage.prevPageKey)
                            pageStage.prevPageKey = win.currentPageKey

                            stageFade.stop()
                            stageSlide.x = 0
                            stageSlide.y = 0

                            if (cur.depth !== prev.depth) {
                                // Forward / Back spatial navigation
                                stageSlideX.from = (cur.depth > prev.depth) ? 18 : -18
                                stageSlideY.from = 0
                            } else if (cur.rail !== prev.rail) {
                                // Rail tab switch: subtle directional nudge matching rail order
                                stageSlideX.from = 0
                                stageSlideY.from = (cur.rail > prev.rail) ? 9 : -9
                            } else {
                                stageSlideX.from = 0
                                stageSlideY.from = 0
                            }
                            stageFade.restart()
                        }
                    }

                    ParallelAnimation {
                        id: stageFade
                        NumberAnimation {
                            target: stageInner
                            property: "opacity"
                            from: 0.74
                            to: 1.0
                            duration: 110
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            id: stageSlideX
                            target: stageSlide
                            property: "x"
                            from: 0
                            to: 0
                            duration: 140
                            easing.type: Easing.OutQuart
                        }
                        NumberAnimation {
                            id: stageSlideY
                            target: stageSlide
                            property: "y"
                            from: 0
                            to: 0
                            duration: 125
                            easing.type: Easing.OutQuart
                        }
                    }

                    Item {
                        id: stageInner
                        anchors.fill: parent
                        transform: Translate { id: stageSlide; x: 0; y: 0 }

                        HomeDashboardView {
                            id: homeDashboard
                            objectName: "homeDashboard"
                            anchors.fill: parent
                            visible: !win.viewingProjectDetail && win.activeTab === "home" && !win.viewingInstancePage && !win.browsingInstanceContent
                            onRequestNewInstance: newInstanceModal.open()
                            onRequestOpenInstance: function(instanceId) {
                                blaze.selectInstance(instanceId)
                                win.browsingInstanceContent = false
                                win.viewingInstancePage = true
                                win.activeTab = "home"
                            }
                        }

                        // Loaded while inside an instance; unloaded on returning to Home or switching main tabs
                        Loader {
                            id: homeViewLoader
                            anchors.fill: parent
                            active: win.activeTab === "home" && win.viewingInstancePage
                            visible: !win.viewingProjectDetail && active && !win.browsingInstanceContent
                            source: active ? "components/HomeView.qml" : ""
                            onLoaded: if (item) item.objectName = "homeView"
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: homeViewLoader.item
                                function onRequestBackToHome() { win.viewingInstancePage = false }
                                function onRequestNewInstance() { newInstanceModal.open() }
                                function onRequestOpenTab(tabId) {
                                    win.projectNavStack = []
                                    win.browsingInstanceContent = false
                                    win.viewingInstancePage = false
                                    win.activeTab = tabId
                                    if (tabId === "worlds") blaze.refreshWorlds()
                                }
                                function onRequestBrowseHub(projectType, worldFolder) {
                                    win.openInstanceContentBrowser(projectType, worldFolder)
                                }
                                function onRequestInstanceSettings(sec) {
                                    instanceDetailModal.openSection(sec)
                                }
                                function onRequestOpenProject(platform, projectId, title, iconKey, projectType) {
                                    win.openProjectDetail(platform, projectId, title, iconKey, projectType, true)
                                }
                                function onRequestOpenVersionChangelog(platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType) {
                                    versionChangelogModal.openForVersion(platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType)
                                }
                                function onRequestOpenCrashDiagnosis() {
                                    crashDiagnosisModal.open()
                                }
                                function onRequestHostInstanceAsServer(instanceId) {
                                    win.openHostServerModal(instanceId, "")
                                }
                            }
                        }

                        // Unloaded when closed to immediately reclaim search card textures
                        Loader {
                            id: instanceContentBrowserLoader
                            anchors.fill: parent
                            active: win.activeTab === "home" && win.browsingInstanceContent
                            visible: !win.viewingProjectDetail && active
                            source: active ? "components/InstanceContentBrowserView.qml" : ""
                            onLoaded: if (item) item.objectName = "instanceContentBrowser"
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: instanceContentBrowserLoader.item
                                function onRequestBackToInstance() {
                                    win.browsingInstanceContent = false
                                    win.viewingInstancePage = true
                                }
                                function onRequestOpenProject(platform, projectId, title, iconKey, projectType) {
                                    win.openProjectDetail(platform, projectId, title, iconKey, projectType, true)
                                }
                            }
                        }

                        // Kept active while drilling into Project Details from Discover; unloaded on leaving Discover
                        Loader {
                            id: modsHubLoader
                            anchors.fill: parent
                            active: win.activeTab === "mods"
                            visible: !win.viewingProjectDetail && active
                            source: active ? "components/ModsBrowserView.qml" : ""
                            onLoaded: if (item) item.objectName = "modsHub"
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: modsHubLoader.item
                                function onRequestOpenProject(platform, projectId, title, iconKey, projectType) {
                                    win.openProjectDetail(platform, projectId, title, iconKey, projectType, false)
                                }
                                function onRequestPickInstanceInstall(platform, projectId, projectType, title, slug, iconKey, iconUrl) {
                                    installTargetModal.openForProject(platform, projectId, projectType, "", title, slug, iconKey, iconUrl)
                                }
                            }
                        }

                        // Unloaded immediately on close to reclaim gallery screenshots & markdown memory
                        Loader {
                            id: projectDetailLoader
                            anchors.fill: parent
                            active: win.viewingProjectDetail
                            visible: active
                            source: active ? "components/ProjectDetailView.qml" : ""
                            onLoaded: if (item) {
                                item.objectName = "projectDetailView"
                                item.scopedToInstance = Qt.binding(function() { return win.projectDetailScopedToInstance })
                                item.scopedToServer = Qt.binding(function() { return win.projectDetailScopedToServer })
                            }
                            Connections {
                                target: projectDetailLoader.item
                                function onRequestBack() { win.closeOrPopProjectDetail() }
                                function onRequestOpenProject(platform, projectId, title, iconKey, projectType) {
                                    win.openProjectDetail(platform, projectId, title, iconKey, projectType, win.projectDetailScopedToInstance, win.projectDetailScopedToServer)
                                }
                                function onRequestPickInstanceInstall(platform, projectId, projectType, versionId, title, slug, iconKey, iconUrl) {
                                    installTargetModal.openForProject(platform, projectId, projectType, versionId, title, slug, iconKey, iconUrl)
                                }
                            }
                        }

                        // Unloaded when leaving Skins so the 4x MSAA 3D OpenGL FBO & 3D portraits free GPU/RAM immediately
                        Loader {
                            id: skinsViewLoader
                            anchors.fill: parent
                            active: !win.viewingProjectDetail && win.activeTab === "skins"
                            visible: active
                            source: active ? "components/SkinsView.qml" : ""
                            onActiveChanged: if (!active) { gcTimer.pendingClearPortraits = true; gcTimer.restart() }
                        }

                        Loader {
                            id: worldsViewLoader
                            anchors.fill: parent
                            active: !win.viewingProjectDetail && win.activeTab === "worlds"
                            visible: active
                            source: active ? "components/WorldsView.qml" : ""
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: worldsViewLoader.item
                                function onRequestBrowseDatapacks(instanceId, worldFolder) {
                                    blaze.selectInstance(instanceId)
                                    win.openInstanceContentBrowser("datapack", worldFolder || "")
                                }
                                function onRequestHostWorldInServer(instanceId, worldFolder) {
                                    win.openHostServerModal(instanceId, worldFolder)
                                }
                            }
                        }

                        Loader {
                            id: serversViewLoader
                            anchors.fill: parent
                            active: win.activeTab === "servers"
                            visible: !win.viewingProjectDetail && active
                            source: active ? "components/ServersView.qml" : ""
                            onLoaded: {
                                if (item && win.pendingHostServerInstanceId.length > 0) {
                                    var idToHost = win.pendingHostServerInstanceId
                                    var wfToHost = win.pendingHostServerWorldFolder
                                    win.pendingHostServerInstanceId = ""
                                    win.pendingHostServerWorldFolder = ""
                                    Qt.callLater(function() {
                                        if (serversViewLoader.item) serversViewLoader.item.openCreateFromInstance(idToHost, wfToHost)
                                    })
                                }
                            }
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: serversViewLoader.item
                                function onRequestOpenProject(platform, projectId, title, iconKey, projectType) {
                                    win.openProjectDetail(platform, projectId, title, iconKey, projectType, false, true)
                                }
                            }
                        }

                        // Unloaded when not viewing Console so live JVM stdout never runs JS filtering while hidden
                        Loader {
                            id: consoleViewLoader
                            anchors.fill: parent
                            active: !win.viewingProjectDetail && win.activeTab === "console"
                            visible: active
                            source: active ? "components/ConsoleView.qml" : ""
                        }

                        Loader {
                            id: settingsViewLoader
                            anchors.fill: parent
                            active: !win.viewingProjectDetail && win.activeTab === "settings"
                            visible: active
                            source: active ? "components/SettingsView.qml" : ""
                            onActiveChanged: if (!active) gcTimer.restart()
                            Connections {
                                target: settingsViewLoader.item
                                function onRequestOpenAuthModal() { authModal.open() }
                            }
                        }
                    }

                    // =========================================================
                    // GLOBAL FLOATING LIVE DOWNLOAD & TASK PROGRESS DOCK
                    // =========================================================
                    Rectangle {
                        id: downloadProgressDock
                        objectName: "downloadProgressDock"
                        z: 60

                        property bool previewActive: false
                        property string previewTitle: "Installing Modpack"
                        property string previewDetail: "Downloading (18/42): sodium-fabric-0.9.4.jar"
                        property int previewPercent: 54

                        readonly property bool activeNow: blaze.downloadActive || blaze.isBusy || previewActive
                        readonly property string taskTitle: previewActive
                                                           ? previewTitle
                                                           : (blaze.downloadActive
                                                              ? (blaze.modsActivityTitle.length > 0 ? blaze.modsActivityTitle : "Downloading")
                                                              : "Preparing Minecraft")
                        readonly property string taskDetail: previewActive
                                                            ? previewDetail
                                                            : (blaze.downloadActive ? blaze.modsStatus : blaze.statusText)
                        readonly property int taskPercent: previewActive
                                                           ? previewPercent
                                                           : (blaze.downloadActive ? blaze.modsProgress : blaze.progressPercent)

                        visible: opacity > 0.01
                        opacity: activeNow ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: 20
                        anchors.bottomMargin: activeNow ? 20 : 8
                        Behavior on anchors.bottomMargin { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                        width: 404
                        height: dockCol.implicitHeight + 28
                        color: blaze.themeBgFrame

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgPopup
                            border.width: 1
                            border.color: blaze.accentBright

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 2
                                color: blaze.accentColor
                            }
                        }

                        ColumnLayout {
                            id: dockCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 16
                            anchors.rightMargin: 14
                            anchors.topMargin: 14
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                BlazeSpinner {
                                    size: 32
                                    running: downloadProgressDock.activeNow
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: downloadProgressDock.taskTitle.toUpperCase()
                                            color: "#F6F7FA"
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: downloadProgressDock.taskPercent >= 0 ? (downloadProgressDock.taskPercent + "%") : "..."
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: downloadProgressDock.taskDetail.length > 0 ? downloadProgressDock.taskDetail : "Working..."
                                        color: "#B8C1D6"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }
                                }

                                TactileButton {
                                    visible: !downloadProgressDock.previewActive
                                    Layout.alignment: Qt.AlignTop
                                    text: ""
                                    iconKind: "close"
                                    variant: "ghost"
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    ToolTip.visible: isHovered
                                    ToolTip.delay: 250
                                    ToolTip.text: "Cancel"
                                    onClicked: blaze.cancelActiveDownload()
                                }
                            }

                            // Crisp Beveled OreUI Progress Track
                            Rectangle {
                                id: progTrack
                                Layout.fillWidth: true
                                Layout.preferredHeight: 12
                                color: blaze.themeBgFrame

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: "#0C0E15"
                                    border.color: blaze.themeBorderSubtle
                                    border.width: 1
                                    clip: true

                                    // Determinate fill
                                    Rectangle {
                                        visible: downloadProgressDock.taskPercent >= 0
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: Math.max(0, Math.min(parent.width, parent.width * (downloadProgressDock.taskPercent / 100.0)))
                                        color: blaze.accentColor
                                        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 2
                                            color: blaze.accentSoft
                                        }
                                    }

                                    // Smooth Indeterminate Sweep when taskPercent < 0
                                    Rectangle {
                                        id: indetBar
                                        visible: downloadProgressDock.taskPercent < 0
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: parent.width * 0.34
                                        color: blaze.accentColor

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 2
                                            color: blaze.accentSoft
                                        }

                                        SequentialAnimation on x {
                                            running: downloadProgressDock.activeNow && downloadProgressDock.taskPercent < 0
                                            loops: Animation.Infinite
                                            NumberAnimation { from: -indetBar.width; to: progTrack.width; duration: 1150; easing.type: Easing.InOutCubic }
                                        }
                                    }
                                }
                            }
                        }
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

    // =========================================================================
    // TRUE LAZY-LOADED GLOBAL MODALS (Resolved via Qt.createComponent ONLY on open;
    // keeps Qt6QuickDialogs2 & Windows Explorer DUI70.dll completely unloaded at startup!)
    // =========================================================================
    function createLazyModal(qmlPath, hostProxy, wireFn) {
        if (hostProxy.popupObj) return hostProxy.popupObj
        var comp = Qt.createComponent(qmlPath)
        if (comp.status !== Component.Ready) {
            console.warn("Failed to load modal", qmlPath, comp.errorString())
            return null
        }
        var obj = comp.createObject(win, { parent: Overlay.overlay })
        if (!obj) return null
        hostProxy.popupObj = obj
        if (wireFn) wireFn(obj)
        obj.closed.connect(function() {
            Qt.callLater(function() {
                if (hostProxy.popupObj === obj && !obj.opened) {
                    hostProxy.popupObj = null
                    obj.destroy()
                    gcTimer.restart()
                }
            })
        })
        return obj
    }

    QtObject {
        id: authModal
        objectName: "authModal"
        property var popupObj: null
        function open() {
            var p = win.createLazyModal("components/AuthModal.qml", authModal, null)
            if (p) p.open()
        }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: newInstanceModal
        objectName: "newInstanceModal"
        property var popupObj: null
        function open() {
            var p = win.createLazyModal("components/NewInstanceModal.qml", newInstanceModal, null)
            if (p) p.open()
        }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: instanceDetailModal
        objectName: "instanceDetailModal"
        property var popupObj: null
        function openSection(sec) {
            var p = win.createLazyModal("components/InstanceDetailModal.qml", instanceDetailModal, function(obj) {
                obj.browseHubRequested.connect(function(projectType) {
                    win.openInstanceContentBrowser(projectType, "")
                })
            })
            if (p) p.openSection(sec)
        }
        function open() { openSection("general") }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: installTargetModal
        objectName: "installTargetModal"
        property var popupObj: null
        function openForProject(platform, projectId, projectType, versionId, title, slug, iconKey, iconUrl) {
            var p = win.createLazyModal("components/InstallTargetInstanceModal.qml", installTargetModal, function(obj) {
                obj.requestCreateInstance.connect(function() { newInstanceModal.open() })
            })
            if (p) p.openForProject(platform, projectId, projectType, versionId, title, slug, iconKey, iconUrl)
        }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: dependencyPromptModal
        objectName: "dependencyPromptModal"
        property var popupObj: null
        function openWithData(data) {
            var p = win.createLazyModal("components/DependencyPromptModal.qml", dependencyPromptModal, null)
            if (p) p.openWithData(data)
        }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: versionChangelogModal
        objectName: "versionChangelogModal"
        property var popupObj: null
        function openForVersion(platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType) {
            var p = win.createLazyModal("components/VersionChangelogModal.qml", versionChangelogModal, function(obj) {
                obj.requestOpenFullProject.connect(function(pl, pid, t, ik, pt) {
                    win.openProjectDetail(pl, pid, t, ik, pt, true)
                })
            })
            if (p) p.openForVersion(platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType)
        }
        function close() { if (popupObj) popupObj.close() }
    }

    QtObject {
        id: crashDiagnosisModal
        objectName: "crashDiagnosisModal"
        property var popupObj: null
        function open() {
            var p = win.createLazyModal("components/CrashDiagnosisModal.qml", crashDiagnosisModal, function(obj) {
                obj.requestBrowseHub.connect(function(projectType) {
                    win.openInstanceContentBrowser(projectType, "")
                })
                obj.requestOpenInstanceSettings.connect(function(sec) {
                    instanceDetailModal.openSection(sec)
                })
                obj.requestOpenLogsTab.connect(function() {
                    win.projectNavStack = []
                    win.browsingInstanceContent = false
                    win.viewingInstancePage = true
                    win.activeTab = "home"
                    blaze.refreshInstanceLogs()
                    Qt.callLater(function() {
                        if (homeViewLoader.item) homeViewLoader.item.activeSubTab = "logs"
                    })
                })
                obj.requestSwitchModVersion.connect(function(modRow) {
                    win.projectNavStack = []
                    win.browsingInstanceContent = false
                    win.viewingInstancePage = true
                    win.activeTab = "home"
                    Qt.callLater(function() {
                        if (homeViewLoader.item) {
                            homeViewLoader.item.activeSubTab = "mods"
                            homeViewLoader.item.openVersionSwitcher("mods", "mod", modRow)
                        }
                    })
                })
            })
            if (p) p.open()
        }
        function close() { if (popupObj) popupObj.close() }
    }

    // Floating Translucent Blaze Bar Overlay Window (Alt+B)
    BlazeBarWindow {
        id: blazeBarWindow
    }
}
