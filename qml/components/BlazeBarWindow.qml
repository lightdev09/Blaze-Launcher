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
    width: blaze.blazeBarWidth > 0 ? blaze.blazeBarWidth : 504
    height: blaze.blazeBarHeight > 0 ? blaze.blazeBarHeight : (Screen.height > 0 ? Screen.height : 1080)

    property string contentSubTab: "mods" // "mods" | "resourcepacks" | "shaderpacks" | "screenshots" | "files"
    property string contentSearch: ""
    property bool browsingAddContent: false
    property string hubPlatform: "modrinth" // "modrinth" | "curseforge"
    property string hubType: "mod" // "mod" | "resourcepack" | "shader"
    property string hubQuery: ""
    property int hubPage: 1
    property var pendingMenuItem: null
    property string pendingMenuKind: "" // "content" | "screenshot" | "file"

    function normContentKey(s) {
        return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, "")
    }

    function resolveHubInstallState(item) {
        if (!item) return "none"
        var st = String(item.installState || "")
        if (st === "installed" || st === "modpack" || st === "update") return st
        var list = []
        if (hubType === "resourcepack") list = blaze.instanceResourcePacks || []
        else if (hubType === "shader") list = blaze.instanceShaderPacks || []
        else list = blaze.instanceMods || []
        var pid = String(item.projectId || "")
        var slug = normContentKey(item.slug || "")
        var title = normContentKey(item.title || "")
        for (var i = 0; i < list.length; ++i) {
            var inst = list[i]
            if (pid.length > 0 && String(inst.projectId || "") === pid) {
                return Boolean(inst.fromModpack) ? "modpack" : "installed"
            }
            var iSlug = normContentKey(inst.slug || "")
            var iTitle = normContentKey(inst.projectTitle || "")
            var iFile = normContentKey(inst.displayName || "")
            if ((slug.length >= 3 && (iSlug === slug || iTitle === slug)) ||
                (title.length >= 3 && (iTitle === title || (iFile.length >= 3 && iFile.indexOf(title) >= 0)))) {
                return Boolean(inst.fromModpack) ? "modpack" : "installed"
            }
        }
        return "none"
    }

    Timer {
        id: hubSearchDebounce
        interval: 320
        repeat: false
        onTriggered: {
            if (barWin.browsingAddContent) {
                barWin.triggerHubSearch(1)
            }
        }
    }

    function openAddContentBrowser() {
        if (contentSubTab === "resourcepacks") hubType = "resourcepack"
        else if (contentSubTab === "shaderpacks") hubType = "shader"
        else hubType = "mod"
        hubQuery = ""
        hubPage = 1
        browsingAddContent = true
        blaze.checkInstalledContentUpdates()
        triggerHubSearch(1)
    }

    function triggerHubSearch(page) {
        var targetPage = (page !== undefined && page >= 1) ? page : 1
        hubPage = targetPage
        var ver = String(activeInst.mcVersion || blaze.selectedVersion || "")
        var ldr = (hubType === "mod") ? String(activeInst.loader || blaze.selectedLoader || "") : ""
        if (ldr.toLowerCase() === "vanilla") ldr = ""
        var sortBy = (hubPlatform === "curseforge") ? "popularity" : "downloads"
        blaze.searchMods(hubPlatform, hubQuery.trim(), hubType, ver, ldr, sortBy, targetPage)
    }

    readonly property var activeInst: blaze.activeBarInstance || ({})

    function syncBarTelemetryTarget() {
        if (typeof barTelemetry === "undefined" || !barTelemetry) return
        var inst = activeInst || ({})
        barTelemetry.setTargetInstance(
            String(inst.gameDir || ""),
            String(inst.name || ""),
            Number(inst.ramMb || 4096),
            Boolean(inst.isRunning)
        )
    }

    onActiveInstChanged: syncBarTelemetryTarget()
    Component.onCompleted: syncBarTelemetryTarget()

    readonly property var filteredPackItems: {
        var src = []
        if (contentSubTab === "mods") src = blaze.instanceMods || []
        else if (contentSubTab === "resourcepacks") src = blaze.instanceResourcePacks || []
        else if (contentSubTab === "shaderpacks") src = blaze.instanceShaderPacks || []
        var q = contentSearch.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var it = src[i]
            var dn = String(it.displayName || "").toLowerCase()
            var pt = String(it.projectTitle || "").toLowerCase()
            var au = String(it.author || "").toLowerCase()
            if (dn.indexOf(q) >= 0 || pt.indexOf(q) >= 0 || au.indexOf(q) >= 0) {
                out.push(it)
            }
        }
        return out
    }

    readonly property var filteredScreenshots: {
        var src = blaze.instanceScreenshots || []
        var q = contentSearch.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var fn = String(src[i].fileName || "").toLowerCase()
            if (fn.indexOf(q) >= 0) out.push(src[i])
        }
        return out
    }

    readonly property var filteredFiles: {
        var src = blaze.instanceFiles || []
        var q = contentSearch.trim().toLowerCase()
        if (q.length === 0) return src
        var out = []
        for (var i = 0; i < src.length; ++i) {
            var nm = String(src[i].name || "").toLowerCase()
            if (nm.indexOf(q) >= 0) out.push(src[i])
        }
        return out
    }

    onVisibleChanged: {
        if (visible) {
            requestActivate()
            barKeyScope.forceActiveFocus()
            if (contentSubTab === "screenshots") blaze.refreshInstanceScreenshots()
            else if (contentSubTab === "files") blaze.refreshInstanceFiles()
        } else {
            instActionMenu.close()
            itemContextMenu.close()
        }
    }

    // Qt also closes previously shown tool windows on quit. Rejecting the
    // event here leaves the launcher running with its global shortcuts held.
    onClosing: blaze.hideBlazeBar()

    // =========================================================================
    // REUSABLE LAUNCHER-THEMED COMPONENTS
    // =========================================================================
    component BarToggleSwitch: Rectangle {
        id: bts
        property bool checked: false
        property bool accentStyle: false // true = accent color (Privacy), false = emerald green (Mods)
        signal toggled()

        implicitWidth: 44
        implicitHeight: 24
        Layout.preferredWidth: 44
        Layout.maximumWidth: 44
        Layout.preferredHeight: 24
        Layout.fillWidth: false
        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        property bool animateReady: false
        Component.onCompleted: Qt.callLater(function() { bts.animateReady = true })

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: bts.checked
                   ? (bts.accentStyle
                      ? (btsMouse.containsMouse ? blaze.accentHover : blaze.accentColor)
                      : (btsMouse.containsMouse ? "#25BA52" : (blaze.isModernTheme ? "#1BD96A" : "#1FA347")))
                   : (btsMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
            border.width: blaze.isModernTheme ? (bts.checked ? 0 : 1) : 1
            border.color: bts.checked ? (bts.accentStyle ? blaze.accentSoft : "#5CE083") : blaze.themeBorder
            Behavior on color { enabled: bts.animateReady; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on border.color { enabled: bts.animateReady; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            y: blaze.isModernTheme ? 3 : 4
            width: blaze.isModernTheme ? 18 : 16
            height: blaze.isModernTheme ? 18 : 16
            radius: blaze.isModernTheme ? 9 : (blaze.isClassicTheme ? 2 : 0)
            x: bts.checked ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
            color: "#FFFFFF"
            border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
            border.width: blaze.isVolcanicTheme ? 1 : 0
            Behavior on x { enabled: bts.animateReady; NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: btsMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bts.toggled()
        }
    }

    component BarMenuRow: Rectangle {
        id: bmr
        property string label: ""
        property bool dangerItem: false
        property bool itemEnabled: true
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 32
        radius: blaze.themeRadiusControl
        opacity: itemEnabled ? 1.0 : 0.45
        color: (bmrArea.containsMouse && itemEnabled)
               ? (dangerItem ? blaze.themeDangerBg : blaze.themeBgCardHover)
               : "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 10
            text: bmr.label
            color: bmr.dangerItem ? blaze.themeDangerFg : blaze.themeTextPrimary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            elide: Text.ElideRight
        }

        MouseArea {
            id: bmrArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: bmr.itemEnabled
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: bmr.triggered()
        }
    }

    component BarFilterChip: Rectangle {
        id: bfc
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: bfcTxt.implicitWidth + 18
        implicitHeight: 28
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
            color: bfc.activeChip ? blaze.accentTint : (bfcMouse.containsMouse ? blaze.themeBgCardHover : blaze.themeBgCard)
            border.width: (blaze.isModernTheme && !bfc.activeChip && !bfcMouse.containsMouse) ? 0 : 1
            border.color: bfc.activeChip
                          ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright)
                          : (bfcMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeBorder)
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            Rectangle {
                visible: bfc.activeChip && blaze.isVolcanicTheme
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: blaze.accentBright
            }
        }

        Text {
            id: bfcTxt
            anchors.centerIn: parent
            text: bfc.label
            color: bfc.activeChip ? blaze.accentSoft : (bfcMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.pixelFontFamily
            font.pixelSize: 9
            font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
        }

        MouseArea {
            id: bfcMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bfc.picked()
        }
    }

    component BarSubTabPill: Rectangle {
        id: bstp
        property string tabId: ""
        property string label: ""
        property int badgeCount: -1
        readonly property bool selected: barWin.contentSubTab === tabId

        implicitWidth: bstpRow.implicitWidth + 16
        implicitHeight: 28
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl

        HoverHandler { id: bstpHover }

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: bstp.selected
                   ? blaze.accentTint
                   : (bstpHover.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
            border.color: bstp.selected
                          ? blaze.accentBright
                          : (bstpHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
            border.width: 1
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }
        }

        RowLayout {
            id: bstpRow
            anchors.centerIn: parent
            spacing: 5

            Text {
                text: bstp.label
                color: bstp.selected ? blaze.accentSoft : blaze.themeTextSecondary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 9
            }

            Rectangle {
                visible: bstp.badgeCount >= 0
                implicitWidth: Math.max(16, cntTxt.implicitWidth + 6)
                implicitHeight: 15
                radius: blaze.themeRadiusSmall
                color: bstp.selected ? blaze.accentColor : blaze.themeBgCard
                Text {
                    id: cntTxt
                    anchors.centerIn: parent
                    text: String(bstp.badgeCount)
                    color: bstp.selected ? "#FFFFFF" : blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 9
                    font.weight: Font.Bold
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                barWin.contentSubTab = bstp.tabId
                barWin.contentSearch = ""
                if (bstp.tabId === "screenshots") blaze.refreshInstanceScreenshots()
                else if (bstp.tabId === "files") blaze.refreshInstanceFiles()
            }
        }
    }

    component BarRailBtn: Item {
        id: brb
        property string tabId: ""
        property string tip: ""
        property string iconKind: ""
        readonly property bool selected: blaze.blazeBarActiveTab === tabId
        Layout.fillWidth: true
        Layout.preferredHeight: barTabRail.buttonHeight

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
            width: Math.min(36, brb.height)
            height: width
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

                    if (brb.iconKind === "quick") {
                        ctx.strokeRect(2.5, 2.5, 5.5, 5.5)
                        ctx.strokeRect(10, 2.5, 5.5, 5.5)
                        ctx.strokeRect(2.5, 10, 5.5, 5.5)
                        ctx.strokeRect(10, 10, 5.5, 5.5)
                    } else if (brb.iconKind === "settings") {
                        ctx.beginPath()
                        for (let i = 0; i < 32; ++i) {
                            const angle = (i + 0.5) * Math.PI / 16
                            const r = i % 4 < 2 ? 7.7 : 5.7
                            ctx.lineTo(9 + r * Math.cos(angle), 9 + r * Math.sin(angle))
                        }
                        ctx.closePath()
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(9, 9, 2.4, 0, Math.PI * 2)
                        ctx.stroke()
                    } else if (brb.iconKind === "tools") {
                        // Flask / crafting tool icon
                        ctx.beginPath()
                        ctx.moveTo(6.8, 2.5); ctx.lineTo(11.2, 2.5)
                        ctx.moveTo(7.8, 2.5); ctx.lineTo(7.8, 6.8); ctx.lineTo(3.4, 14.2)
                        ctx.lineTo(14.6, 14.2); ctx.lineTo(10.2, 6.8); ctx.lineTo(10.2, 2.5)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(5.6, 11.2); ctx.lineTo(12.4, 11.2)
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
                    } else if (brb.iconKind === "snapshots") {
                        // History / Snapshot rewind clock icon
                        ctx.beginPath()
                        ctx.arc(9.4, 9.2, 5.6, -Math.PI * 0.78, Math.PI * 1.2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(3.2, 5.2); ctx.lineTo(4.0, 8.2); ctx.lineTo(7.0, 7.2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(9.4, 6.2); ctx.lineTo(9.4, 9.4); ctx.lineTo(11.8, 10.8)
                        ctx.stroke()
                    } else if (brb.iconKind === "servers") {
                        ctx.strokeRect(2.5, 3.2, 13, 4.6)
                        ctx.strokeRect(2.5, 10.2, 13, 4.6)
                        ctx.fillRect(4.8, 4.9, 1.8, 1.4)
                        ctx.fillRect(4.8, 11.9, 1.8, 1.4)
                    } else if (brb.iconKind === "scratchpad") {
                        ctx.strokeRect(3.2, 2.2, 11.6, 13.6)
                        ctx.beginPath()
                        ctx.moveTo(5.8, 6.2); ctx.lineTo(12.2, 6.2)
                        ctx.moveTo(5.8, 9.2); ctx.lineTo(12.2, 9.2)
                        ctx.moveTo(5.8, 12.2); ctx.lineTo(10.0, 12.2)
                        ctx.stroke()
                    } else if (brb.iconKind === "skins") {
                        // Minecraft player head + shoulders icon
                        ctx.strokeRect(5.6, 2.4, 6.8, 6.4)
                        ctx.beginPath()
                        ctx.moveTo(3.2, 15.6)
                        ctx.lineTo(3.2, 12.2)
                        ctx.quadraticCurveTo(3.2, 10.6, 5.2, 10.6)
                        ctx.lineTo(12.8, 10.6)
                        ctx.quadraticCurveTo(14.8, 10.6, 14.8, 12.2)
                        ctx.lineTo(14.8, 15.6)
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
        ToolTip.delay: 320
        ToolTip.text: brb.tip
    }

    Loader {
        anchors.fill: parent
        active: blaze.hudEditing
        focus: active
        sourceComponent: HudEditor {
            inGame: true
            onFinished: blaze.endHudEditor()
        }
        onActiveChanged: if (!active && barWin.visible) barKeyScope.forceActiveFocus()
    }
    Timer {
        running: blaze.hudEditing
        interval: 250
        repeat: true
        onTriggered: blaze.refreshHudBounds()
    }

    // Full-height docked drawer (background dim handled by flicker-free native Win32 scrim)
    FocusScope {
        id: barKeyScope
        visible: !blaze.hudEditing
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: blaze.hideBlazeBar()

        Rectangle {
            id: shellCard
            anchors.fill: parent
            color: blaze.blazeBarActiveTab === "scratchpad" ? Qt.alpha(blaze.themeBgWindow, 0.86) : blaze.themeBgWindow
            border.color: blaze.privacyMode ? "#D97724" : blaze.themeBorderStrong
            border.width: 1

            // Crisp 2px accent edge strip facing the game screen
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
                    color: blaze.themeBgTopbar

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
                            radius: blaze.themeRadiusSmall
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

                // =============================================================
                // DISCREET WATCHDOG ALERT PILL (FREEZE / EXCEPTION SPAM)
                // =============================================================
                Rectangle {
                    visible: typeof barTelemetry !== "undefined" && barTelemetry.watchdogAlertActive
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? (wdAlertRow.implicitHeight + 12) : 0
                    color: blaze.themeDangerBg

                    RowLayout {
                        id: wdAlertRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 7
                            Layout.preferredHeight: 7
                            radius: 3.5
                            color: "#EF4444"
                            SequentialAnimation on opacity {
                                running: typeof barTelemetry !== "undefined" && barTelemetry.watchdogAlertActive
                                loops: Animation.Infinite
                                NumberAnimation { from: 1.0; to: 0.25; duration: 450 }
                                NumberAnimation { from: 0.25; to: 1.0; duration: 450 }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: barTelemetry.watchdogTitle
                                color: blaze.themeDangerFg
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 9
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: barTelemetry.watchdogDetail
                                color: blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            implicitWidth: anTxt.implicitWidth + 10
                            implicitHeight: 22
                            radius: blaze.themeRadiusSmall
                            color: anHov.hovered ? blaze.accentBright : blaze.themeBgCard
                            border.color: blaze.accentBright
                            border.width: 1
                            HoverHandler { id: anHov }
                            Text {
                                id: anTxt
                                anchors.centerIn: parent
                                text: "Analyze"
                                color: anHov.hovered ? "#0B0E14" : blaze.accentSoft
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    blaze.focusMainLauncherWindow()
                                    blaze.analyzeLatestInstanceCrash(-1)
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: klTxt.implicitWidth + 10
                            implicitHeight: 22
                            radius: blaze.themeRadiusSmall
                            color: klHov.hovered ? "#EF4444" : blaze.themeBgCard
                            border.color: blaze.themeDangerBorder
                            border.width: 1
                            HoverHandler { id: klHov }
                            Text {
                                id: klTxt
                                anchors.centerIn: parent
                                text: "Kill"
                                color: klHov.hovered ? "#FFFFFF" : blaze.themeDangerFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!barTelemetry.forceKillGame() && barWin.activeInst.id) {
                                        blaze.stopInstance(barWin.activeInst.id)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: 20
                            implicitHeight: 20
                            radius: blaze.themeRadiusSmall
                            color: dmHov.hovered ? blaze.themeBgCardHover : "transparent"
                            HoverHandler { id: dmHov }
                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: barTelemetry.dismissWatchdog()
                            }
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: blaze.themeDangerBorder
                    }
                }

                // =============================================================
                // BODY: ACTIVE TAB CONTENT + OUTER-EDGE TAB RAIL
                // =============================================================
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Outer-edge navigation
                    Rectangle {
                        id: barTabRail
                        // Keep the settings gear reachable on short displays.
                        readonly property int buttonHeight: Math.max(28, Math.min(42, Math.floor((height - 48) / 9)))
                        x: barWin.dockLeft ? 0 : (parent.width - width)
                        y: 0
                        width: 52
                        height: parent.height
                        color: blaze.themeBgRail

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: 4

                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: tabs.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: tabs
                                    width: parent.width
                                    spacing: 4
                                    BarRailBtn { tabId: "quick";      iconKind: "quick";      tip: "Quick Actions" }
                                    BarRailBtn { tabId: "tools";      iconKind: "tools";      tip: "Tools" }
                                    BarRailBtn { tabId: "scratchpad"; iconKind: "scratchpad"; tip: "ScratchPad" }
                                    BarRailBtn { tabId: "skins";      iconKind: "skins";      tip: "Skins and capes" }
                                    BarRailBtn { tabId: "console";    iconKind: "console";    tip: "Console" }
                                    BarRailBtn { tabId: "perf";       iconKind: "perf";       tip: "Performance Analyzer" }
                                    BarRailBtn { tabId: "snapshots";  iconKind: "snapshots";  tip: "Snapshot Manager" }
                                    BarRailBtn { tabId: "servers";    iconKind: "servers";    tip: "Server Control" }
                                }
                            }
                            BarRailBtn { tabId: "settings"; iconKind: "settings"; tip: "Blaze Bar settings" }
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

                        // =====================================================
                        // TAB 1: QUICK ACTIONS (PER MOCKUP)
                        // =====================================================
                        ColumnLayout {
                            visible: blaze.blazeBarActiveTab === "quick"
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            // 1. Active Running Instance Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: instCardCol.implicitHeight + 22
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard
                                    border.color: Boolean(barWin.activeInst.isRunning) ? "#27B85A" : blaze.themeBorder
                                    border.width: Boolean(barWin.activeInst.isRunning) ? 2 : 1
                                }

                                ColumnLayout {
                                    id: instCardCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 11
                                    spacing: 10

                                    // Top Row: Keep everything same here
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Rectangle {
                                            Layout.preferredWidth: 44
                                            Layout.preferredHeight: 44
                                            radius: blaze.themeRadiusSmall
                                            color: blaze.themeBgInput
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
                                                    text: barWin.activeInst.name || "No Instance Running"
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Rectangle {
                                                    implicitWidth: stTxt.implicitWidth + 10
                                                    implicitHeight: 17
                                                    radius: blaze.themeRadiusSmall
                                                    color: Boolean(barWin.activeInst.isRunning) ? blaze.themeSuccessBg : blaze.themeBgInput
                                                    border.color: Boolean(barWin.activeInst.isRunning) ? blaze.themeSuccessBorder : blaze.themeBorder
                                                    border.width: 1
                                                    Text {
                                                        id: stTxt
                                                        anchors.centerIn: parent
                                                        text: Boolean(barWin.activeInst.isRunning) ? "RUNNING" : "IDLE"
                                                        color: Boolean(barWin.activeInst.isRunning) ? blaze.themeSuccessFg : blaze.themeTextMuted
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

                                    // Bottom Row: [ STOP ] [ ... ]
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TactileButton {
                                            Layout.fillWidth: true
                                            text: "STOP"
                                            variant: "danger"
                                            fontSize: 11
                                            implicitHeight: 34
                                            enabledButton: Boolean(barWin.activeInst.valid) && Boolean(barWin.activeInst.isRunning)
                                            onClicked: blaze.stopInstance(barWin.activeInst.id)
                                        }

                                        TactileButton {
                                            id: instMoreBtn
                                            text: "..."
                                            variant: "ghost"
                                            fontSize: 11
                                            implicitWidth: 38
                                            implicitHeight: 34
                                            enabledButton: Boolean(barWin.activeInst.valid)
                                            onClicked: {
                                                var pt = instMoreBtn.mapToItem(barKeyScope, instMoreBtn.width - instActionMenu.width, instMoreBtn.height + 4)
                                                instActionMenu.x = Math.max(8, Math.min(barKeyScope.width - instActionMenu.width - 8, pt.x))
                                                instActionMenu.y = Math.max(8, Math.min(barKeyScope.height - instActionMenu.implicitHeight - 8, pt.y))
                                                instActionMenu.open()
                                            }
                                        }
                                    }
                                }
                            }

                            // 2. Privacy Mode Row (Single Toggle in Blaze Bar)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 48
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard
                                    border.color: blaze.privacyMode ? "#D97724" : blaze.themeBorder
                                    border.width: 1
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: "Privacy Mode"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            visible: blaze.privacyMode
                                            text: "IPs, paths & account masked (" + blaze.privacyHotkey + ")"
                                            color: "#FFCA63"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    BarToggleSwitch {
                                        checked: blaze.privacyMode
                                        accentStyle: true
                                        onToggled: blaze.togglePrivacyMode()
                                    }
                                }
                            }

                            // 3. Instance Mods & Content Browser Card (Launcher Styling, Fills Remaining Space)
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: contentDropArea.containsDrag ? blaze.accentTint : blaze.themeBgCard
                                    border.color: contentDropArea.containsDrag ? blaze.accentBright : blaze.themeBorder
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Behavior on border.color { ColorAnimation { duration: 120 } }
                                }

                                DropArea {
                                    id: contentDropArea
                                    anchors.fill: parent
                                    enabled: barWin.contentSubTab === "mods" ||
                                             barWin.contentSubTab === "resourcepacks" ||
                                             barWin.contentSubTab === "shaderpacks"
                                    onDropped: function(drop) {
                                        if (drop.hasUrls) {
                                            for (var i = 0; i < drop.urls.length; ++i) {
                                                blaze.importLocalContentFile(barWin.contentSubTab, drop.urls[i].toString())
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: !barWin.browsingAddContent
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    // Sub-tab Pills Strip (scrollable horizontally so all fit cleanly)
                                    Flickable {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        contentWidth: subTabRow.implicitWidth
                                        contentHeight: 30
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds

                                        RowLayout {
                                            id: subTabRow
                                            spacing: 5
                                            BarSubTabPill { tabId: "mods";          label: "Mods";           badgeCount: blaze.instanceMods.length }
                                            BarSubTabPill { tabId: "resourcepacks"; label: "Resource Packs"; badgeCount: blaze.instanceResourcePacks.length }
                                            BarSubTabPill { tabId: "shaderpacks";   label: "Shaders";        badgeCount: blaze.instanceShaderPacks.length }
                                            BarSubTabPill { tabId: "screenshots";   label: "Screenshots";    badgeCount: blaze.instanceScreenshots.length }
                                            BarSubTabPill { tabId: "files";         label: "Files";          badgeCount: -1 }
                                        }
                                    }

                                    // Search Input + Add Content Button (Launcher Style)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: contentSearchField
                                            Layout.fillWidth: true
                                            implicitHeight: 32
                                            text: barWin.contentSearch
                                            onTextChanged: barWin.contentSearch = text
                                            placeholderText: {
                                                if (barWin.contentSubTab === "mods") return "Search installed mods..."
                                                if (barWin.contentSubTab === "resourcepacks") return "Search resource packs..."
                                                if (barWin.contentSubTab === "shaderpacks") return "Search shaders..."
                                                if (barWin.contentSubTab === "screenshots") return "Search screenshots..."
                                                return "Filter files..."
                                            }
                                            placeholderTextColor: blaze.themeTextDim
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            leftPadding: 10
                                            background: Rectangle {
                                                color: blaze.themeBgFrame
                                                radius: blaze.themeRadiusControl
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusControl
                                                    color: blaze.themeBgInput
                                                    border.color: contentSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                                                    border.width: 1
                                                }
                                            }
                                        }

                                        TactileButton {
                                            visible: barWin.contentSubTab === "mods" ||
                                                     barWin.contentSubTab === "resourcepacks" ||
                                                     barWin.contentSubTab === "shaderpacks"
                                            text: ""
                                            iconKind: "plus"
                                            variant: "primary"
                                            implicitWidth: 32
                                            implicitHeight: 32
                                            ToolTip.visible: isHovered
                                            ToolTip.delay: 250
                                            ToolTip.text: "Add Content (Modrinth / CurseForge)"
                                            onClicked: barWin.openAddContentBrowser()
                                        }

                                        TactileButton {
                                            visible: barWin.contentSubTab === "files" && blaze.currentFilesSubpath.length > 0
                                            text: "Up"
                                            variant: "ghost"
                                            fontSize: 9
                                            implicitHeight: 32
                                            onClicked: blaze.navigateFilesUp()
                                        }
                                    }

                                    // Files Breadcrumb (only when Files sub-tab is active)
                                    Text {
                                        visible: barWin.contentSubTab === "files"
                                        text: "/" + (blaze.currentFilesSubpath || "")
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        elide: Text.ElideLeft
                                        Layout.fillWidth: true
                                    }

                                    // -----------------------------------------
                                    // SUB-TAB A: MODS / RESOURCE PACKS / SHADERS
                                    // -----------------------------------------
                                    Item {
                                        visible: barWin.contentSubTab === "mods" ||
                                                 barWin.contentSubTab === "resourcepacks" ||
                                                 barWin.contentSubTab === "shaderpacks"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            id: barPackList
                                            visible: barWin.filteredPackItems.length > 0
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 5
                                            cacheBuffer: 240
                                            boundsBehavior: Flickable.StopAtBounds
                                            model: barWin.filteredPackItems
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                id: bPackRow
                                                width: barPackList.width - (barPackList.ScrollBar.vertical.visible ? 10 : 0)
                                                height: 54
                                                color: blaze.themeBgFrame
                                                radius: blaze.themeRadiusCard

                                                HoverHandler { id: bpHover }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusCard
                                                    color: bpHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                                    border.color: bpHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                                                    border.width: 1
                                                    Behavior on color { ColorAnimation { duration: 80 } }
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 8
                                                    spacing: 8

                                                    // Icon Box
                                                    Rectangle {
                                                        Layout.preferredWidth: 34
                                                        Layout.preferredHeight: 34
                                                        Layout.alignment: Qt.AlignVCenter
                                                        color: blaze.themeBgFrame
                                                        radius: blaze.themeRadiusSmall
                                                        opacity: Boolean(modelData.enabled) ? 1.0 : 0.5

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            anchors.margins: blaze.themeFrameWidth
                                                            radius: blaze.themeRadiusSmall
                                                            color: blaze.themeBgPopup
                                                            border.color: Boolean(modelData.enabled) ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                                                            border.width: 1
                                                            clip: true

                                                            Image {
                                                                id: bpIconImg
                                                                anchors.fill: parent
                                                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                                                sourceSize: Qt.size(64, 64)
                                                                asynchronous: true
                                                                smooth: true
                                                                fillMode: Image.PreserveAspectCrop
                                                                visible: status === Image.Ready
                                                            }

                                                            Text {
                                                                visible: bpIconImg.status !== Image.Ready
                                                                anchors.centerIn: parent
                                                                text: String(modelData.projectTitle || modelData.displayName || "?").substring(0, 2).toUpperCase()
                                                                color: blaze.accentSoft
                                                                font.family: blaze.pixelFontFamily
                                                                font.pixelSize: 10
                                                            }
                                                        }
                                                    }

                                                    // Title + Author / Version
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        spacing: 2
                                                        opacity: Boolean(modelData.enabled) ? 1.0 : 0.52

                                                        Text {
                                                            text: (modelData.projectTitle && modelData.projectTitle.length > 0)
                                                                  ? modelData.projectTitle
                                                                  : (modelData.displayName || "")
                                                            color: blaze.themeTextPrimary
                                                            font.family: blaze.pixelFontFamily
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }

                                                        Text {
                                                            text: {
                                                                var parts = []
                                                                if (modelData.author && modelData.author.length > 0) parts.push("by " + modelData.author)
                                                                if (modelData.installedVersion && modelData.installedVersion.length > 0) parts.push(modelData.installedVersion)
                                                                else if (modelData.sizeLabel && modelData.sizeLabel.length > 0) parts.push(modelData.sizeLabel)
                                                                return parts.join("  |  ")
                                                            }
                                                            color: blaze.themeTextMuted
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 9
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    // Toggle Switch (Enable / Disable for next launch)
                                                    BarToggleSwitch {
                                                        checked: Boolean(modelData.enabled)
                                                        accentStyle: false
                                                        onToggled: blaze.toggleContentItem(barWin.contentSubTab, modelData.fileName)
                                                    }

                                                    // Compact Three-Dot Row Menu
                                                    TactileButton {
                                                        id: bpRowMoreBtn
                                                        text: "..."
                                                        variant: "ghost"
                                                        fontSize: 9
                                                        implicitWidth: 26
                                                        implicitHeight: 26
                                                        onClicked: {
                                                            barWin.pendingMenuItem = modelData
                                                            barWin.pendingMenuKind = "content"
                                                            var pt = bpRowMoreBtn.mapToItem(barKeyScope, bpRowMoreBtn.width - itemContextMenu.width, bpRowMoreBtn.height + 2)
                                                            itemContextMenu.x = Math.max(8, Math.min(barKeyScope.width - itemContextMenu.width - 8, pt.x))
                                                            itemContextMenu.y = Math.max(8, Math.min(barKeyScope.height - itemContextMenu.implicitHeight - 8, pt.y))
                                                            itemContextMenu.open()
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: barWin.filteredPackItems.length === 0
                                            anchors.centerIn: parent
                                            width: parent.width - 32
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.WordWrap
                                            text: barWin.contentSearch.length > 0
                                                  ? "No items match your filter."
                                                  : "No items installed here yet. Drop .jar or .zip files here to add them."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    // -----------------------------------------
                                    // SUB-TAB B: SCREENSHOTS GALLERY (2-COL GRID)
                                    // -----------------------------------------
                                    Item {
                                        visible: barWin.contentSubTab === "screenshots"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        GridView {
                                            id: barShotGrid
                                            visible: barWin.filteredScreenshots.length > 0
                                            anchors.fill: parent
                                            clip: true
                                            cellWidth: Math.floor((width - 8) / 2)
                                            cellHeight: Math.round(cellWidth * 0.62) + 28
                                            model: barWin.filteredScreenshots
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Item {
                                                width: barShotGrid.cellWidth
                                                height: barShotGrid.cellHeight

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: 4
                                                    color: blaze.themeBgFrame
                                                    radius: blaze.themeRadiusCard

                                                    HoverHandler { id: bsHover }

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        anchors.margins: blaze.themeFrameWidth
                                                        radius: blaze.themeRadiusCard
                                                        color: bsHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                                        border.color: bsHover.hovered ? blaze.accentBright : blaze.themeBorder
                                                        border.width: 1
                                                    }

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 4
                                                        spacing: 3

                                                        Item {
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            clip: true

                                                            Image {
                                                                anchors.fill: parent
                                                                source: modelData.fileUrl || ""
                                                                fillMode: Image.PreserveAspectCrop
                                                                asynchronous: true
                                                                sourceSize: Qt.size(280, 180)
                                                            }

                                                            TactileButton {
                                                                id: bsMoreBtn
                                                                visible: bsHover.hovered || (itemContextMenu.visible && barWin.pendingMenuKind === "screenshot" && barWin.pendingMenuItem && barWin.pendingMenuItem.fileName === modelData.fileName)
                                                                anchors.top: parent.top
                                                                anchors.right: parent.right
                                                                anchors.margins: 4
                                                                text: "..."
                                                                variant: "ghost"
                                                                fontSize: 9
                                                                implicitWidth: 26
                                                                implicitHeight: 24
                                                                onClicked: {
                                                                    barWin.pendingMenuItem = modelData
                                                                    barWin.pendingMenuKind = "screenshot"
                                                                    var pt = bsMoreBtn.mapToItem(barKeyScope, bsMoreBtn.width - itemContextMenu.width, bsMoreBtn.height + 2)
                                                                    itemContextMenu.x = Math.max(8, Math.min(barKeyScope.width - itemContextMenu.width - 8, pt.x))
                                                                    itemContextMenu.y = Math.max(8, Math.min(barKeyScope.height - itemContextMenu.implicitHeight - 8, pt.y))
                                                                    itemContextMenu.open()
                                                                }
                                                            }
                                                        }

                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: modelData.fileName || ""
                                                            color: blaze.themeTextSecondary
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 9
                                                            elide: Text.ElideMiddle
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: barWin.filteredScreenshots.length === 0
                                            anchors.centerIn: parent
                                            text: "No screenshots in this instance yet."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    // -----------------------------------------
                                    // SUB-TAB C: INSTANCE FILES BROWSER
                                    // -----------------------------------------
                                    Item {
                                        visible: barWin.contentSubTab === "files"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            id: barFilesList
                                            visible: barWin.filteredFiles.length > 0
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 4
                                            boundsBehavior: Flickable.StopAtBounds
                                            model: barWin.filteredFiles
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                width: barFilesList.width - (barFilesList.ScrollBar.vertical.visible ? 10 : 0)
                                                height: 40
                                                color: blaze.themeBgFrame
                                                radius: blaze.themeRadiusControl

                                                HoverHandler { id: bfHover }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusControl
                                                    color: bfHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                                    border.color: bfHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle
                                                    border.width: 1
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    anchors.rightMargin: 34
                                                    cursorShape: modelData.isDir ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: {
                                                        if (modelData.isDir) {
                                                            barWin.contentSearch = ""
                                                            blaze.navigateFiles(modelData.relPath)
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 6
                                                    spacing: 8

                                                    Rectangle {
                                                        implicitWidth: 30
                                                        implicitHeight: 18
                                                        radius: blaze.themeRadiusSmall
                                                        color: modelData.isDir ? blaze.accentTint : blaze.themeBgInput
                                                        border.color: modelData.isDir ? blaze.accentBorderMuted : blaze.themeBorder
                                                        border.width: 1
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: modelData.isDir ? "DIR" : "FILE"
                                                            color: modelData.isDir ? blaze.accentSoft : blaze.themeTextMuted
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 8
                                                            font.weight: Font.Bold
                                                        }
                                                    }

                                                    Text {
                                                        text: modelData.name || ""
                                                        color: blaze.themeTextPrimary
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }

                                                    Text {
                                                        visible: !modelData.isDir
                                                        text: modelData.sizeLabel || ""
                                                        color: blaze.themeTextMuted
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 9
                                                    }

                                                    TactileButton {
                                                        id: bfMoreBtn
                                                        text: "..."
                                                        variant: "ghost"
                                                        fontSize: 9
                                                        implicitWidth: 24
                                                        implicitHeight: 24
                                                        onClicked: {
                                                            barWin.pendingMenuItem = modelData
                                                            barWin.pendingMenuKind = "file"
                                                            var pt = bfMoreBtn.mapToItem(barKeyScope, bfMoreBtn.width - itemContextMenu.width, bfMoreBtn.height + 2)
                                                            itemContextMenu.x = Math.max(8, Math.min(barKeyScope.width - itemContextMenu.width - 8, pt.x))
                                                            itemContextMenu.y = Math.max(8, Math.min(barKeyScope.height - itemContextMenu.implicitHeight - 8, pt.y))
                                                            itemContextMenu.open()
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: barWin.filteredFiles.length === 0
                                            anchors.centerIn: parent
                                            text: "Folder is empty."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                    }
                                }

                                // =============================================
                                // IN-CARD MODRINTH / CURSEFORGE BROWSER VIEW
                                // =============================================
                                ColumnLayout {
                                    visible: barWin.browsingAddContent
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    // Header: [ <- ] + Instance-styled Modrinth / CurseForge FilterChips
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TactileButton {
                                            text: ""
                                            iconKind: "arrow_left"
                                            variant: "ghost"
                                            implicitWidth: 30
                                            implicitHeight: 28
                                            ToolTip.visible: isHovered
                                            ToolTip.delay: 250
                                            ToolTip.text: "Back to Installed Content"
                                            onClicked: {
                                                hubSearchDebounce.stop()
                                                barWin.browsingAddContent = false
                                            }
                                        }

                                        BarFilterChip {
                                            label: "Modrinth"
                                            activeChip: barWin.hubPlatform === "modrinth"
                                            onPicked: {
                                                if (barWin.hubPlatform !== "modrinth") {
                                                    barWin.hubPlatform = "modrinth"
                                                    barWin.triggerHubSearch(1)
                                                }
                                            }
                                        }

                                        BarFilterChip {
                                            label: "CurseForge"
                                            activeChip: barWin.hubPlatform === "curseforge"
                                            onPicked: {
                                                if (barWin.hubPlatform !== "curseforge") {
                                                    barWin.hubPlatform = "curseforge"
                                                    barWin.triggerHubSearch(1)
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    // Instance-styled Category FilterChips (Mods / Resource Packs / Shaders)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5

                                        BarFilterChip {
                                            label: "Mods"
                                            activeChip: barWin.hubType === "mod"
                                            onPicked: {
                                                if (barWin.hubType !== "mod") {
                                                    barWin.hubType = "mod"
                                                    barWin.triggerHubSearch(1)
                                                }
                                            }
                                        }
                                        BarFilterChip {
                                            label: "Resource Packs"
                                            activeChip: barWin.hubType === "resourcepack"
                                            onPicked: {
                                                if (barWin.hubType !== "resourcepack") {
                                                    barWin.hubType = "resourcepack"
                                                    barWin.triggerHubSearch(1)
                                                }
                                            }
                                        }
                                        BarFilterChip {
                                            label: "Shaders"
                                            activeChip: barWin.hubType === "shader"
                                            onPicked: {
                                                if (barWin.hubType !== "shader") {
                                                    barWin.hubType = "shader"
                                                    barWin.triggerHubSearch(1)
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    // Full-width Search Bar (auto-queries while typing + immediate on Enter)
                                    TextField {
                                        id: hubSearchField
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        text: barWin.hubQuery
                                        onTextChanged: {
                                            if (barWin.hubQuery !== text) {
                                                barWin.hubQuery = text
                                                hubSearchDebounce.restart()
                                            }
                                        }
                                        onAccepted: {
                                            hubSearchDebounce.stop()
                                            barWin.triggerHubSearch(1)
                                        }
                                        placeholderText: "Search " + (barWin.hubPlatform === "curseforge" ? "CurseForge" : "Modrinth") + "..."
                                        placeholderTextColor: blaze.themeTextDim
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 11
                                        leftPadding: 10
                                        background: Rectangle {
                                            color: blaze.themeBgFrame
                                            radius: blaze.themeRadiusControl
                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusControl
                                                color: blaze.themeBgInput
                                                border.color: hubSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder
                                                border.width: 1
                                            }
                                        }
                                    }

                                    // Status / Error Strip
                                    Text {
                                        visible: blaze.modsError.length > 0
                                        text: blaze.modsError
                                        color: blaze.themeDangerFg
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    // Results ListView (Content-Aware Installed Detection)
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        ListView {
                                            id: barHubResultsList
                                            visible: !blaze.searchBusy && blaze.modSearchResults.length > 0
                                            anchors.fill: parent
                                            clip: true
                                            spacing: 5
                                            cacheBuffer: 240
                                            boundsBehavior: Flickable.StopAtBounds
                                            model: blaze.modSearchResults
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            delegate: Rectangle {
                                                id: bHubRow
                                                width: barHubResultsList.width - (barHubResultsList.ScrollBar.vertical.visible ? 10 : 0)
                                                height: 62
                                                color: blaze.themeBgFrame
                                                radius: blaze.themeRadiusCard

                                                readonly property int contentRev: (blaze.instanceMods.length + blaze.instanceResourcePacks.length + blaze.instanceShaderPacks.length)
                                                readonly property string itemState: (contentRev >= 0) ? barWin.resolveHubInstallState(modelData) : "none"
                                                readonly property bool isAlreadyIn: itemState === "installed" || itemState === "modpack"
                                                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyProjectId === modelData.projectId

                                                HoverHandler { id: bhHover }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.themeRadiusCard
                                                    color: bhHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                                                    border.color: bHubRow.itemState === "update"
                                                                  ? "#B87822"
                                                                  : (bHubRow.isAlreadyIn
                                                                     ? "#255939"
                                                                     : (bhHover.hovered ? blaze.themeBorderStrong : blaze.themeBorderSubtle))
                                                    border.width: 1
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 8
                                                    spacing: 8

                                                    Rectangle {
                                                        Layout.preferredWidth: 38
                                                        Layout.preferredHeight: 38
                                                        Layout.alignment: Qt.AlignVCenter
                                                        color: blaze.themeBgFrame
                                                        radius: blaze.themeRadiusSmall

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            anchors.margins: blaze.themeFrameWidth
                                                            radius: blaze.themeRadiusSmall
                                                            color: blaze.themeBgPopup
                                                            border.color: blaze.themeBorderStrong
                                                            border.width: 1
                                                            clip: true

                                                            Image {
                                                                id: bhIconImg
                                                                anchors.fill: parent
                                                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                                                sourceSize: Qt.size(72, 72)
                                                                asynchronous: true
                                                                smooth: true
                                                                fillMode: Image.PreserveAspectCrop
                                                                visible: status === Image.Ready
                                                            }

                                                            Text {
                                                                visible: bhIconImg.status !== Image.Ready
                                                                anchors.centerIn: parent
                                                                text: String(modelData.title || "MC").substring(0, 2).toUpperCase()
                                                                color: blaze.accentSoft
                                                                font.family: blaze.pixelFontFamily
                                                                font.pixelSize: 10
                                                            }
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        spacing: 2

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Text {
                                                                text: modelData.title || ""
                                                                color: blaze.themeTextPrimary
                                                                font.family: blaze.pixelFontFamily
                                                                font.pixelSize: 11
                                                                elide: Text.ElideRight
                                                                Layout.fillWidth: true
                                                            }
                                                            Text {
                                                                visible: (modelData.downloadsLabel || "").length > 0
                                                                text: modelData.downloadsLabel || ""
                                                                color: blaze.themeTextMuted
                                                                font.family: blaze.monoFontFamily
                                                                font.pixelSize: 9
                                                            }
                                                        }

                                                        Text {
                                                            text: modelData.summary || ""
                                                            color: blaze.themeTextMuted
                                                            font.family: blaze.uiFontFamily
                                                            font.pixelSize: 10
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    TactileButton {
                                                        text: {
                                                            if (bHubRow.isThisBusy) return "..."
                                                            if (bHubRow.itemState === "modpack") return "In Pack"
                                                            if (bHubRow.itemState === "installed") return "Installed"
                                                            if (bHubRow.itemState === "update") return "Update"
                                                            return "Install"
                                                        }
                                                        iconKind: (!bHubRow.isThisBusy && bHubRow.isAlreadyIn) ? "check" : ""
                                                        variant: {
                                                            if (bHubRow.isThisBusy || bHubRow.isAlreadyIn) return "ghost"
                                                            if (bHubRow.itemState === "update") return "amber"
                                                            return "primary"
                                                        }
                                                        opacity: bHubRow.isAlreadyIn ? 0.5 : 1.0
                                                        fontSize: 9
                                                        implicitWidth: bHubRow.isAlreadyIn ? 82 : 68
                                                        implicitHeight: 28
                                                        enabledButton: !blaze.modsBusy && !bHubRow.isAlreadyIn
                                                        onClicked: {
                                                            blaze.installOrUpdateProject(
                                                                modelData.platform,
                                                                modelData.projectId,
                                                                modelData.projectType,
                                                                modelData.title,
                                                                modelData.slug || "",
                                                                modelData.installedFileName || "",
                                                                modelData.iconUrl || ""
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: blaze.searchBusy || blaze.modSearchResults.length === 0
                                            anchors.centerIn: parent
                                            text: blaze.searchBusy ? "Searching..." : "No results found for this instance version."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                        }
                                    }

                                    // Compact Pagination Footer
                                    RowLayout {
                                        visible: blaze.modsTotalPages > 1
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TactileButton {
                                            text: "Prev"
                                            variant: "ghost"
                                            fontSize: 9
                                            implicitHeight: 26
                                            enabledButton: barWin.hubPage > 1 && !blaze.searchBusy
                                            onClicked: barWin.triggerHubSearch(barWin.hubPage - 1)
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: "Page " + barWin.hubPage + " / " + Math.max(1, blaze.modsTotalPages)
                                            color: blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                        }

                                        TactileButton {
                                            text: "Next"
                                            variant: "ghost"
                                            fontSize: 9
                                            implicitHeight: 26
                                            enabledButton: barWin.hubPage < blaze.modsTotalPages && !blaze.searchBusy
                                            onClicked: barWin.triggerHubSearch(barWin.hubPage + 1)
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // Persistent notes and imported material checklists
                        ScratchpadView {
                            objectName: "scratchpadView"
                            anchors.fill: parent
                            visible: blaze.blazeBarActiveTab === "scratchpad"
                            opened: visible && barWin.visible
                        }

                        Loader {
                            anchors.fill: parent
                            active: blaze.blazeBarActiveTab === "tools" && barWin.visible
                            sourceComponent: BarToolsView {}
                        }

                        Loader {
                            anchors.fill: parent
                            active: blaze.blazeBarActiveTab === "skins" && barWin.visible
                            sourceComponent: BarAppearance {}
                        }

                        Loader {
                            anchors.fill: parent
                            active: blaze.blazeBarActiveTab === "console" && barWin.visible
                            sourceComponent: BarConsoleView {}
                        }

                        Loader {
                            anchors.fill: parent
                            active: blaze.blazeBarActiveTab === "perf" && barWin.visible
                            sourceComponent: BarPerfView {}
                        }

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 14
                            visible: blaze.blazeBarActiveTab === "settings"
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            id: settingsPane
                            contentWidth: width
                            contentHeight: barSettings.implicitHeight
                            flickableDirection: Flickable.VerticalFlick
                            ScrollBar.vertical: ScrollBar {
                                id: settingsBar
                                policy: settingsPane.contentHeight > settingsPane.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                            }
                            BarSettings {
                                id: barSettings
                                width: settingsPane.width - (settingsBar.visible ? settingsBar.width + 4 : 0)
                                inGame: true
                            }
                        }

                        ColumnLayout {
                            visible: !["quick", "scratchpad", "skins", "settings", "tools", "console", "perf"].includes(blaze.blazeBarActiveTab)
                            anchors.centerIn: parent
                            width: parent.width - 52
                            spacing: 10

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: placeholderCol.implicitHeight + 36
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard
                                    border.color: blaze.themeBorder
                                    border.width: 1
                                }

                                ColumnLayout {
                                    id: placeholderCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 18
                                    spacing: 8

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: {
                                            if (blaze.blazeBarActiveTab === "tools")      return "TOOLS"
                                            if (blaze.blazeBarActiveTab === "console")    return "CONSOLE"
                                            if (blaze.blazeBarActiveTab === "perf")       return "PERFORMANCE ANALYZER"
                                            if (blaze.blazeBarActiveTab === "snapshots")  return "SNAPSHOT MANAGER"
                                            if (blaze.blazeBarActiveTab === "servers")    return "SERVER CONTROL"
                                            return "BLAZE BAR"
                                        }
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: {
                                            if (blaze.blazeBarActiveTab === "tools")
                                                return "Placeholder — Playthrough helper with recipe list, potion crafter, and command crafter."
                                            if (blaze.blazeBarActiveTab === "console")
                                                return "Placeholder — World/server-aware live console with Error, Warn, Chat, and Mod filter chips plus regex search."
                                            if (blaze.blazeBarActiveTab === "perf")
                                                return "Placeholder — Inbuilt performance analyzer with JVM CPU, RAM/Heap telemetry, and freeze/spam watchdog."
                                            if (blaze.blazeBarActiveTab === "snapshots")
                                                return "Placeholder — One-click quick snapshots, world backups, and rollback manager."
                                            if (blaze.blazeBarActiveTab === "servers")
                                                return "Placeholder — Full control over all created local servers (console, files, plugins, and tunnels)."
                                            return "Placeholder"
                                        }
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                    }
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
                    color: blaze.themeBgRail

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

        // =====================================================================
        // INSTANCE THREE-DOT ACTION MENU
        // =====================================================================
        Popup {
            id: instActionMenu
            width: 196
            padding: 6
            modal: false
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            background: Rectangle {
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgPopup
                    border.color: blaze.themeBorderStrong
                    border.width: 1
                }
            }

            contentItem: ColumnLayout {
                spacing: 2
                BarMenuRow {
                    label: "Open Instance Folder"
                    onTriggered: {
                        instActionMenu.close()
                        blaze.openInstanceFolder(barWin.activeInst.id)
                    }
                }
                BarMenuRow {
                    label: "Copy Latest Screenshot"
                    onTriggered: {
                        instActionMenu.close()
                        blaze.copyLatestScreenshot()
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }
                BarMenuRow {
                    label: "Open Blaze Launcher"
                    onTriggered: {
                        instActionMenu.close()
                        blaze.focusMainLauncherWindow()
                    }
                }
            }
        }

        // =====================================================================
        // CONTENT / SCREENSHOT / FILE THREE-DOT CONTEXT MENU
        // =====================================================================
        Popup {
            id: itemContextMenu
            width: 176
            padding: 6
            modal: false
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            background: Rectangle {
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgPopup
                    border.color: blaze.themeBorderStrong
                    border.width: 1
                }
            }

            contentItem: ColumnLayout {
                spacing: 2

                BarMenuRow {
                    visible: barWin.pendingMenuKind === "screenshot"
                    label: "Copy to Clipboard"
                    onTriggered: {
                        itemContextMenu.close()
                        if (barWin.pendingMenuItem) blaze.copyScreenshotToClipboard(barWin.pendingMenuItem.fileName)
                    }
                }
                BarMenuRow {
                    visible: barWin.pendingMenuKind === "screenshot"
                    label: "Reveal in Folder"
                    onTriggered: {
                        itemContextMenu.close()
                        if (barWin.pendingMenuItem) blaze.revealScreenshot(barWin.pendingMenuItem.fileName)
                    }
                }
                BarMenuRow {
                    visible: barWin.pendingMenuKind === "file"
                    label: "Reveal in Explorer"
                    onTriggered: {
                        itemContextMenu.close()
                        if (barWin.pendingMenuItem) blaze.revealInstancePath(barWin.pendingMenuItem.name)
                    }
                }
                BarMenuRow {
                    visible: barWin.pendingMenuKind === "content" || barWin.pendingMenuKind === "screenshot"
                    label: "Delete"
                    dangerItem: true
                    itemEnabled: barWin.pendingMenuKind !== "content" ||
                                 !(blaze.selectedModpackLocked && barWin.pendingMenuItem && Boolean(barWin.pendingMenuItem.fromModpack))
                    onTriggered: {
                        itemContextMenu.close()
                        if (!barWin.pendingMenuItem) return
                        if (barWin.pendingMenuKind === "content") {
                            blaze.deleteContentItem(barWin.contentSubTab, barWin.pendingMenuItem.fileName)
                        } else if (barWin.pendingMenuKind === "screenshot") {
                            blaze.deleteScreenshot(barWin.pendingMenuItem.fileName)
                        }
                    }
                }
            }
        }
    }
}
