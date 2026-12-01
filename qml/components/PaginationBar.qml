import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: bar
    property int currentPage: 1
    property int totalPages: 1
    property int totalHits: 0
    property int pageSize: 20
    property bool busy: false

    signal pageRequested(int page)

    implicitHeight: 44
    color: blaze.themeBgFrame
    radius: blaze.themeRadiusCard

    function buildPageTokens(cur, tot) {
        if (tot <= 1) return [1]
        var out = []
        if (tot <= 7) {
            for (var i = 1; i <= tot; ++i) out.push(i)
            return out
        }
        out.push(1)
        var start = Math.max(2, cur - 1)
        var end = Math.min(tot - 1, cur + 1)
        if (cur <= 3) {
            start = 2
            end = 4
        } else if (cur >= tot - 2) {
            start = tot - 3
            end = tot - 1
        }
        if (start > 2) out.push(-1)
        for (var p = start; p <= end; ++p) out.push(p)
        if (end < tot - 1) out.push(-2)
        out.push(tot)
        return out
    }

    readonly property var pageTokens: buildPageTokens(currentPage, totalPages)
    readonly property int rangeStart: totalHits > 0 ? ((currentPage - 1) * pageSize + 1) : 0
    readonly property int rangeEnd: Math.min(totalHits, currentPage * pageSize)

    Rectangle {
        anchors.fill: parent
        anchors.margins: blaze.themeFrameWidth
        radius: blaze.themeRadiusCard
        color: blaze.themeBgCard
        border.color: blaze.themeBorder
        border.width: 1
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 10
        spacing: 8

        // Left: Result count & busy spinner
        RowLayout {
            spacing: 8

            BlazeSpinner {
                visible: bar.busy
                size: 20
                running: bar.busy
            }

            Text {
                text: bar.totalHits > 0
                      ? ("Showing " + bar.rangeStart + "-" + bar.rangeEnd + " of " + bar.totalHits.toLocaleString() +
                         "  |  Page " + bar.currentPage + " / " + bar.totalPages)
                      : (bar.busy ? "Loading page..." : "Page 1 / 1")
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        Item { Layout.fillWidth: true }

        // Right: Prev + Page Number Buttons + Next
        RowLayout {
            visible: bar.totalPages > 1
            spacing: 4

            // Prev button
            Rectangle {
                implicitWidth: 68
                implicitHeight: 30
                color: blaze.themeBgFrame
                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                opacity: (bar.currentPage > 1 && !bar.busy) ? 1.0 : 0.45

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                    color: (prevMouse.containsMouse && bar.currentPage > 1 && !bar.busy) ? blaze.themeButtonGhostHover : blaze.themeButtonGhostBg
                    border.color: (prevMouse.containsMouse && bar.currentPage > 1 && !bar.busy) ? blaze.themeBorderStrong : blaze.themeBorder
                    border.width: 1
                }

                Text {
                    anchors.centerIn: parent
                    text: "< Prev"
                    color: blaze.themeButtonGhostFg
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                }

                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: bar.currentPage > 1 && !bar.busy
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: bar.pageRequested(bar.currentPage - 1)
                }
            }

            Repeater {
                model: bar.pageTokens
                delegate: Item {
                    readonly property bool isEllipsis: modelData < 0
                    readonly property bool isActive: !isEllipsis && modelData === bar.currentPage
                    implicitWidth: isEllipsis ? 24 : Math.max(32, pgLbl.implicitWidth + 16)
                    implicitHeight: 30

                    Text {
                        visible: isEllipsis
                        anchors.centerIn: parent
                        text: "..."
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        visible: !isEllipsis
                        anchors.fill: parent
                        color: blaze.themeBgFrame
                        radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                            color: isActive
                                   ? (blaze.isModernTheme ? blaze.accentColor : blaze.accentTint)
                                   : (pgMouse.containsMouse && !bar.busy ? blaze.themeButtonGhostHover : blaze.themeBgCardAlt)
                            border.width: (blaze.isModernTheme && isActive) ? 0 : 1
                            border.color: isActive
                                          ? blaze.accentBright
                                          : (pgMouse.containsMouse && !bar.busy ? blaze.themeBorderStrong : blaze.themeBorder)

                            Rectangle {
                                visible: isActive && blaze.isVolcanicTheme
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 2
                                color: blaze.accentBright
                            }
                        }

                        Text {
                            id: pgLbl
                            anchors.centerIn: parent
                            text: isEllipsis ? "" : String(modelData)
                            color: isActive
                                   ? (blaze.isModernTheme ? "#FFFFFF" : blaze.accentSoft)
                                   : (pgMouse.containsMouse ? blaze.themeTextPrimary : blaze.themeTextSecondary)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: isActive ? Font.Bold : Font.Medium
                        }

                        MouseArea {
                            id: pgMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !isEllipsis && !isActive && !bar.busy
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: bar.pageRequested(modelData)
                        }
                    }
                }
            }

            // Next button
            Rectangle {
                implicitWidth: 68
                implicitHeight: 30
                color: blaze.themeBgFrame
                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                opacity: (bar.currentPage < bar.totalPages && !bar.busy) ? 1.0 : 0.45

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                    color: (nextMouse.containsMouse && bar.currentPage < bar.totalPages && !bar.busy) ? blaze.themeButtonGhostHover : blaze.themeButtonGhostBg
                    border.color: (nextMouse.containsMouse && bar.currentPage < bar.totalPages && !bar.busy) ? blaze.themeBorderStrong : blaze.themeBorder
                    border.width: 1
                }

                Text {
                    anchors.centerIn: parent
                    text: "Next >"
                    color: blaze.themeButtonGhostFg
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 10
                }

                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: bar.currentPage < bar.totalPages && !bar.busy
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: bar.pageRequested(bar.currentPage + 1)
                }
            }
        }
    }
}
