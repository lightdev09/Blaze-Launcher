import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: "#121317"

    property string filterQuery: ""

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Game & Launcher Console"
                    color: "#F4F5F8"
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }
                Text {
                    text: "Live stdout/stderr diagnostics from Blaze Launcher and active Minecraft JVM sessions."
                    color: "#939AAC"
                    font.pixelSize: 13
                }
            }

            TextField {
                id: logFilter
                Layout.preferredWidth: 230
                implicitHeight: 36
                placeholderText: "Filter log lines..."
                placeholderTextColor: "#666D80"
                color: "#F4F5F8"
                font.family: "Consolas"
                font.pixelSize: 12
                leftPadding: 12
                onTextChanged: root.filterQuery = text
                background: Rectangle {
                    radius: 8
                    color: "#161820"
                    border.color: logFilter.activeFocus ? "#FF8A24" : "#272B38"
                    border.width: 1
                }
            }

            TactileButton {
                text: "Copy All"
                variant: "ghost"
                implicitHeight: 36
                onClicked: blaze.copyToClipboard(blaze.logs.join("\n"))
            }

            TactileButton {
                text: "Clear"
                variant: "ghost"
                implicitHeight: 36
                onClicked: blaze.clearLogs()
            }

            TactileButton {
                visible: blaze.isRunning
                text: "Kill Process"
                variant: "danger"
                implicitHeight: 36
                onClicked: blaze.stopOrCancel()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 12
            color: "#0B0C10"
            border.color: "#232734"
            border.width: 1

            ListView {
                id: logList
                anchors.fill: parent
                anchors.margins: 12
                clip: true
                spacing: 3
                model: {
                    var q = root.filterQuery.trim().toLowerCase()
                    if (q.length === 0) return blaze.logs
                    var out = []
                    for (var i = 0; i < blaze.logs.length; ++i) {
                        if (blaze.logs[i].toLowerCase().indexOf(q) >= 0) out.push(blaze.logs[i])
                    }
                    return out
                }
                onCountChanged: if (count > 0) positionViewAtEnd()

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
                            return "#FFA652"
                        return "#C8CEDE"
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }
        }
    }
}
