import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: settingsRoot
    color: blaze.themeBgPage

    signal requestOpenAuthModal()

    // Active category tab: "appearance", "behaviour", "social", "java", "memory", "hooks", "profiles", "snapshots"
    property string activeCategory: "appearance"
    property string snapshotsSubTab: "instances" // "instances" | "servers"
    onActiveCategoryChanged: {
        settingsScroll.contentY = 0
        catFadeAnim.restart()
    }

    property string pendingRelocateTarget: ""
    property bool pendingRelocateIsReset: false
    property bool relocateCopyExisting: true
    property bool relocateRemoveOld: false

    // Settings Profiles & Cross-Instance Sync state
    property string syncSourceInstanceId: ""
    property string confirmDeleteProfileId: ""
    property string renamingProfileId: ""
    property string confirmRemoveAccountId: ""

    readonly property var categoryItems: [
        { id: "appearance", title: "Appearance",        subtitle: "Themes, color mode, and accent glow",                  icon: "palette" },
        { id: "behaviour",  title: "Behaviour",         subtitle: "Launch actions, playtime, storage, and updates",       icon: "sliders" },
        { id: "social",     title: "Social",            subtitle: "Discord Rich Presence and linked accounts",            icon: "social"  },
        { id: "java",       title: "Java Settings",     subtitle: "Default Java executable and detected local runtimes",  icon: "java"    },
        { id: "memory",     title: "Memory & Window",   subtitle: "Default RAM allocation, JVM flags, and window size",   icon: "memory"  },
        { id: "hooks",      title: "Launch Hooks",      subtitle: "Global pre-launch, wrapper, and post-exit commands",   icon: "hooks"     },
        { id: "profiles",   title: "Profile Syncing",   subtitle: "Saved settings presets and cross-instance sync",       icon: "sync"      },
        { id: "snapshots",  title: "Snapshots",         subtitle: "Global auto-snapshot, JAR backup, and retention rules", icon: "snapshots" },
        { id: "blazebar",   title: "Blaze Bar",         subtitle: "In-game overlay toggle, keybinds, dock side, and dim", icon: "blazebar"  }
    ]

    readonly property var activeCategoryMeta: {
        for (var i = 0; i < categoryItems.length; ++i) {
            if (categoryItems[i].id === activeCategory) return categoryItems[i]
        }
        return categoryItems[0]
    }

    readonly property var syncSourceLabels: {
        var list = blaze.instances || []
        var out = []
        for (var i = 0; i < list.length; ++i) {
            var it = list[i]
            out.push((it.name || "Instance") + " (" + (it.loader || "Vanilla") + " " + (it.mcVersion || "") + ")")
        }
        return out
    }
    readonly property string effectiveSyncSourceId: {
        var list = blaze.instances || []
        if (syncSourceInstanceId.length > 0) {
            for (var i = 0; i < list.length; ++i) {
                if (list[i].id === syncSourceInstanceId) return syncSourceInstanceId
            }
        }
        if (blaze.selectedId && blaze.selectedId.length > 0) return blaze.selectedId
        return list.length > 0 ? list[0].id : ""
    }
    readonly property string effectiveSyncSourceLabel: {
        var list = blaze.instances || []
        var eid = effectiveSyncSourceId
        for (var i = 0; i < list.length; ++i) {
            if (list[i].id === eid) {
                return (list[i].name || "Instance") + " (" + (list[i].loader || "Vanilla") + " " + (list[i].mcVersion || "") + ")"
            }
        }
        return "No Instance"
    }

    Loader {
        id: pickStorageDirDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerStorageDlg
                FolderDialog {
                    id: innerStorageDlg
                    title: "Choose Blaze Launcher Storage / Data Directory"
                    onAccepted: {
                        settingsRoot.pendingRelocateTarget = selectedFolder.toString()
                        settingsRoot.pendingRelocateIsReset = false
                        settingsRoot.relocateCopyExisting = true
                        settingsRoot.relocateRemoveOld = false
                        relocateConfirmPopup.open()
                        Qt.callLater(function() { pickStorageDirDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { pickStorageDirDlg.active = false })
                }
            }
        }
    }

    Loader {
        id: pickJavaExeDlg
        active: false
        function open() { active = true; if (item) item.dlg.open() }
        sourceComponent: Component {
            Item {
                property alias dlg: innerJavaDlg
                FileDialog {
                    id: innerJavaDlg
                    title: "Select Global Java Executable (javaw.exe or java.exe)"
                    nameFilters: ["Java Executables (java.exe javaw.exe)", "All files (*)"]
                    onAccepted: {
                        var raw = selectedFile.toString()
                        blaze.setJavaOverride(raw)
                        Qt.callLater(function() { pickJavaExeDlg.active = false })
                    }
                    onRejected: Qt.callLater(function() { pickJavaExeDlg.active = false })
                }
            }
        }
    }

    readonly property var depPolicyKeys: ["ask", "always", "never"]
    readonly property var depPolicyLabels: [
        "Ask every time when missing dependencies are found",
        "Always install required dependencies automatically",
        "Never install dependencies automatically"
    ]
    readonly property var themeOptions: [
        { id: "volcanic", title: "Blaze Volcanic", subtitle: "Default OreUI voxel style",  fontName: "Minecraft Seven", previewBg: "#111318", previewCard: "#161922", previewBorder: "#343B50", previewRadius: 0 },
        { id: "classic",  title: "Classic",        subtitle: "Prism-style flat desktop",   fontName: "IBM Plex Sans",   previewBg: "#23262B", previewCard: "#2A2D33", previewBorder: "#4C525D", previewRadius: 3 },
        { id: "modern",   title: "Modern",         subtitle: "Modrinth-style rounded UI",  fontName: "Rubik",           previewBg: "#1B1E23", previewCard: "#23262D", previewBorder: "#3E4351", previewRadius: 9 }
    ]
    readonly property var accentPresets: [
        { name: "Blaze Ember",  hex: "#DC4E02" },
        { name: "Molten Amber", hex: "#DF6214" },
        { name: "Solar Gold",   hex: "#D4940A" },
        { name: "Emerald",      hex: "#1FA347" },
        { name: "Diamond Cyan", hex: "#0E9AA7" },
        { name: "Lapis Blue",   hex: "#2B6CE0" },
        { name: "Amethyst",     hex: "#8A4FFF" },
        { name: "Redstone",     hex: "#D1343E" }
    ]
    readonly property var windowPresets: [
        { label: "854 x 480",   w: 854,  h: 480  },
        { label: "1280 x 720",  w: 1280, h: 720  },
        { label: "1600 x 900",  w: 1600, h: 900  },
        { label: "1920 x 1080", w: 1920, h: 1080 }
    ]

    property string selectedDepPolicy: blaze.dependencyInstallPolicy || "ask"

    function syncDepCombo() {
        var idx = depPolicyKeys.indexOf(selectedDepPolicy)
        depPolicyCombo.currentIndex = idx >= 0 ? idx : 0
    }

    function syncFieldsFromBackend() {
        selectedDepPolicy = blaze.dependencyInstallPolicy || "ask"
        syncDepCombo()
        if (!customHexField.activeFocus) customHexField.text = blaze.accentColor
        if (!clientIdField.activeFocus) clientIdField.text = blaze.msClientId
        if (!cfKeyField.activeFocus) cfKeyField.text = blaze.cfApiKey
        if (!javaPathField.activeFocus) javaPathField.text = blaze.customJavaPath
        defaultMinRamSlider.value = blaze.defaultMinRamMb
        defaultRamSlider.value = blaze.defaultRamMb
        if (!defaultJvmArgsField.activeFocus) defaultJvmArgsField.text = blaze.defaultExtraJvmArgs
        if (!defWinWidthField.activeFocus) defWinWidthField.text = String(blaze.defaultWindowWidth)
        if (!defWinHeightField.activeFocus) defWinHeightField.text = String(blaze.defaultWindowHeight)
        if (!preHookField.activeFocus) preHookField.text = blaze.defaultPreLaunchCmd
        if (!wrapperHookField.activeFocus) wrapperHookField.text = blaze.defaultWrapperCmd
        if (!postHookField.activeFocus) postHookField.text = blaze.defaultPostExitCmd
        if (!bbBarHotkeyField.activeFocus) bbBarHotkeyField.text = blaze.blazeBarHotkey
        if (!bbPrivHotkeyField.activeFocus) bbPrivHotkeyField.text = blaze.privacyHotkey
        bbDimSlider.value = blaze.blazeBarDimPercent
    }

    function saveBehaviourImmediate(launchBeh, refocus, showPt, openCrash, snaps, depPol) {
        blaze.setLauncherBehavior(launchBeh, refocus, showPt, openCrash, snaps, depPol)
    }

    function saveMemoryAndWindow() {
        var maxR = Math.round(defaultRamSlider.value)
        var minR = Math.min(maxR, Math.round(defaultMinRamSlider.value))
        var ww = parseInt(defWinWidthField.text) || 854
        var wh = parseInt(defWinHeightField.text) || 480
        blaze.setMemoryAndWindowDefaults(
            minR,
            maxR,
            defaultJvmArgsField.text,
            defFullscreenToggle.checked,
            defCustomWinToggle.checked,
            ww,
            wh
        )
    }

    Connections {
        target: blaze
        function onSettingsChanged() {
            syncFieldsFromBackend()
        }
    }

    Component.onCompleted: {
        syncFieldsFromBackend()
    }

    // =========================================================================
    // REUSABLE THEME-ADAPTIVE SETTING PRIMITIVES
    // =========================================================================
    component OreFieldBg: Rectangle {
        property bool focused: false
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl
        Rectangle {
            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusControl
            color: blaze.themeBgInput
            border.color: parent.focused ? blaze.accentBright : blaze.themeBorder
            border.width: 1
        }
    }

    component SettingsCheck: CheckBox {
        id: schk
        indicator: Rectangle {
            implicitWidth: 18; implicitHeight: 18
            y: parent.height / 2 - height / 2
            color: blaze.themeBgFrame
            radius: blaze.isModernTheme ? 5 : blaze.themeRadiusControl
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 5 : blaze.themeRadiusControl
                color: schk.checked ? blaze.accentColor : blaze.themeBgInput
                border.color: schk.checked ? blaze.accentColor : blaze.themeBorderStrong
                border.width: 1
                Canvas {
                    visible: schk.checked
                    anchors.centerIn: parent
                    width: 10; height: 8
                    property bool volcanic: blaze.isVolcanicTheme
                    onVolcanicChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        if (volcanic) {
                            ctx.fillStyle = "#FFFFFF"
                            ctx.fillRect(0, 4, 2, 2); ctx.fillRect(2, 6, 2, 2)
                            ctx.fillRect(4, 4, 2, 2); ctx.fillRect(6, 2, 2, 2); ctx.fillRect(8, 0, 2, 2)
                        } else {
                            ctx.strokeStyle = "#FFFFFF"
                            ctx.lineWidth = 1.8
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(1.2, 4.2); ctx.lineTo(3.8, 6.8); ctx.lineTo(8.8, 1.4)
                            ctx.stroke()
                        }
                    }
                }
            }
        }
        contentItem: Text {
            text: schk.text
            color: blaze.themeTextSecondary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            leftPadding: 26
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
        }
    }

    component SettingsToggleRow: RowLayout {
        id: togRow
        property string title: ""
        property string subtitle: ""
        property bool checked: false
        property bool rowEnabled: true
        signal toggled(bool newValue)

        Layout.fillWidth: true
        spacing: 14
        opacity: rowEnabled ? 1.0 : 0.45

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
                text: togRow.title
                color: blaze.themeTextPrimary
                font.family: blaze.uiFontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            Text {
                visible: togRow.subtitle.length > 0
                text: togRow.subtitle
                color: blaze.themeTextMuted
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }

        Rectangle {
            Layout.preferredWidth: 46
            Layout.preferredHeight: 26
            Layout.alignment: Qt.AlignVCenter
            color: blaze.themeBgFrame
            radius: blaze.isModernTheme ? 13 : blaze.themeRadiusControl

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 13 : blaze.themeRadiusControl
                color: togRow.checked
                       ? (togMouse.containsMouse ? blaze.accentHover : blaze.accentColor)
                       : (togMouse.containsMouse ? blaze.themeBorderStrong : blaze.themeButtonGhostBg)
                border.width: blaze.isModernTheme ? (togRow.checked ? 0 : 1) : 1
                border.color: togRow.checked ? blaze.accentSoft : blaze.themeBorder
                Behavior on color { ColorAnimation { duration: 140 } }
                Behavior on border.color { ColorAnimation { duration: 140 } }
            }

            Rectangle {
                y: blaze.isModernTheme ? 3 : 4
                width: blaze.isModernTheme ? 20 : 18
                height: blaze.isModernTheme ? 20 : 18
                radius: blaze.isModernTheme ? 10 : (blaze.isClassicTheme ? 2 : 0)
                x: togRow.checked ? (parent.width - width - (blaze.isModernTheme ? 3 : 4)) : (blaze.isModernTheme ? 3 : 4)
                color: "#FFFFFF"
                border.color: blaze.isVolcanicTheme ? blaze.themeBgFrame : "transparent"
                border.width: blaze.isVolcanicTheme ? 1 : 0
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                id: togMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: togRow.rowEnabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: togRow.toggled(!togRow.checked)
            }
        }
    }

    component SettingsSlider: Slider {
        id: sldr
        Layout.fillWidth: true
        background: Rectangle {
            x: sldr.leftPadding
            y: sldr.topPadding + sldr.availableHeight / 2 - (blaze.isModernTheme ? 3 : 5)
            width: sldr.availableWidth
            height: blaze.isModernTheme ? 6 : 10
            radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                color: blaze.themeBgInput
                Rectangle {
                    width: sldr.visualPosition * parent.width
                    height: parent.height
                    radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                    color: blaze.accentColor
                }
            }
        }
        handle: Rectangle {
            x: sldr.leftPadding + sldr.visualPosition * (sldr.availableWidth - width)
            y: sldr.topPadding + sldr.availableHeight / 2 - height / 2
            implicitWidth: blaze.isModernTheme ? 18 : 14
            implicitHeight: blaze.isModernTheme ? 18 : 22
            radius: blaze.isModernTheme ? 9 : blaze.themeRadiusControl
            color: blaze.themeBgFrame
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.isModernTheme ? 9 : blaze.themeRadiusControl
                color: blaze.isModernTheme ? "#FFFFFF" : blaze.themeTextPrimary
                border.color: blaze.accentColor
                border.width: blaze.isModernTheme ? 2 : 1
            }
        }
    }

    component SettingsMenuRow: Rectangle {
        id: smr
        property string label: ""
        property bool dangerItem: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 32
        radius: blaze.themeRadiusControl
        color: smrArea.containsMouse ? (dangerItem ? blaze.themeDangerBg : blaze.themeBgCardHover) : "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            text: smr.label
            color: smr.dangerItem ? blaze.themeDangerFg : (smrArea.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
        }

        MouseArea {
            id: smrArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: smr.triggered()
        }
    }

    component CategoryNavBtn: Rectangle {
        id: cbtn
        property string catId: ""
        property string label: ""
        property string iconKind: "palette"
        readonly property bool isSel: settingsRoot.activeCategory === catId

        Layout.fillWidth: true
        implicitHeight: 40
        color: blaze.themeBgFrame
        radius: blaze.isModernTheme ? 10 : blaze.themeRadiusControl

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.isModernTheme ? 10 : blaze.themeRadiusControl
            color: cbtn.isSel
                   ? blaze.accentTint
                   : (cbtnMouse.containsMouse ? blaze.themeBgCardHover : "transparent")
            border.width: cbtn.isSel ? 1 : (cbtnMouse.containsMouse && !blaze.isModernTheme ? 1 : 0)
            border.color: cbtn.isSel
                          ? (blaze.isModernTheme ? blaze.accentBorderMuted : blaze.accentBright)
                          : blaze.themeBorder
            Behavior on color { ColorAnimation { duration: 100 } }
            Behavior on border.color { ColorAnimation { duration: 100 } }

            // Left accent bar in Volcanic & Classic
            Rectangle {
                visible: cbtn.isSel && !blaze.isModernTheme
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: 20
                color: blaze.accentBright
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 10

                Canvas {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    Layout.alignment: Qt.AlignVCenter
                    property string kind: cbtn.iconKind
                    property color fg: cbtn.isSel ? blaze.accentSoft : (cbtnMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextMuted)
                    property bool volcanic: blaze.isVolcanicTheme
                    onFgChanged: requestPaint()
                    onVolcanicChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = fg
                        ctx.fillStyle = fg
                        ctx.lineWidth = volcanic ? 1.5 : 1.55
                        ctx.lineCap = volcanic ? "square" : "round"
                        ctx.lineJoin = volcanic ? "miter" : "round"

                        if (kind === "palette") {
                            ctx.beginPath()
                            ctx.arc(8, 8, 5.8, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath(); ctx.arc(6.0, 6.2, 1.0, 0, Math.PI * 2); ctx.fill()
                            ctx.beginPath(); ctx.arc(10.0, 6.2, 1.0, 0, Math.PI * 2); ctx.fill()
                            ctx.beginPath(); ctx.arc(6.5, 10.2, 1.0, 0, Math.PI * 2); ctx.fill()
                        } else if (kind === "sliders") {
                            ctx.beginPath()
                            ctx.moveTo(2.5, 4.5); ctx.lineTo(13.5, 4.5)
                            ctx.moveTo(2.5, 8.0); ctx.lineTo(13.5, 8.0)
                            ctx.moveTo(2.5, 11.5); ctx.lineTo(13.5, 11.5)
                            ctx.stroke()
                            ctx.fillRect(9.2, 3.0, 2.6, 3.0)
                            ctx.fillRect(4.2, 6.5, 2.6, 3.0)
                            ctx.fillRect(8.2, 10.0, 2.6, 3.0)
                        } else if (kind === "social") {
                            ctx.beginPath()
                            ctx.arc(6.2, 5.6, 2.2, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(2.2, 13.4); ctx.quadraticCurveTo(6.2, 9.4, 10.2, 13.4)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(11.4, 6.4, 1.7, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(10.8, 12.6); ctx.quadraticCurveTo(12.8, 10.2, 14.4, 12.6)
                            ctx.stroke()
                        } else if (kind === "java") {
                            ctx.beginPath()
                            ctx.moveTo(3.5, 6.5); ctx.lineTo(11.2, 6.5); ctx.lineTo(11.2, 11.2)
                            ctx.quadraticCurveTo(11.2, 13.4, 7.35, 13.4)
                            ctx.quadraticCurveTo(3.5, 13.4, 3.5, 11.2)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(11.2, 7.6); ctx.quadraticCurveTo(13.8, 7.6, 13.8, 9.6); ctx.quadraticCurveTo(13.8, 11.2, 11.2, 11.2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(6.0, 4.4); ctx.lineTo(6.0, 2.6)
                            ctx.moveTo(8.8, 4.4); ctx.lineTo(8.8, 2.6)
                            ctx.stroke()
                        } else if (kind === "memory") {
                            ctx.strokeRect(3.2, 3.2, 9.6, 9.6)
                            ctx.strokeRect(5.8, 5.8, 4.4, 4.4)
                            ctx.beginPath()
                            ctx.moveTo(5.8, 1.4); ctx.lineTo(5.8, 3.2)
                            ctx.moveTo(10.2, 1.4); ctx.lineTo(10.2, 3.2)
                            ctx.moveTo(5.8, 12.8); ctx.lineTo(5.8, 14.6)
                            ctx.moveTo(10.2, 12.8); ctx.lineTo(10.2, 14.6)
                            ctx.moveTo(1.4, 5.8); ctx.lineTo(3.2, 5.8)
                            ctx.moveTo(1.4, 10.2); ctx.lineTo(3.2, 10.2)
                            ctx.moveTo(12.8, 5.8); ctx.lineTo(14.6, 5.8)
                            ctx.moveTo(12.8, 10.2); ctx.lineTo(14.6, 10.2)
                            ctx.stroke()
                        } else if (kind === "hooks") {
                            ctx.strokeRect(2.2, 3.0, 11.6, 10.0)
                            ctx.beginPath()
                            ctx.moveTo(4.8, 6.4); ctx.lineTo(7.2, 8.2); ctx.lineTo(4.8, 10.0)
                            ctx.moveTo(8.6, 10.0); ctx.lineTo(11.4, 10.0)
                            ctx.stroke()
                        } else if (kind === "sync") {
                            ctx.beginPath()
                            ctx.arc(8, 8, 5.2, -Math.PI * 0.85, Math.PI * 0.15)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(8, 8, 5.2, Math.PI * 0.15, Math.PI * 1.15)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(11.6, 3.2); ctx.lineTo(12.8, 5.8); ctx.lineTo(10.0, 5.8)
                            ctx.moveTo(4.4, 12.8); ctx.lineTo(3.2, 10.2); ctx.lineTo(6.0, 10.2)
                            ctx.stroke()
                        } else if (kind === "snapshots") {
                            // History clock / commit snapshot icon
                            ctx.beginPath()
                            ctx.arc(8.3, 8, 5.2, -Math.PI * 0.65, Math.PI * 1.1)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(3.2, 4.4); ctx.lineTo(3.2, 7.2); ctx.lineTo(6.0, 7.2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(8.3, 5.2); ctx.lineTo(8.3, 8.2); ctx.lineTo(10.6, 9.5)
                            ctx.stroke()
                        } else if (kind === "blazebar") {
                            // Overlay window with docked right sidebar icon
                            ctx.strokeRect(2.0, 3.0, 12.0, 10.0)
                            ctx.beginPath()
                            ctx.moveTo(10.0, 3.0); ctx.lineTo(10.0, 13.0)
                            ctx.stroke()
                            ctx.fillRect(11.3, 4.6, 1.5, 1.5)
                            ctx.fillRect(11.3, 7.2, 1.5, 1.5)
                            ctx.fillRect(11.3, 9.8, 1.5, 1.5)
                        }
                    }
                }

                Text {
                    text: cbtn.label
                    color: cbtn.isSel ? blaze.accentSoft : (cbtnMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 11
                    font.weight: cbtn.isSel ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        MouseArea {
            id: cbtnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: settingsRoot.activeCategory = cbtn.catId
        }
    }

    // =========================================================================
    // MAIN CATEGORIZED SETTINGS LAYOUT
    // =========================================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        anchors.topMargin: 20
        anchors.bottomMargin: 18
        spacing: 16

        // Top Page Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    text: "Launcher Settings"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 20
                    font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.Bold
                }
                Text {
                    text: settingsRoot.activeCategoryMeta.title + " — " + settingsRoot.activeCategoryMeta.subtitle
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                visible: blaze.settingsNotice.length > 0
                color: blaze.themeBgFrame
                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                implicitWidth: savedNoticeTxt.implicitWidth + 24
                implicitHeight: 32
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                    color: blaze.themeSuccessBg
                    border.color: blaze.themeSuccessBorder
                    border.width: 1
                }
                Text {
                    id: savedNoticeTxt
                    anchors.centerIn: parent
                    text: blaze.settingsNotice
                    color: blaze.themeSuccessFg
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }
            }

            TactileButton {
                text: "Refresh Versions"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: blaze.refreshVersions()
            }
        }

        // Split Body: Left Category Sidebar | Right Active Category Pane
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 18

            // Left Category Navigation Panel
            Rectangle {
                Layout.preferredWidth: 214
                Layout.fillHeight: true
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
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4

                    Text {
                        text: "CATEGORIES"
                        color: blaze.themeTextDim
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 9
                        Layout.leftMargin: 8
                        Layout.bottomMargin: 4
                    }

                    Repeater {
                        model: settingsRoot.categoryItems
                        delegate: CategoryNavBtn {
                            catId: modelData.id
                            label: modelData.title
                            iconKind: modelData.icon
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: blaze.themeDivider
                        Layout.bottomMargin: 4
                    }

                    TactileButton {
                        Layout.fillWidth: true
                        text: "Open Data Folder"
                        iconKind: "folder"
                        variant: "ghost"
                        fontSize: 10
                        implicitHeight: 34
                        onClicked: blaze.openDataDir()
                    }
                }
            }

            // Right Category Scrollable Viewport
            ScrollView {
                id: settingsScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth

                ColumnLayout {
                    id: categoryContent
                    width: Math.min(860, settingsScroll.availableWidth)
                    spacing: 14

                    NumberAnimation {
                        id: catFadeAnim
                        target: categoryContent
                        property: "opacity"
                        from: 0.72
                        to: 1.0
                        duration: 120
                        easing.type: Easing.OutCubic
                    }

                    // =========================================================
                    // 1. APPEARANCE
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "appearance"
                        Layout.fillWidth: true
                        spacing: 14

                        // Themes & Color Mode Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: themeCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: themeCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Desktop Theme"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Repeater {
                                        model: settingsRoot.themeOptions
                                        delegate: Rectangle {
                                            readonly property bool isThemeSel: blaze.themeId === modelData.id
                                            Layout.fillWidth: true
                                            implicitHeight: 90
                                            color: blaze.themeBgFrame
                                            radius: blaze.themeRadiusCard

                                            Rectangle {
                                                anchors.fill: parent
                                                anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusCard
                                                color: isThemeSel ? blaze.accentTint : (thHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                                                border.color: isThemeSel ? blaze.accentBright : (thHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
                                                border.width: isThemeSel ? 2 : 1
                                                Behavior on color { ColorAnimation { duration: 100 } }
                                                Behavior on border.color { ColorAnimation { duration: 100 } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 12

                                                    Rectangle {
                                                        Layout.preferredWidth: 48
                                                        Layout.preferredHeight: 54
                                                        radius: modelData.previewRadius
                                                        color: modelData.previewBg
                                                        border.color: isThemeSel ? blaze.accentBright : modelData.previewBorder
                                                        border.width: 1

                                                        Column {
                                                            anchors.fill: parent
                                                            anchors.margins: 5
                                                            spacing: 4
                                                            Rectangle { width: parent.width; height: 9; radius: Math.min(3, modelData.previewRadius); color: modelData.previewCard; border.color: modelData.previewBorder; border.width: 1 }
                                                            Rectangle { width: parent.width; height: 15; radius: Math.min(4, modelData.previewRadius); color: modelData.previewCard; border.color: modelData.previewBorder; border.width: 1 }
                                                            Rectangle { width: 22; height: 9; radius: Math.min(3, modelData.previewRadius); color: blaze.accentColor }
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: modelData.title
                                                            color: isThemeSel ? blaze.accentSoft : blaze.themeTextPrimary
                                                            font.family: blaze.pixelFontFamily
                                                            font.pixelSize: 12
                                                            font.weight: Font.Bold
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: modelData.subtitle
                                                            color: blaze.themeTextMuted
                                                            font.family: blaze.uiFontFamily
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: modelData.fontName
                                                            color: blaze.themeTextDim
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                        }
                                                    }
                                                }
                                            }

                                            HoverHandler { id: thHover }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: blaze.setTheme(modelData.id, blaze.themeMode)
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        text: "COLOR MODE"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }

                                    RowLayout {
                                        spacing: 6
                                        opacity: blaze.isVolcanicTheme ? 0.45 : 1.0

                                        Repeater {
                                            model: blaze.isClassicTheme
                                                   ? [
                                                       { id: "dark",          label: "Dark" },
                                                       { id: "high_contrast", label: "High Contrast" },
                                                       { id: "light",         label: "Light" },
                                                       { id: "system",        label: "System (" + (blaze.systemPrefersLight ? "Light" : "Dark") + ")" }
                                                   ]
                                                   : [
                                                       { id: "dark",   label: "Dark" },
                                                       { id: "light",  label: "Light" },
                                                       { id: "system", label: "System (" + (blaze.systemPrefersLight ? "Light" : "Dark") + ")" }
                                                   ]
                                            delegate: Rectangle {
                                                readonly property bool isModeSel: !blaze.isVolcanicTheme && blaze.themeMode === modelData.id
                                                implicitWidth: modeLbl.implicitWidth + 24
                                                implicitHeight: 32
                                                color: blaze.themeBgFrame
                                                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl

                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                                    color: isModeSel ? blaze.accentTint : (modeMouse.containsMouse && !blaze.isVolcanicTheme ? blaze.themeButtonGhostHover : blaze.themeButtonGhostBg)
                                                    border.color: isModeSel ? blaze.accentBright : blaze.themeBorder
                                                    border.width: 1
                                                }

                                                Text {
                                                    id: modeLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: isModeSel ? blaze.accentSoft : blaze.themeButtonGhostFg
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                                                }

                                                MouseArea {
                                                    id: modeMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    enabled: !blaze.isVolcanicTheme
                                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: blaze.setTheme(blaze.themeId, modelData.id)
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        visible: blaze.isVolcanicTheme
                                        text: "Available for Classic & Modern themes"
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Item { visible: !blaze.isVolcanicTheme; Layout.fillWidth: true }
                                }
                            }
                        }

                        // Accent Color Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: accentCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: accentCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: "Accent Color"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13 }
                                        Text {
                                            text: blaze.isModernTheme
                                                  ? "Customizes buttons, active tabs, and the Modern ambient background gradient."
                                                  : "Customizes primary buttons, active tabs, and selection highlights."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Rectangle {
                                        color: blaze.themeBgFrame
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                        implicitWidth: accPreviewRow.implicitWidth + 18
                                        implicitHeight: 28
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                            color: blaze.accentTint; border.color: blaze.accentBorderMuted; border.width: 1
                                        }
                                        RowLayout {
                                            id: accPreviewRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Rectangle { width: 10; height: 10; radius: blaze.isModernTheme ? 5 : 1; color: blaze.accentColor; border.color: blaze.accentSoft; border.width: 1 }
                                            Text { text: blaze.accentColor; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 10; font.weight: Font.Bold }
                                        }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: settingsRoot.accentPresets
                                        delegate: Rectangle {
                                            readonly property bool isSel: blaze.accentColor.toUpperCase() === modelData.hex.toUpperCase()
                                            width: 104
                                            height: 42
                                            color: blaze.themeBgFrame
                                            radius: blaze.isModernTheme ? 10 : blaze.themeRadiusCard

                                            Rectangle {
                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.isModernTheme ? 10 : blaze.themeRadiusCard
                                                color: isSel ? blaze.accentTint : (swHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                                                border.color: isSel ? blaze.accentBright : (swHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
                                                border.width: isSel ? 2 : 1
                                                Behavior on color { ColorAnimation { duration: 100 } }
                                                Behavior on border.color { ColorAnimation { duration: 100 } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 9
                                                    anchors.rightMargin: 9
                                                    spacing: 8

                                                    Rectangle {
                                                        Layout.preferredWidth: 16
                                                        Layout.preferredHeight: 16
                                                        radius: blaze.isModernTheme ? 8 : blaze.themeRadiusSmall
                                                        color: modelData.hex
                                                    }

                                                    Text {
                                                        text: modelData.name.split(" ")[0]
                                                        color: isSel ? blaze.accentSoft : blaze.themeTextSecondary
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        font.weight: isSel ? Font.Bold : Font.Normal
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }
                                                }
                                            }

                                            HoverHandler { id: swHover }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    blaze.setAccentColor(modelData.hex)
                                                    customHexField.text = modelData.hex
                                                }
                                            }
                                            ToolTip.visible: swHover.hovered
                                            ToolTip.delay: 250
                                            ToolTip.text: modelData.name + " (" + modelData.hex + ")"
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: "CUSTOM HEX"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }

                                    TextField {
                                        id: customHexField
                                        Layout.preferredWidth: 148
                                        implicitHeight: 34
                                        placeholderText: "#DC4E02"
                                        placeholderTextColor: blaze.themeTextDim
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        leftPadding: 10
                                        maximumLength: 7
                                        background: OreFieldBg { focused: customHexField.activeFocus }
                                        onAccepted: blaze.setAccentColor(customHexField.text)
                                    }

                                    TactileButton {
                                        text: "Apply"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitWidth: 82
                                        implicitHeight: 34
                                        onClicked: blaze.setAccentColor(customHexField.text)
                                    }

                                    TactileButton {
                                        text: "Reset"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitWidth: 82
                                        implicitHeight: 34
                                        onClicked: {
                                            blaze.setAccentColor("#DC4E02")
                                            customHexField.text = "#DC4E02"
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 2. LAUNCHER BEHAVIOUR
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "behaviour"
                        Layout.fillWidth: true
                        spacing: 14

                        // Window & Launch Lifecycle Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: behLifeCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: behLifeCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Instance Launch & Window Lifecycle"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: "When an instance starts"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            text: "Choose whether Blaze Launcher stays open in the background or minimizes to the taskbar."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    RowLayout {
                                        spacing: 6
                                        Repeater {
                                            model: [
                                                { id: "stay",     label: "Stay Open" },
                                                { id: "minimize", label: "Minimize" }
                                            ]
                                            delegate: Rectangle {
                                                readonly property bool isSel: blaze.onLaunchBehavior === modelData.id
                                                implicitWidth: behBtnLbl.implicitWidth + 24
                                                implicitHeight: 34
                                                color: blaze.themeBgFrame
                                                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                                Rectangle {
                                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                                    color: isSel ? blaze.accentTint : (behMouse.containsMouse ? blaze.themeButtonGhostHover : blaze.themeButtonGhostBg)
                                                    border.color: isSel ? blaze.accentBright : blaze.themeBorder
                                                    border.width: 1
                                                }
                                                Text {
                                                    id: behBtnLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: isSel ? blaze.accentSoft : blaze.themeButtonGhostFg
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 10
                                                    font.weight: isSel ? Font.DemiBold : Font.Normal
                                                }
                                                MouseArea {
                                                    id: behMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: settingsRoot.saveBehaviourImmediate(
                                                        modelData.id,
                                                        blaze.refocusOnExit,
                                                        blaze.showPlaytime,
                                                        blaze.autoOpenLogsOnCrash,
                                                        blaze.showSnapshots,
                                                        settingsRoot.selectedDepPolicy
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Refocus launcher when an instance closes"
                                    subtitle: "Automatically restore and bring Blaze Launcher to the foreground after Minecraft exits."
                                    checked: blaze.refocusOnExit
                                    onToggled: function(v) {
                                        settingsRoot.saveBehaviourImmediate(
                                            blaze.onLaunchBehavior, v, blaze.showPlaytime,
                                            blaze.autoOpenLogsOnCrash, blaze.showSnapshots, settingsRoot.selectedDepPolicy
                                        )
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Show playtime statistics"
                                    subtitle: "Display tracked session playtime on dashboard tiles, instance headers, and instance settings."
                                    checked: blaze.showPlaytime
                                    onToggled: function(v) {
                                        settingsRoot.saveBehaviourImmediate(
                                            blaze.onLaunchBehavior, blaze.refocusOnExit, v,
                                            blaze.autoOpenLogsOnCrash, blaze.showSnapshots, settingsRoot.selectedDepPolicy
                                        )
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Open Console automatically on crash"
                                    subtitle: "Jump straight to the Launcher Console when a Minecraft process exits with a non-zero error code."
                                    checked: blaze.autoOpenLogsOnCrash
                                    onToggled: function(v) {
                                        settingsRoot.saveBehaviourImmediate(
                                            blaze.onLaunchBehavior, blaze.refocusOnExit, blaze.showPlaytime,
                                            v, blaze.showSnapshots, settingsRoot.selectedDepPolicy
                                        )
                                    }
                                }
                            }
                        }

                        // Versions & Mod Dependencies Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: behModCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: behModCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Versions & Mod Hub"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                SettingsToggleRow {
                                    title: "Include Minecraft Snapshot builds"
                                    subtitle: "Show experimental snapshots and release candidates in version selection dropdowns."
                                    checked: blaze.showSnapshots
                                    onToggled: function(v) {
                                        settingsRoot.saveBehaviourImmediate(
                                            blaze.onLaunchBehavior, blaze.refocusOnExit, blaze.showPlaytime,
                                            blaze.autoOpenLogsOnCrash, v, settingsRoot.selectedDepPolicy
                                        )
                                    }
                                }

                                OreComboBox {
                                    id: depPolicyCombo
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    label: "REQUIRED MOD DEPENDENCIES"
                                    model: settingsRoot.depPolicyLabels
                                    onActivated: function(idx) {
                                        if (idx >= 0 && idx < settingsRoot.depPolicyKeys.length) {
                                            settingsRoot.selectedDepPolicy = settingsRoot.depPolicyKeys[idx]
                                            settingsRoot.saveBehaviourImmediate(
                                                blaze.onLaunchBehavior, blaze.refocusOnExit, blaze.showPlaytime,
                                                blaze.autoOpenLogsOnCrash, blaze.showSnapshots, settingsRoot.selectedDepPolicy
                                            )
                                        }
                                    }
                                }

                                Rectangle { visible: blaze.showApiKeySettings; Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                Text {
                                    visible: blaze.showApiKeySettings
                                    text: "CURSEFORGE ETERNAL API KEY (MODRINTH REQUIRES ZERO KEY)"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                RowLayout {
                                    visible: blaze.showApiKeySettings
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TextField {
                                        id: cfKeyField
                                        Layout.fillWidth: true; implicitHeight: 38
                                        echoMode: TextInput.PasswordEchoOnEdit
                                        placeholderText: "Paste CurseForge x-api-key..."
                                        placeholderTextColor: blaze.themeTextDim
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        leftPadding: 12
                                        background: OreFieldBg { focused: cfKeyField.activeFocus }
                                    }

                                    TactileButton {
                                        text: "Save Key"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitWidth: 102
                                        implicitHeight: 38
                                        onClicked: blaze.setPlatformKeys(clientIdField.text, cfKeyField.text)
                                    }
                                }
                            }
                        }

                        // Local Servers & Tunneling Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: behSrvCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: behSrvCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Local Servers & Tunneling"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                SettingsToggleRow {
                                    title: "Automatically Reuse Available Tunnel"
                                    subtitle: "Automatically reuse an available playit.gg tunnel when your free tunnel quota is exhausted."
                                    checked: blaze.autoReusePlayitTunnel
                                    onToggled: function(v) {
                                        blaze.setAutoReusePlayitTunnel(v)
                                    }
                                }
                            }
                        }

                        // Storage & Data Directory Relocation Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: storageCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: storageCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "Storage & Data Directory"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        color: blaze.themeBgFrame
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                        implicitWidth: stBadgeTxt.implicitWidth + 14
                                        implicitHeight: 22
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                            color: blaze.isCustomDataDir ? blaze.accentTint : blaze.themeBadgeBg
                                            border.color: blaze.isCustomDataDir ? blaze.accentBright : blaze.themeBorder
                                            border.width: 1
                                        }
                                        Text {
                                            id: stBadgeTxt
                                            anchors.centerIn: parent
                                            text: blaze.isCustomDataDir ? "CUSTOM" : "DEFAULT"
                                            color: blaze.isCustomDataDir ? blaze.accentSoft : blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Move instances, Minecraft versions, libraries, assets, Java runtimes, and world backups to another drive."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 48
                                    color: blaze.themeBgFrame
                                    radius: blaze.themeRadiusControl
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: blaze.dataDirPath
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 12
                                                elide: Text.ElideMiddle
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: blaze.storageSpaceInfo
                                                color: blaze.themeTextMuted
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: blaze.storageRelocating
                                    Layout.fillWidth: true
                                    spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        BlazeSpinner { size: 18; running: blaze.storageRelocating }
                                        Text {
                                            text: blaze.storageRelocateStatus + " (" + blaze.storageRelocateProgress + "%)"
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            Layout.fillWidth: true
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; height: 10; color: blaze.themeBgFrame
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            color: blaze.themeBgInput; radius: blaze.themeRadiusSmall
                                            Rectangle {
                                                width: parent.width * (blaze.storageRelocateProgress / 100.0)
                                                height: parent.height
                                                radius: blaze.themeRadiusSmall
                                                color: blaze.accentBright
                                                Behavior on width { NumberAnimation { duration: 120 } }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    TactileButton {
                                        text: "Change Location..."
                                        variant: "primary"
                                        fontSize: 10
                                        enabledButton: !blaze.storageRelocating && !blaze.isRunning && !blaze.serverRunning && !blaze.isBusy
                                        implicitHeight: 36
                                        onClicked: pickStorageDirDlg.open()
                                    }
                                    TactileButton {
                                        text: "Open Folder"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: blaze.openDataDir()
                                    }
                                    TactileButton {
                                        visible: blaze.isCustomDataDir
                                        text: "Reset to Default"
                                        variant: "ghost"
                                        fontSize: 10
                                        enabledButton: !blaze.storageRelocating && !blaze.isRunning && !blaze.serverRunning && !blaze.isBusy
                                        implicitHeight: 36
                                        onClicked: {
                                            settingsRoot.pendingRelocateTarget = blaze.defaultDataDirPath
                                            settingsRoot.pendingRelocateIsReset = true
                                            settingsRoot.relocateCopyExisting = true
                                            settingsRoot.relocateRemoveOld = false
                                            relocateConfirmPopup.open()
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 3. SOCIAL (Discord Rich Presence & Linked Accounts)
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "social"
                        Layout.fillWidth: true
                        spacing: 14

                        // Discord Rich Presence Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: discordRpcCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: discordRpcCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "Discord Rich Presence"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        color: blaze.themeBgFrame
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                        implicitWidth: drpcBadgeLbl.implicitWidth + 16
                                        implicitHeight: 22
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                            color: blaze.discordRpcEnabled ? blaze.themeSuccessBg : blaze.themeBadgeBg
                                            border.color: blaze.discordRpcEnabled ? blaze.themeSuccessBorder : blaze.themeBorder
                                            border.width: 1
                                        }
                                        Text {
                                            id: drpcBadgeLbl
                                            anchors.centerIn: parent
                                            text: blaze.discordRpcEnabled ? "ENABLED" : "DISABLED"
                                            color: blaze.discordRpcEnabled ? blaze.themeSuccessFg : blaze.themeBadgeFg
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                SettingsToggleRow {
                                    title: "Enable Discord Rich Presence"
                                    subtitle: "Automatically display your active Minecraft session, mod loader, and browsing activity on Discord."
                                    checked: blaze.discordRpcEnabled
                                    onToggled: function(v) {
                                        blaze.setDiscordRpcSettings(v, blaze.discordRpcShowIdle, blaze.discordRpcShowInstanceName)
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Show status while idle in Blaze Launcher"
                                    subtitle: "Share creative browsing phrases on Discord while exploring mods, shaders, or skins."
                                    rowEnabled: blaze.discordRpcEnabled
                                    checked: blaze.discordRpcShowIdle
                                    onToggled: function(v) {
                                        blaze.setDiscordRpcSettings(blaze.discordRpcEnabled, v, blaze.discordRpcShowInstanceName)
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Display instance name in Discord status"
                                    subtitle: "Include the name of your running modpack or instance in your Discord activity."
                                    rowEnabled: blaze.discordRpcEnabled
                                    checked: blaze.discordRpcShowInstanceName
                                    onToggled: function(v) {
                                        blaze.setDiscordRpcSettings(blaze.discordRpcEnabled, blaze.discordRpcShowIdle, v)
                                    }
                                }
                            }
                        }

                        // Linked Microsoft & Offline Accounts Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: accountsCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: accountsCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: blaze.devOfflineEnabled ? "Linked Microsoft & Offline Accounts" : "Linked Microsoft Accounts"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 13
                                        }
                                        Text {
                                            text: "Switch between your signed-in Minecraft profiles or add a new Microsoft account."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    TactileButton {
                                        text: "Add / Sign In"
                                        iconKind: "plus"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: settingsRoot.requestOpenAuthModal()
                                    }
                                }

                                Text {
                                    visible: blaze.accounts.length === 0
                                    text: "No accounts linked yet. Click Add / Sign In to connect your Microsoft account."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Repeater {
                                    model: blaze.accounts
                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 56
                                        color: blaze.themeBgFrame
                                        radius: blaze.themeRadiusCard
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: modelData.active ? blaze.accentTint : blaze.themeBgInput
                                            border.color: modelData.active ? blaze.accentBorderMuted : blaze.themeBorder
                                            border.width: 1
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 12

                                            Rectangle {
                                                Layout.preferredWidth: 32
                                                Layout.preferredHeight: 32
                                                radius: blaze.themeRadiusSmall
                                                color: blaze.themeBgCardAlt
                                                border.color: modelData.active ? blaze.accentBright : blaze.themeBorder
                                                border.width: 1
                                                clip: true

                                                Image {
                                                    visible: Boolean(modelData.active)
                                                    anchors.fill: parent
                                                    anchors.margins: 1
                                                    source: "image://blaze/head/" + blaze.skinRevision
                                                    smooth: false
                                                    cache: false
                                                }
                                                Text {
                                                    visible: !Boolean(modelData.active)
                                                    anchors.centerIn: parent
                                                    text: (modelData.username || "?").substring(0, 1).toUpperCase()
                                                    color: blaze.themeTextSecondary
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 13
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                RowLayout {
                                                    spacing: 8
                                                    Text {
                                                        text: modelData.username || "Player"
                                                        color: blaze.themeTextPrimary
                                                        font.family: blaze.uiFontFamily
                                                        font.pixelSize: 13
                                                        font.weight: Font.Bold
                                                    }
                                                    Rectangle {
                                                        visible: Boolean(modelData.active)
                                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                                                        color: blaze.themeSuccessBg
                                                        border.color: blaze.themeSuccessBorder
                                                        border.width: 1
                                                        implicitWidth: actAccLbl.implicitWidth + 12
                                                        implicitHeight: 18
                                                        Text {
                                                            id: actAccLbl
                                                            anchors.centerIn: parent
                                                            text: "ACTIVE"
                                                            color: blaze.themeSuccessFg
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 9
                                                            font.weight: Font.Bold
                                                        }
                                                    }
                                                }
                                                Text {
                                                    text: (modelData.kind || "Account") + "  |  " + (modelData.uuidShort || "")
                                                    color: blaze.themeTextMuted
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                }
                                            }

                                            TactileButton {
                                                visible: !Boolean(modelData.active)
                                                text: "Use Account"
                                                variant: "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: blaze.selectAccount(modelData.id)
                                            }

                                            TactileButton {
                                                text: settingsRoot.confirmRemoveAccountId === modelData.id ? "Confirm?" : "Remove"
                                                variant: settingsRoot.confirmRemoveAccountId === modelData.id ? "danger" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: {
                                                    if (settingsRoot.confirmRemoveAccountId === modelData.id) {
                                                        settingsRoot.confirmRemoveAccountId = ""
                                                        blaze.removeAccount(modelData.id)
                                                    } else {
                                                        settingsRoot.confirmRemoveAccountId = modelData.id
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle { visible: blaze.showApiKeySettings; Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                Text {
                                    visible: blaze.showApiKeySettings
                                    text: "MICROSOFT AZURE APPLICATION (CLIENT) ID"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                RowLayout {
                                    visible: blaze.showApiKeySettings
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TextField {
                                        id: clientIdField
                                        Layout.fillWidth: true; implicitHeight: 38
                                        placeholderText: "Azure Application (client) ID"
                                        placeholderTextColor: blaze.themeTextDim
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        leftPadding: 12
                                        background: OreFieldBg { focused: clientIdField.activeFocus }
                                    }

                                    TactileButton {
                                        text: "Save"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitWidth: 88
                                        implicitHeight: 38
                                        onClicked: blaze.setPlatformKeys(clientIdField.text, cfKeyField.text)
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 4. JAVA SETTINGS
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "java"
                        Layout.fillWidth: true
                        spacing: 14

                        // Global Java Override Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: javaOverrideCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: javaOverrideCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                Text {
                                    text: "Default Java Runtime"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Leave blank to automatically pick the best Java 8, 17, 21, or 25 runtime for each Minecraft version. Set a path below to override globally for all instances."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    text: "GLOBAL JAVA EXECUTABLE PATH"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TextField {
                                        id: javaPathField
                                        Layout.fillWidth: true; implicitHeight: 38
                                        placeholderText: "Auto-detect Java 8 / 17 / 21 / 25 per Minecraft version"
                                        placeholderTextColor: blaze.themeTextDim
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 12
                                        leftPadding: 12
                                        background: OreFieldBg { focused: javaPathField.activeFocus }
                                        onAccepted: blaze.setJavaOverride(javaPathField.text)
                                    }

                                    TactileButton {
                                        text: "Browse..."
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 38
                                        onClicked: pickJavaExeDlg.open()
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TactileButton {
                                        text: "Save Java Path"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: blaze.setJavaOverride(javaPathField.text)
                                    }

                                    TactileButton {
                                        visible: javaPathField.text.trim().length > 0 || blaze.customJavaPath.length > 0
                                        text: "Reset to Auto-Match"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: {
                                            javaPathField.text = ""
                                            blaze.setJavaOverride("")
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }

                        // Detected Local Java Runtimes Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: javaListCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: javaListCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "Detected Local Java Runtimes (" + blaze.javaRuntimes.length + ")"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        Layout.fillWidth: true
                                    }
                                    TactileButton {
                                        text: "Rescan"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: blaze.rescanJava()
                                    }
                                }

                                Text {
                                    visible: blaze.javaRuntimes.length === 0
                                    text: "No local Java installations found yet. Click Rescan or Blaze will download managed runtimes automatically on launch."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Repeater {
                                    model: blaze.javaRuntimes
                                    delegate: Rectangle {
                                        readonly property bool isSelectedJava: blaze.customJavaPath.length > 0 &&
                                                                               blaze.customJavaPath.toLowerCase() === (modelData.path || "").toLowerCase()
                                        Layout.fillWidth: true
                                        implicitHeight: 52
                                        color: blaze.themeBgFrame
                                        radius: blaze.themeRadiusCard
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: isSelectedJava ? blaze.accentTint : blaze.themeBgInput
                                            border.color: isSelectedJava ? blaze.accentBorderMuted : blaze.themeBorder
                                            border.width: 1
                                        }
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 2
                                                Text {
                                                    text: modelData.label
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 11
                                                }
                                                Text {
                                                    text: modelData.path
                                                    color: blaze.themeTextMuted
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 10
                                                    elide: Text.ElideMiddle
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            TactileButton {
                                                text: isSelectedJava ? "Active" : "Use"
                                                variant: isSelectedJava ? "installed" : "ghost"
                                                fontSize: 10
                                                implicitWidth: 78
                                                implicitHeight: 30
                                                onClicked: {
                                                    javaPathField.text = modelData.path
                                                    blaze.setJavaOverride(modelData.path)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 5. MEMORY & WINDOW
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "memory"
                        Layout.fillWidth: true
                        spacing: 14

                        // Default RAM & JVM Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: memCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: memCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                Text {
                                    text: "Default Allocated Memory (RAM)"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Applied automatically to newly created instances. Existing instances keep their own memory settings unless synced via a profile."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "DEFAULT MAXIMUM MEMORY (-XMX)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                    Text { text: Math.round(defaultRamSlider.value) + " MB (" + (defaultRamSlider.value / 1024).toFixed(1) + " GB)"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 12; font.weight: Font.Bold }
                                }
                                SettingsSlider {
                                    id: defaultRamSlider
                                    from: 1024; to: 16384; stepSize: 512; value: blaze.defaultRamMb
                                    onMoved: {
                                        if (defaultMinRamSlider.value > value) defaultMinRamSlider.value = value
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "DEFAULT MINIMUM MEMORY (-XMS)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                    Text { text: Math.round(defaultMinRamSlider.value) + " MB"; color: blaze.themeTextSecondary; font.family: blaze.monoFontFamily; font.pixelSize: 12; font.weight: Font.Bold }
                                }
                                SettingsSlider {
                                    id: defaultMinRamSlider
                                    from: 256; to: 8192; stepSize: 256; value: blaze.defaultMinRamMb
                                    onMoved: {
                                        if (value > defaultRamSlider.value) defaultRamSlider.value = Math.max(1024, Math.ceil(value / 512) * 512)
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                Text {
                                    text: "DEFAULT EXTRA JVM ARGUMENTS (APPLIED WHEN INSTANCE OVERRIDE IS BLANK)"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                TextField {
                                    id: defaultJvmArgsField
                                    Layout.fillWidth: true; implicitHeight: 38
                                    placeholderText: "e.g. -XX:+UnlockExperimentalVMOptions -XX:G1NewSizePercent=20"
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    leftPadding: 12
                                    background: OreFieldBg { focused: defaultJvmArgsField.activeFocus }
                                }
                            }
                        }

                        // Default Window Size Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: winCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: winCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Default Game Window"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                SettingsToggleRow {
                                    id: defFullscreenToggle
                                    title: "Start Minecraft in Fullscreen"
                                    subtitle: "Launch new instances directly in fullscreen mode."
                                    checked: blaze.defaultFullscreen
                                    onToggled: function(v) {
                                        checked = v
                                        settingsRoot.saveMemoryAndWindow()
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    id: defCustomWinToggle
                                    title: "Use custom default window resolution"
                                    subtitle: "Override Minecraft's default 854 x 480 startup window dimensions."
                                    rowEnabled: !defFullscreenToggle.checked
                                    checked: blaze.defaultCustomWindowSize
                                    onToggled: function(v) {
                                        checked = v
                                        settingsRoot.saveMemoryAndWindow()
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    enabled: !defFullscreenToggle.checked && defCustomWinToggle.checked
                                    opacity: enabled ? 1.0 : 0.45

                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 4
                                        Text { text: "WIDTH (PX)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                        TextField {
                                            id: defWinWidthField
                                            Layout.fillWidth: true; implicitHeight: 36
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 10
                                            validator: IntValidator { bottom: 320; top: 7680 }
                                            background: OreFieldBg { focused: defWinWidthField.activeFocus }
                                        }
                                    }

                                    Text {
                                        text: "x"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 14
                                        Layout.alignment: Qt.AlignBottom
                                        Layout.bottomMargin: 8
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 4
                                        Text { text: "HEIGHT (PX)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                                        TextField {
                                            id: defWinHeightField
                                            Layout.fillWidth: true; implicitHeight: 36
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 10
                                            validator: IntValidator { bottom: 240; top: 4320 }
                                            background: OreFieldBg { focused: defWinHeightField.activeFocus }
                                        }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    enabled: !defFullscreenToggle.checked && defCustomWinToggle.checked
                                    opacity: enabled ? 1.0 : 0.45

                                    Repeater {
                                        model: settingsRoot.windowPresets
                                        delegate: TactileButton {
                                            text: modelData.label
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 30
                                            onClicked: {
                                                defWinWidthField.text = String(modelData.w)
                                                defWinHeightField.text = String(modelData.h)
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Item { Layout.fillWidth: true }
                                    TactileButton {
                                        text: "Save Memory & Window Defaults"
                                        variant: "primary"
                                        fontSize: 11
                                        implicitHeight: 38
                                        onClicked: settingsRoot.saveMemoryAndWindow()
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 6. LAUNCH HOOKS
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "hooks"
                        Layout.fillWidth: true
                        spacing: 14

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: hooksCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: hooksCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                Text {
                                    text: "Global Launch Command Hooks"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Run custom shell commands before, around, or after every Minecraft session. Any hook configured inside a specific instance's settings overrides these global defaults."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    text: "PRE-LAUNCH COMMAND (RUNS BEFORE MINECRAFT STARTS)"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                                TextField {
                                    id: preHookField
                                    Layout.fillWidth: true; implicitHeight: 38
                                    placeholderText: "Optional shell command executed in the instance game directory"
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    leftPadding: 12
                                    background: OreFieldBg { focused: preHookField.activeFocus }
                                }

                                Text {
                                    text: "WRAPPER COMMAND (PREFIXES THE JAVA EXECUTABLE)"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                                TextField {
                                    id: wrapperHookField
                                    Layout.fillWidth: true; implicitHeight: 38
                                    placeholderText: "Optional wrapper command and flags"
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    leftPadding: 12
                                    background: OreFieldBg { focused: wrapperHookField.activeFocus }
                                }

                                Text {
                                    text: "POST-EXIT COMMAND (RUNS AFTER MINECRAFT CLOSES)"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                                TextField {
                                    id: postHookField
                                    Layout.fillWidth: true; implicitHeight: 38
                                    placeholderText: "Optional cleanup or backup command executed after exit"
                                    placeholderTextColor: blaze.themeTextDim
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 12
                                    leftPadding: 12
                                    background: OreFieldBg { focused: postHookField.activeFocus }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    TactileButton {
                                        text: "Clear All"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 36
                                        onClicked: {
                                            preHookField.text = ""
                                            wrapperHookField.text = ""
                                            postHookField.text = ""
                                            blaze.setGlobalLaunchHooks("", "", "")
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    TactileButton {
                                        text: "Save Launch Hooks"
                                        variant: "primary"
                                        fontSize: 11
                                        implicitHeight: 38
                                        onClicked: blaze.setGlobalLaunchHooks(preHookField.text, wrapperHookField.text, postHookField.text)
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // 7. SETTINGS PROFILE SYNCING
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "profiles"
                        Layout.fillWidth: true
                        spacing: 14

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: profilesSyncCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: profilesSyncCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "Settings Profiles & Cross-Instance Sync"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        color: blaze.themeBgFrame
                                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                        implicitWidth: spCountLbl.implicitWidth + 16
                                        implicitHeight: 22
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusControl
                                            color: blaze.accentTint
                                            border.color: blaze.accentBorderMuted; border.width: 1
                                        }
                                        Text {
                                            id: spCountLbl
                                            anchors.centerIn: parent
                                            text: blaze.settingsProfiles.length + (blaze.settingsProfiles.length === 1 ? " PROFILE" : " PROFILES")
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Manage saved keybind, video, audio, and server presets or sync settings across all stopped instances."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    visible: blaze.settingsProfiles.length === 0
                                    Layout.fillWidth: true
                                    text: "No saved profiles yet. Click + below to create a profile from an instance or sync settings."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                }

                                Repeater {
                                    model: blaze.settingsProfiles
                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: setProfRowCol.implicitHeight + 20
                                        color: blaze.themeBgFrame
                                        radius: blaze.themeRadiusCard
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusCard
                                            color: modelData.isDefault ? blaze.accentTint : blaze.themeBgInput
                                            border.color: modelData.isDefault ? blaze.accentBorderMuted : blaze.themeBorder
                                            border.width: 1
                                        }

                                        ColumnLayout {
                                            id: setProfRowCol
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                            anchors.margins: 10
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8

                                                        Text {
                                                            text: modelData.name || "Profile"
                                                            color: blaze.themeTextPrimary
                                                            font.family: blaze.uiFontFamily
                                                            font.pixelSize: 13
                                                            font.weight: Font.Bold
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }

                                                        Rectangle {
                                                            visible: Boolean(modelData.isDefault)
                                                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                                                            color: blaze.accentTint
                                                            border.color: blaze.accentBorderMuted
                                                            border.width: 1
                                                            implicitWidth: setDefBadgeLbl.implicitWidth + 12
                                                            implicitHeight: 18
                                                            Text {
                                                                id: setDefBadgeLbl
                                                                anchors.centerIn: parent
                                                                text: "DEFAULT FOR NEW INSTANCES"
                                                                color: blaze.accentSoft
                                                                font.family: blaze.monoFontFamily
                                                                font.pixelSize: 9
                                                                font.weight: Font.Bold
                                                            }
                                                        }

                                                        Text {
                                                            text: modelData.updatedAt || ""
                                                            color: blaze.themeTextDim
                                                            font.family: blaze.monoFontFamily
                                                            font.pixelSize: 10
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: ((modelData.tags && modelData.tags.length > 0) ? modelData.tags.join(" | ") : "Saved preset") +
                                                              (modelData.optionKeyCount > 0 ? (" | " + modelData.optionKeyCount + " keys") : "") +
                                                              (modelData.sourceInstanceName ? ("  --  from " + modelData.sourceInstanceName) : "")
                                                        color: blaze.themeTextMuted
                                                        font.family: blaze.monoFontFamily
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                TactileButton {
                                                    text: "Sync All"
                                                    variant: "primary"
                                                    fontSize: 10
                                                    implicitWidth: 96
                                                    implicitHeight: 32
                                                    ToolTip.visible: isHovered
                                                    ToolTip.delay: 250
                                                    ToolTip.text: "Apply this profile across all stopped instances"
                                                    onClicked: blaze.applySettingsProfileToAllInstances(modelData.id)
                                                }

                                                Item {
                                                    implicitWidth: 32
                                                    implicitHeight: 32

                                                    TactileButton {
                                                        id: setProfDotsBtn
                                                        anchors.fill: parent
                                                        text: ""
                                                        iconKind: "dots"
                                                        variant: "ghost"
                                                        implicitHeight: 32
                                                        onClicked: {
                                                            settingsRoot.confirmDeleteProfileId = ""
                                                            setProfMenu.open()
                                                        }
                                                    }

                                                    Popup {
                                                        id: setProfMenu
                                                        x: setProfDotsBtn.width - width
                                                        y: setProfDotsBtn.height + 4
                                                        width: 190
                                                        padding: 6
                                                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                                                        enter: Transition {
                                                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 100; easing.type: Easing.OutCubic }
                                                        }
                                                        exit: Transition {
                                                            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 75; easing.type: Easing.InQuad }
                                                        }

                                                        background: Rectangle {
                                                            color: blaze.themeBgFrame
                                                            radius: blaze.themeRadiusCard
                                                            Rectangle {
                                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                                radius: blaze.themeRadiusCard
                                                                color: blaze.themeBgPopup; border.color: blaze.themeBorderStrong; border.width: 1
                                                            }
                                                        }

                                                        contentItem: ColumnLayout {
                                                            spacing: 2

                                                            SettingsMenuRow {
                                                                label: modelData.isDefault ? "Clear Default" : "Set Default for New"
                                                                onTriggered: {
                                                                    setProfMenu.close()
                                                                    blaze.setDefaultSettingsProfile(modelData.isDefault ? "" : modelData.id)
                                                                }
                                                            }

                                                            SettingsMenuRow {
                                                                label: "Rename"
                                                                onTriggered: {
                                                                    setProfMenu.close()
                                                                    settingsRoot.confirmDeleteProfileId = ""
                                                                    settingsRoot.renamingProfileId = modelData.id
                                                                }
                                                            }

                                                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }

                                                            SettingsMenuRow {
                                                                visible: settingsRoot.confirmDeleteProfileId !== modelData.id
                                                                label: "Delete"
                                                                dangerItem: true
                                                                onTriggered: settingsRoot.confirmDeleteProfileId = modelData.id
                                                            }

                                                            SettingsMenuRow {
                                                                visible: settingsRoot.confirmDeleteProfileId === modelData.id
                                                                label: "Confirm Delete?"
                                                                dangerItem: true
                                                                onTriggered: {
                                                                    settingsRoot.confirmDeleteProfileId = ""
                                                                    setProfMenu.close()
                                                                    blaze.deleteSettingsProfile(modelData.id)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                visible: settingsRoot.renamingProfileId === modelData.id
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    id: setRenameField
                                                    Layout.fillWidth: true
                                                    implicitHeight: 32
                                                    text: modelData.name || ""
                                                    color: blaze.themeTextPrimary
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    leftPadding: 10
                                                    background: OreFieldBg { focused: setRenameField.activeFocus }
                                                    onAccepted: {
                                                        if (blaze.renameSettingsProfile(modelData.id, text)) {
                                                            settingsRoot.renamingProfileId = ""
                                                        }
                                                    }
                                                }
                                                TactileButton {
                                                    text: "Save"
                                                    variant: "primary"
                                                    fontSize: 10
                                                    implicitHeight: 32
                                                    implicitWidth: 68
                                                    onClicked: {
                                                        if (blaze.renameSettingsProfile(modelData.id, setRenameField.text)) {
                                                            settingsRoot.renamingProfileId = ""
                                                        }
                                                    }
                                                }
                                                TactileButton {
                                                    text: "Cancel"
                                                    variant: "ghost"
                                                    fontSize: 10
                                                    implicitHeight: 32
                                                    implicitWidth: 68
                                                    onClicked: settingsRoot.renamingProfileId = ""
                                                }
                                            }
                                        }
                                    }
                                }

                                // Plus button below profiles to open Profile Creation & Sync menu
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    TactileButton {
                                        text: ""
                                        iconKind: "plus"
                                        variant: "ghost"
                                        implicitWidth: 38
                                        implicitHeight: 38
                                        ToolTip.visible: isHovered
                                        ToolTip.delay: 250
                                        ToolTip.text: "Create a profile from an instance or sync settings across all instances"
                                        onClicked: {
                                            setNewProfileNameField.text = ""
                                            profileBuilderPopup.open()
                                        }
                                    }

                                    Text {
                                        text: "Create a profile from an instance or sync settings"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    // =========================================================
                    // CATEGORY 8: SNAPSHOTS (Instances & Servers Sub-Categories)
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "snapshots"
                        Layout.fillWidth: true
                        spacing: 16

                        // Sub-Category Switcher: Instances | Servers
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            TactileButton {
                                text: "Instances"
                                variant: settingsRoot.snapshotsSubTab === "instances" ? "primary" : "ghost"
                                fontSize: 11
                                implicitHeight: 34
                                onClicked: settingsRoot.snapshotsSubTab = "instances"
                            }
                            TactileButton {
                                text: "Servers"
                                variant: settingsRoot.snapshotsSubTab === "servers" ? "primary" : "ghost"
                                fontSize: 11
                                implicitHeight: 34
                                onClicked: settingsRoot.snapshotsSubTab = "servers"
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // -----------------------------------------------------
                        // SUB-CATEGORY A: INSTANCES
                        // -----------------------------------------------------
                        ColumnLayout {
                            visible: settingsRoot.snapshotsSubTab === "instances"
                            Layout.fillWidth: true
                            spacing: 16

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: snapCfgCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: snapCfgCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Global Snapshot Settings"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                SettingsToggleRow {
                                    title: "Auto-snapshot before bulk updates & modpack upgrades"
                                    subtitle: "Automatically capture mods, resource packs, shaders, datapacks, config/, kubejs/, and options.txt before Update All, Modpack Upgrades, Bulk Remove, or Mod Transfers."
                                    checked: blaze.autoSnapshotBeforeUpdates
                                    onToggled: function(v) {
                                        blaze.setGlobalSnapshotSettings(v, blaze.maxAutoSnapshots, blaze.snapshotBackupJars)
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                SettingsToggleRow {
                                    title: "Back up mod & pack files for full version rollbacks"
                                    subtitle: "Keep mod JARs, resource packs, shaders, and datapacks restorable on full rollback."
                                    checked: blaze.snapshotBackupJars
                                    onToggled: function(v) {
                                        blaze.setGlobalSnapshotSettings(blaze.autoSnapshotBeforeUpdates, blaze.maxAutoSnapshots, v, blaze.snapshotStorageMode)
                                    }
                                }

                                OreComboBox {
                                    id: globalSnapStorageCombo
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    enabled: blaze.snapshotBackupJars
                                    opacity: blaze.snapshotBackupJars ? 1.0 : 0.45
                                    label: "MOD & PACK SNAPSHOT STORAGE MODE"
                                    readonly property var keys: ["hardlink", "redownload", "copy"]
                                    readonly property var labels: [
                                        "Hard Link",
                                        "On-Demand Re-download",
                                        "Full Copy"
                                    ]
                                    model: labels
                                    itemTooltips: [
                                        "Saves almost zero extra disk space by linking directly to your existing mod and pack files. If you later delete or update a mod, the snapshot still keeps the old copy safe for instant offline rollbacks.",
                                        "Does not store copies of Modrinth or CurseForge mods/packs, keeping snapshots tiny. When you roll back, Blaze Launcher automatically re-downloads any missing older versions from the internet (custom local mods are still kept offline).",
                                        "Makes a completely separate copy of every mod and pack file inside your snapshots folder. Uses more disk space, but keeps every snapshot 100% independent and available offline."
                                    ]
                                    currentIndex: Math.max(0, keys.indexOf(blaze.snapshotStorageMode || "hardlink"))
                                    displayValue: labels[Math.max(0, keys.indexOf(blaze.snapshotStorageMode || "hardlink"))]
                                    onActivated: function(idx) {
                                        if (idx >= 0 && idx < keys.length) {
                                            blaze.setGlobalSnapshotSettings(
                                                blaze.autoSnapshotBeforeUpdates,
                                                blaze.maxAutoSnapshots,
                                                blaze.snapshotBackupJars,
                                                keys[idx]
                                            )
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: "Auto-snapshot retention limit (per instance)"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            text: "Oldest automatic snapshots above this limit are pruned automatically. Manual snapshots are never deleted."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Row {
                                        spacing: 6
                                        Repeater {
                                            model: [5, 10, 15, 25, 50]
                                            delegate: TactileButton {
                                                text: String(modelData)
                                                variant: blaze.maxAutoSnapshots === modelData ? "primary" : "ghost"
                                                fontSize: 10
                                                implicitWidth: 42
                                                implicitHeight: 30
                                                onClicked: blaze.setGlobalSnapshotSettings(blaze.autoSnapshotBeforeUpdates, modelData, blaze.snapshotBackupJars)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Global .gitignore-Style Snapshot Ignore List Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: snapIgnoreCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: snapIgnoreCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: "Default Snapshot Ignore List (.gitignore)"
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 13
                                        }
                                        Text {
                                            text: "Files and folders matching these patterns are skipped during snapshots and left untouched on rollback. Supports # comments, * / ** / ? globs, trailing / for directories, and ! to re-include a path."
                                            color: blaze.themeTextMuted
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 230
                                    color: blaze.themeBgFrame
                                    radius: blaze.themeRadiusControl
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusControl
                                        color: blaze.themeBgInput
                                        border.color: globalSnapIgnoreEdit.activeFocus ? blaze.accentBright : blaze.themeBorder
                                        border.width: 1
                                        clip: true

                                        Flickable {
                                            id: globalIgnoreFlick
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            contentWidth: width
                                            contentHeight: globalSnapIgnoreEdit.implicitHeight
                                            clip: true
                                            boundsBehavior: Flickable.StopAtBounds
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                            TextArea {
                                                id: globalSnapIgnoreEdit
                                                width: globalIgnoreFlick.width - 10
                                                height: Math.max(globalIgnoreFlick.height, implicitHeight)
                                                text: blaze.snapshotIgnorePatterns
                                                color: blaze.themeTextPrimary
                                                selectionColor: blaze.accentColor
                                                selectedTextColor: "#FFFFFF"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 11
                                                wrapMode: TextEdit.NoWrap
                                                background: null
                                                padding: 4
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: globalSnapIgnoreEdit.text !== blaze.snapshotIgnorePatterns
                                              ? "Unsaved changes to ignore rules"
                                              : "Matches saved global ignore list"
                                        color: globalSnapIgnoreEdit.text !== blaze.snapshotIgnorePatterns
                                               ? "#FFD080" : blaze.themeTextDim
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 10
                                        Layout.fillWidth: true
                                    }

                                    TactileButton {
                                        text: "Reset Defaults"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 32
                                        onClicked: {
                                            blaze.resetGlobalSnapshotIgnorePatterns()
                                            globalSnapIgnoreEdit.text = blaze.snapshotIgnorePatterns
                                        }
                                    }

                                    TactileButton {
                                        text: "Save Ignore List"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 32
                                        enabledButton: globalSnapIgnoreEdit.text !== blaze.snapshotIgnorePatterns
                                        onClicked: blaze.setGlobalSnapshotIgnorePatterns(globalSnapIgnoreEdit.text)
                                    }
                                }
                            }
                        }
                        } // end Instances sub-category

                        // -----------------------------------------------------
                        // SUB-CATEGORY B: SERVERS (Independent Global Server Defaults)
                        // -----------------------------------------------------
                        ColumnLayout {
                            visible: settingsRoot.snapshotsSubTab === "servers"
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: srvSnapCfgCol.implicitHeight + 36
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                                }

                                ColumnLayout {
                                    id: srvSnapCfgCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 18
                                    spacing: 14

                                    Text {
                                        text: "Global Server Snapshot Settings"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                    }

                                    SettingsToggleRow {
                                        title: "Auto-snapshot before server plugin/mod changes & instance sync"
                                        subtitle: "Automatically capture plugins, mods, datapacks, server.properties, bukkit/spigot/purpur configs, and plugin configs before installing, removing, or syncing."
                                        checked: blaze.serverAutoSnapshotBeforeUpdates
                                        onToggled: function(v) {
                                            blaze.setGlobalServerSnapshotSettings(v, blaze.serverMaxAutoSnapshots, blaze.serverSnapshotBackupJars)
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                    SettingsToggleRow {
                                        title: "Back up plugin, mod & datapack files for full version rollbacks"
                                        subtitle: "Keep server plugin JARs, mod JARs, and world datapacks restorable on full rollback."
                                        checked: blaze.serverSnapshotBackupJars
                                        onToggled: function(v) {
                                            blaze.setGlobalServerSnapshotSettings(blaze.serverAutoSnapshotBeforeUpdates, blaze.serverMaxAutoSnapshots, v, blaze.serverSnapshotStorageMode)
                                        }
                                    }

                                    OreComboBox {
                                        id: globalSrvSnapStorageCombo
                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        enabled: blaze.serverSnapshotBackupJars
                                        opacity: blaze.serverSnapshotBackupJars ? 1.0 : 0.45
                                        label: "PLUGIN, MOD & PACK SNAPSHOT STORAGE MODE"
                                        readonly property var keys: ["hardlink", "redownload", "copy"]
                                        readonly property var labels: [
                                            "Hard Link",
                                            "On-Demand Re-download",
                                            "Full Copy"
                                        ]
                                        model: labels
                                        itemTooltips: [
                                            "Saves almost zero extra disk space by linking directly to your existing server plugin and mod files. If you later delete or update a plugin, the snapshot still keeps the old copy safe for instant offline rollbacks.",
                                            "Does not store copies of Modrinth plugins/mods, keeping server snapshots tiny. When you roll back, Blaze Launcher automatically re-downloads any missing older versions from the internet (custom local JARs are still kept offline).",
                                            "Makes a completely separate copy of every server plugin, mod, and datapack inside your snapshots folder. Uses more disk space, but keeps every snapshot 100% independent and available offline."
                                        ]
                                        currentIndex: Math.max(0, keys.indexOf(blaze.serverSnapshotStorageMode || "hardlink"))
                                        displayValue: labels[Math.max(0, keys.indexOf(blaze.serverSnapshotStorageMode || "hardlink"))]
                                        onActivated: function(idx) {
                                            if (idx >= 0 && idx < keys.length) {
                                                blaze.setGlobalServerSnapshotSettings(
                                                    blaze.serverAutoSnapshotBeforeUpdates,
                                                    blaze.serverMaxAutoSnapshots,
                                                    blaze.serverSnapshotBackupJars,
                                                    keys[idx]
                                                )
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: "Auto-snapshot retention limit (per server)"
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                            }
                                            Text {
                                                text: "Oldest automatic snapshots above this limit are pruned automatically. Manual snapshots are never deleted."
                                                color: blaze.themeTextMuted
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Row {
                                            spacing: 6
                                            Repeater {
                                                model: [5, 10, 15, 25, 50]
                                                delegate: TactileButton {
                                                    text: String(modelData)
                                                    variant: blaze.serverMaxAutoSnapshots === modelData ? "primary" : "ghost"
                                                    fontSize: 10
                                                    implicitWidth: 42
                                                    implicitHeight: 30
                                                    onClicked: blaze.setGlobalServerSnapshotSettings(blaze.serverAutoSnapshotBeforeUpdates, modelData, blaze.serverSnapshotBackupJars)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Global Server .gitignore-Style Snapshot Ignore List Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: srvSnapIgnoreCol.implicitHeight + 36
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                                }

                                ColumnLayout {
                                    id: srvSnapIgnoreCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 18
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: "Default Server Snapshot Ignore List (.gitignore)"
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.pixelFontFamily
                                                font.pixelSize: 13
                                            }
                                            Text {
                                                text: "Files and folders matching these patterns are skipped during server snapshots and left untouched on rollback. Supports # comments, * / ** / ? globs, trailing / for directories, and ! to re-include a path."
                                                color: blaze.themeTextMuted
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 230
                                        color: blaze.themeBgFrame
                                        radius: blaze.themeRadiusControl
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: blaze.themeFrameWidth
                                            radius: blaze.themeRadiusControl
                                            color: blaze.themeBgInput
                                            border.color: globalSrvSnapIgnoreEdit.activeFocus ? blaze.accentBright : blaze.themeBorder
                                            border.width: 1
                                            clip: true

                                            Flickable {
                                                id: globalSrvIgnoreFlick
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                contentWidth: width
                                                contentHeight: globalSrvSnapIgnoreEdit.implicitHeight
                                                clip: true
                                                boundsBehavior: Flickable.StopAtBounds
                                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                                TextArea {
                                                    id: globalSrvSnapIgnoreEdit
                                                    width: globalSrvIgnoreFlick.width - 10
                                                    height: Math.max(globalSrvIgnoreFlick.height, implicitHeight)
                                                    text: blaze.serverSnapshotIgnorePatterns
                                                    color: blaze.themeTextPrimary
                                                    selectionColor: blaze.accentColor
                                                    selectedTextColor: "#FFFFFF"
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 11
                                                    wrapMode: TextEdit.NoWrap
                                                    background: null
                                                    padding: 4
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: globalSrvSnapIgnoreEdit.text !== blaze.serverSnapshotIgnorePatterns
                                                  ? "Unsaved changes to server ignore rules"
                                                  : "Matches saved global server ignore list"
                                            color: globalSrvSnapIgnoreEdit.text !== blaze.serverSnapshotIgnorePatterns
                                                   ? "#FFD080" : blaze.themeTextDim
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            Layout.fillWidth: true
                                        }

                                        TactileButton {
                                            text: "Reset Defaults"
                                            variant: "ghost"
                                            fontSize: 10
                                            implicitHeight: 32
                                            onClicked: {
                                                blaze.resetGlobalServerSnapshotIgnorePatterns()
                                                globalSrvSnapIgnoreEdit.text = blaze.serverSnapshotIgnorePatterns
                                            }
                                        }

                                        TactileButton {
                                            text: "Save Ignore List"
                                            variant: "primary"
                                            fontSize: 10
                                            implicitHeight: 32
                                            enabledButton: globalSrvSnapIgnoreEdit.text !== blaze.serverSnapshotIgnorePatterns
                                            onClicked: blaze.setGlobalServerSnapshotIgnorePatterns(globalSrvSnapIgnoreEdit.text)
                                        }
                                    }
                                }
                            }
                        } // end Servers sub-category
                    }

                    // =========================================================
                    // 9. BLAZE BAR OVERLAY
                    // =========================================================
                    ColumnLayout {
                        visible: settingsRoot.activeCategory === "blazebar"
                        Layout.fillWidth: true
                        spacing: 14

                        // Overlay Enable, Dock Side & Background Dim Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: bbMainCardCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: bbMainCardCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Text {
                                        text: "Blaze Bar In-Game Overlay"
                                        color: blaze.themeTextPrimary
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 13
                                        Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        implicitWidth: bbInGameBadgeTxt.implicitWidth + 16
                                        implicitHeight: 24
                                        radius: blaze.themeRadiusSmall
                                        color: blaze.themeBgInput
                                        border.color: blaze.blazeBarEnabled ? blaze.accentBorderMuted : blaze.themeBorder
                                        border.width: 1
                                        Text {
                                            id: bbInGameBadgeTxt
                                            anchors.centerIn: parent
                                            text: blaze.blazeBarEnabled ? ("IN-GAME ONLY  |  " + blaze.blazeBarHotkey) : "DISABLED"
                                            color: blaze.blazeBarEnabled ? blaze.accentSoft : blaze.themeTextMuted
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                SettingsToggleRow {
                                    title: "Enable Blaze Bar Overlay"
                                    subtitle: "Opens strictly while playing a launched Minecraft window (Borderless Fullscreen or Windowed) without switching to the launcher."
                                    checked: blaze.blazeBarEnabled
                                    onToggled: function(v) { blaze.setBlazeBarEnabled(v) }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                // Dock Side Selector
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    enabled: blaze.blazeBarEnabled
                                    opacity: enabled ? 1.0 : 0.45

                                    Text {
                                        text: "SIDEBAR DOCK EDGE"
                                        color: blaze.themeTextMuted
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 10
                                    }
                                    Text {
                                        text: "Navigation tabs automatically sit on the outer edge of the screen."
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        TactileButton {
                                            text: "Right Edge"
                                            variant: blaze.blazeBarEdge !== "left" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 34
                                            onClicked: blaze.setBlazeBarEdge("right")
                                        }
                                        TactileButton {
                                            text: "Left Edge"
                                            variant: blaze.blazeBarEdge === "left" ? "primary" : "ghost"
                                            fontSize: 10
                                            implicitHeight: 34
                                            onClicked: blaze.setBlazeBarEdge("left")
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                                // Background Dim Intensity Slider (0% - 70%)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    enabled: blaze.blazeBarEnabled
                                    opacity: enabled ? 1.0 : 0.45

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "BACKGROUND DIM OVER MINECRAFT"
                                            color: blaze.themeTextMuted
                                            font.family: blaze.pixelFontFamily
                                            font.pixelSize: 10
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: Math.round(bbDimSlider.value) === 0
                                                  ? "0% (No Dim)"
                                                  : (Math.round(bbDimSlider.value) + "%")
                                            color: blaze.accentSoft
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        text: "Dim the game screen behind Blaze Bar when the overlay is open (0% = no dim, max 70%)."
                                        color: blaze.themeTextDim
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    SettingsSlider {
                                        id: bbDimSlider
                                        from: 0
                                        to: 70
                                        stepSize: 5
                                        value: blaze.blazeBarDimPercent
                                        onMoved: blaze.setBlazeBarDimPercent(Math.round(value))
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: [0, 20, 35, 50, 70]
                                            delegate: TactileButton {
                                                text: modelData === 0 ? "0% (Off)" : (modelData + "%")
                                                variant: blaze.blazeBarDimPercent === modelData ? "primary" : "ghost"
                                                fontSize: 9
                                                implicitHeight: 28
                                                onClicked: {
                                                    bbDimSlider.value = modelData
                                                    blaze.setBlazeBarDimPercent(modelData)
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                            }
                        }

                        // Keybinds Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: bbKeysCol.implicitHeight + 36
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            enabled: blaze.blazeBarEnabled
                            opacity: enabled ? 1.0 : 0.45
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                            }

                            ColumnLayout {
                                id: bbKeysCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 18
                                spacing: 14

                                Text {
                                    text: "Global Keybinds"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 13
                                }

                                Text {
                                    text: "Use modifier combinations like Alt+B, Ctrl+Shift+B, Alt+Shift+P, or function keys like F9 / F10."
                                    color: blaze.themeTextMuted
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "TOGGLE BLAZE BAR"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                            Text {
                                                text: blaze.blazeBarHotkeyOk ? "ACTIVE" : "IN USE"
                                                color: blaze.blazeBarHotkeyOk ? "#6CF5A8" : "#FF8A94"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                        TextField {
                                            id: bbBarHotkeyField
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            placeholderText: "Alt+B"
                                            placeholderTextColor: blaze.themeTextDim
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 12
                                            leftPadding: 10
                                            background: OreFieldBg { focused: bbBarHotkeyField.activeFocus }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "PRIVACY PANIC TOGGLE"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                                            Text {
                                                text: blaze.privacyHotkeyOk ? "ACTIVE" : "IN USE"
                                                color: blaze.privacyHotkeyOk ? "#6CF5A8" : "#FF8A94"
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }
                                        TextField {
                                            id: bbPrivHotkeyField
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            placeholderText: "Alt+Shift+P"
                                            placeholderTextColor: blaze.themeTextDim
                                            color: blaze.themeTextPrimary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 12
                                            leftPadding: 10
                                            background: OreFieldBg { focused: bbPrivHotkeyField.activeFocus }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    TactileButton {
                                        text: "Reset Defaults"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 34
                                        onClicked: {
                                            bbBarHotkeyField.text = "Alt+B"
                                            bbPrivHotkeyField.text = "Alt+Shift+P"
                                            blaze.setBlazeBarHotkeys("Alt+B", "Alt+Shift+P")
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    TactileButton {
                                        text: "Save Keybinds"
                                        variant: "emerald"
                                        fontSize: 10
                                        implicitHeight: 34
                                        onClicked: blaze.setBlazeBarHotkeys(bbBarHotkeyField.text, bbPrivHotkeyField.text)
                                    }
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 20 }
                }
            }
        }
    }

    // Storage Relocation Confirmation Modal
    Popup {
        id: relocateConfirmPopup
        anchors.centerIn: Overlay.overlay
        width: 510
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard; border.color: blaze.accentBright; border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: settingsRoot.pendingRelocateIsReset ? "Reset Storage to Default?" : "Relocate Blaze Data Directory?"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: relocateConfirmPopup.close()
                }
            }

            Text {
                text: "NEW STORAGE PATH"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusControl
                Rectangle { anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1; radius: blaze.themeRadiusControl }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 10
                    text: settingsRoot.pendingRelocateTarget.replace(/^file:\/\/\//, "")
                    color: blaze.accentSoft
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                }
            }

            SettingsCheck {
                checked: settingsRoot.relocateCopyExisting
                text: "Copy existing instances, worlds, versions & caches to new folder (Recommended)"
                onCheckedChanged: settingsRoot.relocateCopyExisting = checked
            }

            SettingsCheck {
                visible: settingsRoot.relocateCopyExisting
                checked: settingsRoot.relocateRemoveOld
                text: "Delete old files from previous folder after verified copy"
                onCheckedChanged: settingsRoot.relocateRemoveOld = checked
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                TactileButton { text: "Cancel"; variant: "ghost"; fontSize: 11; implicitHeight: 36; onClicked: relocateConfirmPopup.close() }
                TactileButton {
                    text: settingsRoot.relocateCopyExisting ? "Move & Switch" : "Switch Location"
                    variant: "emerald"
                    fontSize: 11
                    implicitWidth: 158
                    implicitHeight: 36
                    onClicked: {
                        relocateConfirmPopup.close()
                        if (settingsRoot.pendingRelocateIsReset) {
                            blaze.resetDataDirToDefault(settingsRoot.relocateCopyExisting, settingsRoot.relocateRemoveOld)
                        } else {
                            blaze.relocateDataDir(settingsRoot.pendingRelocateTarget, settingsRoot.relocateCopyExisting, settingsRoot.relocateRemoveOld)
                        }
                    }
                }
            }
        }
    }

    // Create Settings Profile & Cross-Instance Sync Modal
    Popup {
        id: profileBuilderPopup
        anchors.centerIn: Overlay.overlay
        width: 580
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 115; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.InQuad }
        }

        Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
        background: Rectangle {
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusModal
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusModal
                color: blaze.themeBgCard; border.color: blaze.themeBorderStrong; border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: "Create Profile & Sync Settings"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: profileBuilderPopup.close()
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

            OreComboBox {
                id: syncSourceCombo
                Layout.fillWidth: true
                implicitHeight: 46
                label: "SOURCE INSTANCE"
                displayValue: settingsRoot.effectiveSyncSourceLabel
                model: settingsRoot.syncSourceLabels
                onActivated: function(idx) {
                    var list = blaze.instances || []
                    if (idx >= 0 && idx < list.length) {
                        settingsRoot.syncSourceInstanceId = list[idx].id
                    }
                }
            }

            Text {
                text: "SETTINGS CATEGORIES"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 6

                SettingsCheck { id: setScopeKeybinds; text: "Keybinds (key_*)"; checked: true }
                SettingsCheck { id: setScopeControls; text: "Controls & Mouse Sensitivity"; checked: true }
                SettingsCheck { id: setScopeVideo; text: "Video, FOV & Graphics"; checked: true }
                SettingsCheck { id: setScopeAudio; text: "Audio & Subtitles"; checked: true }
                SettingsCheck { id: setScopeServers; text: "Multiplayer Servers (servers.dat)"; checked: true }
                SettingsCheck { id: setScopeLauncher; text: "RAM, JVM Args & Window Size"; checked: false }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

            Text {
                text: "SAVE AS NEW PROFILE"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: setNewProfileNameField
                    Layout.fillWidth: true
                    implicitHeight: 38
                    color: blaze.themeTextPrimary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    leftPadding: 12
                    placeholderText: "Profile name (e.g. PvP, Ultra Shaders, Low-End FPS)..."
                    placeholderTextColor: blaze.themeTextDim
                    background: OreFieldBg { focused: setNewProfileNameField.activeFocus }
                    onAccepted: {
                        if (blaze.saveSettingsProfileFromInstance(
                                settingsRoot.effectiveSyncSourceId,
                                setNewProfileNameField.text,
                                "",
                                setScopeKeybinds.checked,
                                setScopeControls.checked,
                                setScopeVideo.checked,
                                setScopeAudio.checked,
                                setScopeServers.checked,
                                setScopeLauncher.checked)) {
                            setNewProfileNameField.text = ""
                            profileBuilderPopup.close()
                        }
                    }
                }

                TactileButton {
                    text: "Save Profile"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 136
                    implicitHeight: 38
                    enabledButton: setNewProfileNameField.text.trim().length > 0 && settingsRoot.effectiveSyncSourceId.length > 0
                    onClicked: {
                        if (blaze.saveSettingsProfileFromInstance(
                                settingsRoot.effectiveSyncSourceId,
                                setNewProfileNameField.text,
                                "",
                                setScopeKeybinds.checked,
                                setScopeControls.checked,
                                setScopeVideo.checked,
                                setScopeAudio.checked,
                                setScopeServers.checked,
                                setScopeLauncher.checked)) {
                            setNewProfileNameField.text = ""
                            profileBuilderPopup.close()
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeBorder }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    text: "Sync Source to All Instances"
                    variant: "emerald"
                    fontSize: 10
                    implicitWidth: 214
                    implicitHeight: 38
                    enabledButton: blaze.instances.length > 1
                    onClicked: {
                        if (blaze.syncSettingsFromInstanceToAll(
                                settingsRoot.effectiveSyncSourceId,
                                setScopeKeybinds.checked,
                                setScopeControls.checked,
                                setScopeVideo.checked,
                                setScopeAudio.checked,
                                setScopeServers.checked,
                                setScopeLauncher.checked)) {
                            profileBuilderPopup.close()
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    text: "Close"
                    variant: "ghost"
                    fontSize: 11
                    implicitHeight: 38
                    onClicked: profileBuilderPopup.close()
                }
            }
        }
    }
}
