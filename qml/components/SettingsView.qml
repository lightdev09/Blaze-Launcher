import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: settingsRoot
    color: blaze.themeBgPage

    property string pendingRelocateTarget: ""
    property bool pendingRelocateIsReset: false
    property bool relocateCopyExisting: true
    property bool relocateRemoveOld: false

    // Settings Profiles & Cross-Instance Sync state
    property string syncSourceInstanceId: ""
    property string confirmDeleteProfileId: ""
    property string renamingProfileId: ""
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
    property string selectedDepPolicy: blaze.dependencyInstallPolicy || "ask"

    function syncDepCombo() {
        var idx = depPolicyKeys.indexOf(selectedDepPolicy)
        depPolicyCombo.currentIndex = idx >= 0 ? idx : 0
    }

    Connections {
        target: blaze
        function onSettingsChanged() {
            selectedDepPolicy = blaze.dependencyInstallPolicy || "ask"
            syncDepCombo()
            if (!customHexField.activeFocus) {
                customHexField.text = blaze.accentColor
            }
        }
    }

    Component.onCompleted: {
        clientIdField.text = blaze.msClientId
        cfKeyField.text = blaze.cfApiKey
        defaultRamSlider.value = blaze.defaultRamMb
        javaPathField.text = blaze.customJavaPath
        snapshotsCheck.checked = blaze.showSnapshots
        selectedDepPolicy = blaze.dependencyInstallPolicy || "ask"
        customHexField.text = blaze.accentColor
        syncDepCombo()
    }

    component OreFieldBg: Rectangle {
        property bool focused: false
        color: blaze.themeBgFrame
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
            leftPadding: schk.indicator.width + 8
            verticalAlignment: Text.AlignVCenter
        }
    }

    component SettingsMenuRow: Rectangle {
        id: smr
        property string label: ""
        property bool dangerItem: false
        signal triggered()
        Layout.fillWidth: true
        implicitHeight: 32
        color: smrArea.containsMouse ? (dangerItem ? blaze.themeDangerBg : blaze.themeBgCardHover) : "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 10
            text: smr.label
            color: smr.dangerItem ? blaze.themeDangerFg : (smrArea.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            font.weight: smr.dangerItem ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
        }

        MouseArea {
            id: smrArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: smr.triggered()
        }
    }

    ScrollView {
        id: root
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(900, root.availableWidth - 48)
            x: 24
            y: 22
            spacing: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Launcher Settings"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: "Configure global Java defaults, memory allocation, Microsoft OAuth client ID, and CurseForge API key."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                }
            }

            Rectangle {
                visible: blaze.settingsNotice.length > 0
                Layout.fillWidth: true
                implicitHeight: 40
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeSuccessBg; border.color: blaze.themeSuccessBorder; border.width: 1
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    text: blaze.settingsNotice
                    color: blaze.themeSuccessFg
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                }
            }

            // Appearance & Accent Color Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: appearanceCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: appearanceCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Appearance, Theme & Accent Color"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13; Layout.fillWidth: true }
                        Rectangle {
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusSmall
                            implicitWidth: activeHexRow.implicitWidth + 16
                            implicitHeight: 24
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusSmall
                                color: blaze.accentTint
                                border.color: blaze.accentBorderMuted
                                border.width: 1
                            }
                            RowLayout {
                                id: activeHexRow
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle { width: 10; height: 10; radius: blaze.themeRadiusSmall > 0 ? 2 : 0; color: blaze.accentColor; border.color: blaze.themeBorderStrong; border.width: 1 }
                                Text { text: blaze.accentColor; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 10; font.weight: Font.Bold }
                            }
                        }
                    }

                    // Desktop Theme Picker (Blaze Volcanic, Classic, Modern)
                    Text {
                        text: "DESKTOP THEME"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Repeater {
                            model: settingsRoot.themeOptions
                            delegate: Rectangle {
                                readonly property bool isSel: blaze.themeId === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: 82
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: isSel ? blaze.accentTint : (thHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                                    border.color: isSel ? blaze.accentBright : (thHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
                                    border.width: isSel ? 2 : 1
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Behavior on border.color { ColorAnimation { duration: 100 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 12

                                        // Mini theme geometry preview badge
                                        Rectangle {
                                            Layout.preferredWidth: 46
                                            Layout.preferredHeight: 46
                                            radius: modelData.previewRadius
                                            color: (modelData.id !== "volcanic" && blaze.isLightTheme) ? "#F4F6F8" : modelData.previewBg
                                            border.color: isSel ? blaze.accentBright : ((modelData.id !== "volcanic" && blaze.isLightTheme) ? "#C7CEDB" : modelData.previewBorder)
                                            border.width: 1

                                            Rectangle {
                                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                anchors.margins: 6
                                                height: 12
                                                radius: Math.min(4, modelData.previewRadius)
                                                color: (modelData.id !== "volcanic" && blaze.isLightTheme) ? "#FFFFFF" : modelData.previewCard
                                                border.color: (modelData.id !== "volcanic" && blaze.isLightTheme) ? "#D5DCE6" : modelData.previewBorder
                                                border.width: 1
                                            }
                                            Rectangle {
                                                anchors.left: parent.left; anchors.bottom: parent.bottom
                                                anchors.margins: 6
                                                width: 22; height: 10
                                                radius: Math.min(4, modelData.previewRadius)
                                                color: blaze.accentColor
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Text {
                                                    text: modelData.title
                                                    color: isSel ? blaze.accentSoft : blaze.themeTextPrimary
                                                    font.family: blaze.pixelFontFamily
                                                    font.pixelSize: 12
                                                    font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.DemiBold
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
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
                                                font.pixelSize: 9
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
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

                    // Color Mode Selector (Dark / Light / System — active for Classic & Modern)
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

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

                    Text {
                        text: "ACCENT COLOR"
                        color: blaze.themeTextMuted
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 10
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: accentPresets
                            delegate: Rectangle {
                                readonly property bool isSel: blaze.accentColor.toUpperCase() === modelData.hex.toUpperCase()
                                width: 96
                                height: 42
                                color: blaze.themeBgFrame

                                Rectangle {
                                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: isSel ? blaze.accentTint : (swHover.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt)
                                    border.color: isSel ? blaze.accentBright : (swHover.hovered ? blaze.themeBorderStrong : blaze.themeBorder)
                                    border.width: isSel ? 2 : 1
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Behavior on border.color { ColorAnimation { duration: 100 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 7

                                        Rectangle {
                                            Layout.preferredWidth: 18
                                            Layout.preferredHeight: 18
                                            color: blaze.themeBgFrame
                                            Rectangle {
                                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                                radius: blaze.themeRadiusCard
                                                color: modelData.hex
                                            }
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

            // Java & Memory Beveled Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: memCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: memCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 10

                    Text { text: "Java & Memory Defaults"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13 }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "DEFAULT MAXIMUM MEMORY (RAM)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10; Layout.fillWidth: true }
                        Text { text: Math.round(defaultRamSlider.value) + " MB"; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    Slider {
                        id: defaultRamSlider
                        Layout.fillWidth: true
                        from: 1024; to: 16384; stepSize: 512; value: blaze.defaultRamMb
                        background: Rectangle {
                            x: defaultRamSlider.leftPadding
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - (blaze.isModernTheme ? 3 : 5)
                            width: defaultRamSlider.availableWidth
                            height: blaze.isModernTheme ? 6 : 10
                            radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                                color: blaze.themeBgInput
                                Rectangle {
                                    width: defaultRamSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: blaze.isModernTheme ? 3 : blaze.themeRadiusSmall
                                    color: blaze.accentColor
                                }
                            }
                        }
                        handle: Rectangle {
                            x: defaultRamSlider.leftPadding + defaultRamSlider.visualPosition * (defaultRamSlider.availableWidth - width)
                            y: defaultRamSlider.topPadding + defaultRamSlider.availableHeight / 2 - height / 2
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

                    Text { text: "GLOBAL JAVA EXECUTABLE OVERRIDE (BLANK = AUTO MATCH)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: javaPathField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: "Auto-detect Java 8 / 17 / 21 / 25 per Minecraft version"
                        placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: javaPathField.activeFocus }
                    }

                    SettingsCheck {
                        id: snapshotsCheck
                        text: "Include Minecraft Snapshot builds in version dropdowns"
                        checked: blaze.showSnapshots
                    }

                    OreComboBox {
                        id: depPolicyCombo
                        Layout.fillWidth: true
                        implicitHeight: 46
                        label: "REQUIRED MOD DEPENDENCIES"
                        model: depPolicyLabels
                        onActivated: function(idx) {
                            if (idx >= 0 && idx < depPolicyKeys.length) {
                                selectedDepPolicy = depPolicyKeys[idx]
                            }
                        }
                    }
                }
            }

            // API Keys Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: apiCol.implicitHeight + 44
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: apiCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 22
                    spacing: 12

                    Text { text: "Authentication & Platform Keys"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13 }

                    Text { text: "MICROSOFT AZURE CLIENT ID (HTTP://LOCALHOST REDIRECT FOR PKCE)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: clientIdField
                        Layout.fillWidth: true; implicitHeight: 38
                        placeholderText: blaze.hasBuiltinMsClientId
                                         ? "Built-in Microsoft Client ID active (optional custom override)"
                                         : "Azure Application (client) ID"
                        placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: clientIdField.activeFocus }
                    }

                    Text { text: "CURSEFORGE ETERNAL API KEY (MODRINTH REQUIRES ZERO KEY)"; color: blaze.themeTextMuted; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                    TextField {
                        id: cfKeyField
                        Layout.fillWidth: true; implicitHeight: 38
                        echoMode: TextInput.PasswordEchoOnEdit
                        placeholderText: blaze.hasBuiltinCfApiKey
                                         ? "Built-in CurseForge API key active (optional custom override)"
                                         : "Paste CurseForge x-api-key..."
                        placeholderTextColor: blaze.themeTextDim; color: blaze.themeTextPrimary; font.family: blaze.monoFontFamily; font.pixelSize: 12; leftPadding: 12
                        background: OreFieldBg { focused: cfKeyField.activeFocus }
                    }
                }
            }

            // Storage & Data Directory Relocation Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: storageCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: storageCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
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
                            implicitWidth: stBadgeTxt.implicitWidth + 14
                            implicitHeight: 22
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusControl
                                color: blaze.isCustomDataDir ? blaze.accentTint : blaze.themeBgPopup
                                border.color: blaze.isCustomDataDir ? blaze.accentBright : blaze.themeBorder
                                border.width: 1
                            }
                            Text {
                                id: stBadgeTxt
                                anchors.centerIn: parent
                                text: blaze.isCustomDataDir ? "CUSTOM" : "DEFAULT"
                                color: blaze.isCustomDataDir ? blaze.accentSoft : blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Move instances, Minecraft versions, libraries, assets, Java runtimes, and world backups to another drive (e.g. D:\\BlazeData)."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 48
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusCard
                            color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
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

                    // Live Relocation Progress Bar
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
                            Layout.fillWidth: true
                            height: 10
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth; color: blaze.themeBgInput
                                radius: blaze.themeRadiusCard
                                Rectangle {
                                    width: parent.width * (blaze.storageRelocateProgress / 100.0)
                                    height: parent.height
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

            // Discord Rich Presence Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: discordRpcCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: discordRpcCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 10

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
                            implicitWidth: drpcBadgeLbl.implicitWidth + 14
                            implicitHeight: 22
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusControl
                                color: blaze.discordRpcEnabled ? blaze.themeSuccessBg : "#181C26"
                                border.color: blaze.discordRpcEnabled ? blaze.themeSuccessBorder : blaze.themeBorder
                                border.width: 1
                            }
                            Text {
                                id: drpcBadgeLbl
                                anchors.centerIn: parent
                                text: blaze.discordRpcEnabled ? "ENABLED" : "DISABLED"
                                color: blaze.discordRpcEnabled ? blaze.themeSuccessFg : blaze.themeTextMuted
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Show your active Minecraft session, mod loader, and playtime on your Discord profile automatically."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }

                    SettingsCheck {
                        id: discordEnabledChk
                        checked: blaze.discordRpcEnabled
                        text: "Enable Discord Rich Presence"
                        onToggled: blaze.setDiscordRpcSettings(checked, discordIdleChk.checked, discordInstNameChk.checked)
                    }

                    SettingsCheck {
                        id: discordIdleChk
                        enabled: blaze.discordRpcEnabled
                        opacity: enabled ? 1.0 : 0.45
                        checked: blaze.discordRpcShowIdle
                        text: "Show status while idle in Blaze Launcher"
                        onToggled: blaze.setDiscordRpcSettings(discordEnabledChk.checked, checked, discordInstNameChk.checked)
                    }

                    SettingsCheck {
                        id: discordInstNameChk
                        enabled: blaze.discordRpcEnabled
                        opacity: enabled ? 1.0 : 0.45
                        checked: blaze.discordRpcShowInstanceName
                        text: "Display instance name in Discord status"
                        onToggled: blaze.setDiscordRpcSettings(discordEnabledChk.checked, discordIdleChk.checked, checked)
                    }
                }
            }

            // Settings Profiles & Cross-Instance Sync Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: profilesSyncCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: profilesSyncCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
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
                            implicitWidth: spCountLbl.implicitWidth + 14
                            implicitHeight: 22
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusControl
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
                        text: "Manage saved settings presets or sync settings across all stopped instances."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                    }

                    // Saved Profiles List (shown first)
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
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: modelData.isDefault ? "#151B27" : blaze.themeBgInput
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
                                                color: blaze.accentTint
                                                border.color: blaze.accentBorderMuted
                                                border.width: 1
                                                implicitWidth: setDefBadgeLbl.implicitWidth + 10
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

            // Detected Java Runtimes Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: javaListCol.implicitHeight + 36
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard; border.color: blaze.themeBorder; border.width: 1
                }

                ColumnLayout {
                    id: javaListCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Detected Local Java Runtimes (" + blaze.javaRuntimes.length + ")"; color: blaze.themeTextPrimary; font.family: blaze.pixelFontFamily; font.pixelSize: 13; Layout.fillWidth: true }
                        TactileButton { text: "Rescan"; variant: "ghost"; fontSize: 11; implicitHeight: 32; onClicked: blaze.rescanJava() }
                    }

                    Repeater {
                        model: blaze.javaRuntimes
                        delegate: Rectangle {
                            Layout.fillWidth: true; implicitHeight: 48; color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgInput; border.color: blaze.themeBorder; border.width: 1
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: modelData.label; color: blaze.themeTextPrimary; font.family: blaze.uiFontFamily; font.pixelSize: 12; font.weight: Font.Bold }
                                    Text { text: modelData.path; color: blaze.themeTextMuted; font.family: blaze.monoFontFamily; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                }
                                TactileButton { text: "Use"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: javaPathField.text = modelData.path }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                TactileButton { text: "Data Folder"; variant: "ghost"; fontSize: 11; implicitHeight: 40; onClicked: blaze.openDataDir() }
                TactileButton { text: "Refresh Versions"; variant: "ghost"; fontSize: 11; implicitHeight: 40; onClicked: blaze.refreshVersions() }
                Item { Layout.fillWidth: true }
                TactileButton {
                    text: "Save Settings"
                    variant: "primary"
                    fontSize: 12
                    implicitWidth: 168
                    implicitHeight: 42
                    onClicked: blaze.saveSettings(clientIdField.text, cfKeyField.text, Math.round(defaultRamSlider.value), javaPathField.text, snapshotsCheck.checked, selectedDepPolicy)
                }
            }

            Item { implicitHeight: 20 }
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
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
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

            CheckBox {
                id: copyExistingChk
                checked: settingsRoot.relocateCopyExisting
                text: "Copy existing instances, worlds, versions & caches to new folder (Recommended)"
                onCheckedChanged: settingsRoot.relocateCopyExisting = checked
                indicator: Rectangle {
                    implicitWidth: 18; implicitHeight: 18
                    y: parent.height / 2 - height / 2
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: copyExistingChk.checked ? blaze.accentColor : blaze.themeBgPopup
                        border.color: copyExistingChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                        border.width: 1
                    }
                }
                contentItem: Text { text: copyExistingChk.text; color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 12; leftPadding: 24; wrapMode: Text.WordWrap; verticalAlignment: Text.AlignVCenter }
            }

            CheckBox {
                id: removeOldChk
                visible: settingsRoot.relocateCopyExisting
                checked: settingsRoot.relocateRemoveOld
                text: "Delete old files from previous folder after verified copy"
                onCheckedChanged: settingsRoot.relocateRemoveOld = checked
                indicator: Rectangle {
                    implicitWidth: 18; implicitHeight: 18
                    y: parent.height / 2 - height / 2
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: removeOldChk.checked ? blaze.accentColor : blaze.themeBgPopup
                        border.color: removeOldChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                        border.width: 1
                    }
                }
                contentItem: Text { text: removeOldChk.text; color: blaze.themeTextSecondary; font.family: blaze.uiFontFamily; font.pixelSize: 12; leftPadding: 24; verticalAlignment: Text.AlignVCenter }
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
            Rectangle {
                anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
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
