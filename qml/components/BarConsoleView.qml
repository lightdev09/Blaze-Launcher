import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// World & server session-aware live Minecraft console with Error / Warn / Chat / Mod chips & Regex search
Item {
    id: consoleRoot
    objectName: "barConsoleView"

    property int selectedSession: -1 // -1 = All sessions
    property bool showErrors: true
    property bool showWarns: true
    property bool showChat: true
    property bool showInfo: true
    property bool modOnly: false
    property string searchQuery: ""
    property bool useRegex: false
    property bool autoScroll: true
    property bool copiedFlash: false
    property string lineCopiedToast: ""

    readonly property var filteredResult: {
        var _rev = barTelemetry.logRevision
        var _priv = blaze.privacyMode
        return barTelemetry.filterLogs(
            selectedSession,
            showErrors,
            showWarns,
            showChat,
            showInfo,
            modOnly,
            searchQuery,
            useRegex,
            _priv,
            600
        )
    }

    readonly property var logEntries: (filteredResult && filteredResult.entries) ? filteredResult.entries : []
    readonly property int matchedCount: (filteredResult && filteredResult.matchedCount) ? filteredResult.matchedCount : 0
    readonly property string regexError: (filteredResult && filteredResult.regexError) ? filteredResult.regexError : ""

    onLogEntriesChanged: {
        if (autoScroll && logEntries.length > 0) {
            Qt.callLater(function() { logList.positionViewAtEnd() })
        }
    }

    Timer {
        id: copyFlashTimer
        interval: 1400
        onTriggered: {
            consoleRoot.copiedFlash = false
            consoleRoot.lineCopiedToast = ""
        }
    }

    component FilterChip: Rectangle {
        id: chip
        required property string label
        property int badgeCount: -1
        property bool active: true
        property color activeColor: blaze.accentBright
        property color activeBg: blaze.accentTint
        signal toggled()

        implicitWidth: chipRow.implicitWidth + 14
        implicitHeight: 24
        radius: blaze.themeRadiusSmall
        color: chip.active ? chip.activeBg : (chHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
        border.color: chip.active ? chip.activeColor : blaze.themeBorder
        border.width: 1
        HoverHandler { id: chHov }

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            spacing: 4
            Text {
                text: chip.label
                color: chip.active ? blaze.themeTextPrimary : blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 9
                font.weight: chip.active ? Font.Bold : Font.Normal
            }
            Text {
                visible: chip.badgeCount > 0
                text: String(chip.badgeCount)
                color: chip.active ? chip.activeColor : blaze.themeTextDim
                font.family: blaze.monoFontFamily
                font.pixelSize: 8
                font.weight: Font.Bold
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.toggled()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        // =====================================================================
        // HEADER + SINGLE-ACTION CONTROLS (AUTO-SCROLL, COPY, CLEAR)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: "LIVE CONSOLE"
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
            }

            Text {
                text: consoleRoot.lineCopiedToast.length > 0
                      ? consoleRoot.lineCopiedToast
                      : (consoleRoot.matchedCount + " lines")
                color: consoleRoot.lineCopiedToast.length > 0 ? blaze.themeSuccessFg : blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 9
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            // Auto-scroll toggle
            Rectangle {
                implicitWidth: asLbl.implicitWidth + 10
                implicitHeight: 24
                radius: blaze.themeRadiusSmall
                color: consoleRoot.autoScroll ? blaze.accentTint : blaze.themeBgInput
                border.color: consoleRoot.autoScroll ? blaze.accentBright : blaze.themeBorder
                border.width: 1
                HoverHandler { id: asHov }
                Text {
                    id: asLbl
                    anchors.centerIn: parent
                    text: "Follow"
                    color: consoleRoot.autoScroll ? blaze.accentSoft : blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 8
                    font.weight: Font.Bold
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        consoleRoot.autoScroll = !consoleRoot.autoScroll
                        if (consoleRoot.autoScroll && consoleRoot.logEntries.length > 0) {
                            logList.positionViewAtEnd()
                        }
                    }
                }
                ToolTip.visible: asHov.hovered; ToolTip.delay: 200
                ToolTip.text: consoleRoot.autoScroll ? "Following new log lines" : "Auto-scroll paused"
            }

            // Copy filtered logs
            Rectangle {
                implicitWidth: 26
                implicitHeight: 24
                radius: blaze.themeRadiusSmall
                color: consoleRoot.copiedFlash ? blaze.themeSuccessBg : (cpHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                border.color: consoleRoot.copiedFlash ? blaze.themeSuccessBorder : blaze.themeBorder
                border.width: 1
                HoverHandler { id: cpHov }
                ToolsIcon {
                    anchors.centerIn: parent; width: 13; height: 13; kind: "copy"
                    ink: consoleRoot.copiedFlash ? blaze.themeSuccessFg : blaze.themeTextPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var txt = barTelemetry.formatFilteredText(
                            consoleRoot.selectedSession,
                            consoleRoot.showErrors,
                            consoleRoot.showWarns,
                            consoleRoot.showChat,
                            consoleRoot.showInfo,
                            consoleRoot.modOnly,
                            consoleRoot.searchQuery,
                            consoleRoot.useRegex,
                            blaze.privacyMode
                        )
                        blaze.copyToClipboard(txt)
                        consoleRoot.copiedFlash = true
                        copyFlashTimer.restart()
                    }
                }
                ToolTip.visible: cpHov.hovered; ToolTip.delay: 200
                ToolTip.text: consoleRoot.copiedFlash ? "Copied!" : "Copy filtered logs"
            }

            // Clear view buffer
            Rectangle {
                implicitWidth: 26
                implicitHeight: 24
                radius: blaze.themeRadiusSmall
                color: clrHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
                HoverHandler { id: clrHov }
                ToolsIcon {
                    anchors.centerIn: parent; width: 13; height: 13; kind: "reset"
                    ink: blaze.themeTextPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        consoleRoot.selectedSession = -1
                        barTelemetry.clearConsoleBuffer()
                    }
                }
                ToolTip.visible: clrHov.hovered; ToolTip.delay: 200
                ToolTip.text: "Clear console view"
            }
        }

        // =====================================================================
        // WORLD / SERVER SESSION MARKER TABS
        // =====================================================================
        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            contentWidth: sessionRow.implicitWidth
            contentHeight: 26
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: sessionRow
                height: 26
                spacing: 5

                // "All" session tab
                Rectangle {
                    height: 24
                    width: allSesTxt.implicitWidth + 14
                    anchors.verticalCenter: parent.verticalCenter
                    radius: blaze.themeRadiusSmall
                    color: consoleRoot.selectedSession === -1 ? blaze.accentTint : blaze.themeBgInput
                    border.color: consoleRoot.selectedSession === -1 ? blaze.accentBright : blaze.themeBorder
                    border.width: 1
                    Text {
                        id: allSesTxt
                        anchors.centerIn: parent
                        text: "All"
                        color: consoleRoot.selectedSession === -1 ? blaze.accentSoft : blaze.themeTextSecondary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: consoleRoot.selectedSession = -1
                    }
                }

                Repeater {
                    model: barTelemetry.sessions
                    delegate: Rectangle {
                        id: sesPill
                        required property var modelData
                        readonly property bool isSel: consoleRoot.selectedSession === modelData.index
                        readonly property string displayLabel: {
                            var lbl = String(modelData.label || "Session")
                            if (blaze.privacyMode && modelData.kind === "server") return "Server: [HIDDEN]"
                            return lbl
                        }

                        height: 24
                        width: sesRow.implicitWidth + 14
                        anchors.verticalCenter: parent.verticalCenter
                        radius: blaze.themeRadiusSmall
                        color: isSel ? blaze.accentTint : (sesHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                        border.color: isSel ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                        HoverHandler { id: sesHov }

                        Row {
                            id: sesRow
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: {
                                    if (sesPill.modelData.kind === "server") return "#38BDF8"
                                    if (sesPill.modelData.kind === "world") return "#4ADE80"
                                    return blaze.themeTextMuted
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: sesPill.displayLabel
                                color: sesPill.isSel ? blaze.accentSoft : blaze.themeTextSecondary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                font.weight: sesPill.isSel ? Font.Bold : Font.Normal
                            }
                            Text {
                                visible: sesPill.modelData.errorCount > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(sesPill.modelData.errorCount)
                                color: blaze.themeDangerFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 8
                                font.weight: Font.Bold
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: consoleRoot.selectedSession = sesPill.modelData.index
                        }
                        ToolTip.visible: sesHov.hovered; ToolTip.delay: 200
                        ToolTip.text: sesPill.displayLabel + " (" + sesPill.modelData.lineCount + " lines" +
                                      (sesPill.modelData.errorCount > 0 ? (", " + sesPill.modelData.errorCount + " errors") : "") + ")"
                    }
                }
            }
        }

        // =====================================================================
        // INSTANT FILTER CHIPS (ERROR / WARN / CHAT / MOD / INFO)
        // =====================================================================
        Flow {
            Layout.fillWidth: true
            spacing: 5

            FilterChip {
                label: "Error"
                badgeCount: barTelemetry.errorCount
                active: consoleRoot.showErrors
                activeColor: blaze.themeDangerBorder
                activeBg: blaze.themeDangerBg
                onToggled: consoleRoot.showErrors = !consoleRoot.showErrors
            }
            FilterChip {
                label: "Warn"
                badgeCount: barTelemetry.warnCount
                active: consoleRoot.showWarns
                activeColor: "#EAB308"
                activeBg: "#2E240A"
                onToggled: consoleRoot.showWarns = !consoleRoot.showWarns
            }
            FilterChip {
                label: "Chat"
                badgeCount: barTelemetry.chatCount
                active: consoleRoot.showChat
                activeColor: blaze.themeSuccessBorder
                activeBg: blaze.themeSuccessBg
                onToggled: consoleRoot.showChat = !consoleRoot.showChat
            }
            FilterChip {
                label: "Mod"
                badgeCount: barTelemetry.modCount
                active: consoleRoot.modOnly
                activeColor: "#B57CFF"
                activeBg: "#241638"
                onToggled: consoleRoot.modOnly = !consoleRoot.modOnly
            }
            FilterChip {
                label: "Info"
                active: consoleRoot.showInfo
                activeColor: blaze.themeBorderStrong
                activeBg: blaze.themeBgCardHover
                onToggled: consoleRoot.showInfo = !consoleRoot.showInfo
            }
        }

        // =====================================================================
        // SEARCH BAR + REGEX TOGGLE
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 5

            TextField {
                id: logSearchField
                Layout.fillWidth: true
                implicitHeight: 28
                text: consoleRoot.searchQuery
                onTextChanged: consoleRoot.searchQuery = text
                placeholderText: consoleRoot.useRegex ? "Regex search (e.g. Mixin|NullPointer)..." : "Search logs or mod name..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 10
                leftPadding: 8
                background: Rectangle {
                    color: blaze.themeBgInput
                    radius: blaze.themeRadiusControl
                    border.color: consoleRoot.regexError.length > 0
                                  ? blaze.themeDangerBorder
                                  : (logSearchField.activeFocus ? blaze.accentBright : blaze.themeBorder)
                    border.width: 1
                }
            }

            // Regex mode toggle (.*)
            Rectangle {
                implicitWidth: 30
                implicitHeight: 28
                radius: blaze.themeRadiusControl
                color: consoleRoot.useRegex ? blaze.accentTint : (rxHov.hovered ? blaze.themeBgCardHover : blaze.themeBgInput)
                border.color: consoleRoot.regexError.length > 0
                              ? blaze.themeDangerBorder
                              : (consoleRoot.useRegex ? blaze.accentBright : blaze.themeBorder)
                border.width: 1
                HoverHandler { id: rxHov }
                Text {
                    anchors.centerIn: parent
                    text: ".*"
                    color: consoleRoot.useRegex ? blaze.accentSoft : blaze.themeTextSecondary
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: consoleRoot.useRegex = !consoleRoot.useRegex
                }
                ToolTip.visible: rxHov.hovered; ToolTip.delay: 180
                ToolTip.text: consoleRoot.regexError.length > 0
                              ? ("Regex error: " + consoleRoot.regexError)
                              : (consoleRoot.useRegex ? "Regex search ON" : "Enable regex search")
            }
        }

        // =====================================================================
        // VIRTUALIZED LIVE LOG STREAM
        // =====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
                clip: true

                ListView {
                    id: logList
                    anchors.fill: parent
                    anchors.margins: 6
                    clip: true
                    spacing: 3
                    boundsBehavior: Flickable.StopAtBounds
                    model: consoleRoot.logEntries
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    onMovementStarted: {
                        if (!atYEnd) consoleRoot.autoScroll = false
                    }

                    delegate: Rectangle {
                        id: logRow
                        required property var modelData
                        width: logList.width - (logList.ScrollBar.vertical.visible ? 10 : 0)
                        height: rowInner.implicitHeight + 6
                        radius: 3
                        color: {
                            if (rowHov.hovered) return blaze.themeBgCardHover
                            if (modelData.level === "error") return Qt.alpha("#EF4444", 0.12)
                            if (modelData.level === "warn")  return Qt.alpha("#EAB308", 0.08)
                            if (modelData.level === "chat")  return Qt.alpha("#22C55E", 0.08)
                            return "transparent"
                        }

                        HoverHandler { id: rowHov }

                        // Left level color bar
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 2
                            color: {
                                if (logRow.modelData.level === "error") return "#EF4444"
                                if (logRow.modelData.level === "warn")  return "#EAB308"
                                if (logRow.modelData.level === "chat")  return "#4ADE80"
                                return "transparent"
                            }
                        }

                        ColumnLayout {
                            id: rowInner
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 6
                            anchors.rightMargin: 4
                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Text {
                                    text: logRow.modelData.time || ""
                                    color: blaze.themeTextDim
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 8
                                }

                                Rectangle {
                                    visible: Boolean(logRow.modelData.modTag && logRow.modelData.modTag.length > 0)
                                    implicitWidth: mTagTxt.implicitWidth + 6
                                    implicitHeight: 13
                                    radius: 2
                                    color: "#241638"
                                    border.color: "#7E4FD4"
                                    border.width: 1
                                    Text {
                                        id: mTagTxt
                                        anchors.centerIn: parent
                                        text: logRow.modelData.modTag || ""
                                        color: "#D4A8FF"
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 7
                                        font.weight: Font.Bold
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: logRow.modelData.text || ""
                                color: {
                                    if (logRow.modelData.level === "error") return "#FCA5A5"
                                    if (logRow.modelData.level === "warn")  return "#FDE047"
                                    if (logRow.modelData.level === "chat")  return "#86EFAC"
                                    return blaze.themeTextSecondary
                                }
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 9
                                wrapMode: Text.WrapAnywhere
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                blaze.copyToClipboard("[" + logRow.modelData.time + "] " + logRow.modelData.text)
                                consoleRoot.lineCopiedToast = "Line copied!"
                                copyFlashTimer.restart()
                            }
                        }
                    }
                }

                Text {
                    visible: consoleRoot.logEntries.length === 0
                    anchors.centerIn: parent
                    width: parent.width - 24
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: barTelemetry.totalLineCount === 0
                          ? "Waiting for latest.log output from the active instance..."
                          : "No log lines match your active filters."
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                }
            }
        }
    }
}
