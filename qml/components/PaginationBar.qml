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
    color: "#050608"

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
        anchors.margins: 2
        color: "#151822"
        border.color: "#272C3D"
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
                color: "#9AA2B5"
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
                color: "#050608"
                opacity: (bar.currentPage > 1 && !bar.busy) ? 1.0 : 0.45

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: (prevMouse.containsMouse && bar.currentPage > 1 && !bar.busy) ? "#222838" : "#181C27"
                    border.color: (prevMouse.containsMouse && bar.currentPage > 1 && !bar.busy) ? "#454F6B" : "#2D3448"
                    border.width: 1
                }

                Text {
                    anchors.centerIn: parent
                    text: "< Prev"
                    color: "#DCE2F0"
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
                        color: "#7C849A"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        visible: !isEllipsis
                        anchors.fill: parent
                        color: "#050608"

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: isActive
                                   ? blaze.accentTint
                                   : (pgMouse.containsMouse && !bar.busy ? "#222838" : "#151822")
                            border.width: 1
                            border.color: isActive
                                          ? blaze.accentBright
                                          : (pgMouse.containsMouse && !bar.busy ? "#454F6B" : "#2A3042")

                            Rectangle {
                                visible: isActive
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
                            color: isActive ? "#FFB067" : (pgMouse.containsMouse ? "#FFFFFF" : "#C6CEE0")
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
                color: "#050608"
                opacity: (bar.currentPage < bar.totalPages && !bar.busy) ? 1.0 : 0.45

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: (nextMouse.containsMouse && bar.currentPage < bar.totalPages && !bar.busy) ? "#222838" : "#181C27"
                    border.color: (nextMouse.containsMouse && bar.currentPage < bar.totalPages && !bar.busy) ? "#454F6B" : "#2D3448"
                    border.width: 1
                }

                Text {
                    anchors.centerIn: parent
                    text: "Next >"
                    color: "#DCE2F0"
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
