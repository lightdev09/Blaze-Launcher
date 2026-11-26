import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: "#0C0C12"

    property string filterQuery: ""

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Game & Launcher Console"
                    color: "#F4F4FA"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 16
                }
                Text {
                    text: "Live stdout/stderr stream from Blaze Launcher and running Minecraft JVM instances."
                    color: "#8A8AA6"
                    font.family: "Segoe UI"
                    font.pixelSize: 12
                }
            }

            TextField {
                id: logFilter
                Layout.preferredWidth: 220
                implicitHeight: 34
                placeholderText: "Filter log lines..."
                placeholderTextColor: "#65657E"
                color: "#F2F2FA"
                font.family: "Consolas"
                font.pixelSize: 12
                leftPadding: 10
                onTextChanged: root.filterQuery = text
                background: Rectangle {
                    radius: 2
                    color: "#12121C"
                    border.color: logFilter.activeFocus ? "#7857FF" : "#28283C"
                    border.width: 1
                }
            }

            TactileButton {
                text: "Copy All"
                variant: "ghost"
                implicitHeight: 34
                onClicked: blaze.copyToClipboard(blaze.logs.join("\n"))
            }

            TactileButton {
                text: "Clear"
                variant: "ghost"
                implicitHeight: 34
                onClicked: blaze.clearLogs()
            }

            TactileButton {
                visible: blaze.isRunning
                text: "Kill Process"
                variant: "danger"
                implicitHeight: 34
                onClicked: blaze.stopOrCancel()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 2
            color: "#08080D"
            border.color: "#232336"
            border.width: 1

            ListView {
                id: logList
                anchors.fill: parent
                anchors.margins: 10
                clip: true
                spacing: 2
                model: {
                    var q = root.filterQuery.trim().toLowerCase()
                    if (q.length === 0) return blaze.logs
                    var out = []
                    for (var i = 0; i < blaze.logs.length; ++i) {
                        if (blaze.logs[i].toLowerCase().indexOf(q) >= 0) out.push(blaze.logs[i])
                    }
                    return out
                }

                onCountChanged: {
                    if (count > 0) positionViewAtEnd()
                }

                delegate: Text {
                    width: logList.width
                    text: modelData
                    font.family: "Consolas"
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                    color: {
                        if (modelData.indexOf("[ERROR]") >= 0 || modelData.indexOf("Exception") >= 0 || modelData.indexOf("FATAL") >= 0)
                            return "#FF6E7A"
                        if (modelData.indexOf("[WARN]") >= 0 || modelData.indexOf("WARN") >= 0)
                            return "#FFCA63"
                        if (modelData.indexOf("[BLAZE]") >= 0)
                            return "#A591FF"
                        return "#C6C6DC"
                    }
                }

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                }
            }
        }
    }
}
