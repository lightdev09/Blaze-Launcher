import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: blaze.themeBgPage

    property string filterQuery: ""

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: blaze.themeFrameWidth4
        radius: blaze.themeRadiusCard
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Game & Launcher Console"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: "Live stdout/stderr diagnostics from Blaze Launcher and active Minecraft JVM sessions."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                }
            }

            TextField {
                id: logFilter
                Layout.preferredWidth: 240
                implicitHeight: 38
                placeholderText: "Filter log lines..."
                placeholderTextColor: blaze.themeTextDim
                color: blaze.themeTextPrimary
                font.family: blaze.monoFontFamily
                font.pixelSize: 12
                leftPadding: 12
                onTextChanged: root.filterQuery = text
                background: Rectangle {
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput
                        border.color: logFilter.activeFocus ? blaze.accentBright : blaze.themeBorder
                        border.width: 1
                    }
                }
            }

            TactileButton {
                text: "Copy All"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 38
                onClicked: blaze.copyToClipboard(blaze.logs.join("\n"))
            }

            TactileButton {
                text: "Clear"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 38
                onClicked: blaze.clearLogs()
            }

            TactileButton {
                visible: blaze.isRunning
                text: "Kill Process"
                variant: "danger"
                fontSize: 11
                implicitHeight: 38
                onClicked: blaze.stopOrCancel()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: "#090B0F"
                border.color: blaze.themeBorderSubtle
                border.width: 1
            }

            ListView {
                id: logList
                anchors.fill: parent
                anchors.margins: 14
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
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                    color: {
                        if (modelData.indexOf("[ERROR]") >= 0 || modelData.indexOf("Exception") >= 0 || modelData.indexOf("FATAL") >= 0)
                            return "#FF6E7A"
                        if (modelData.indexOf("[WARN]") >= 0 || modelData.indexOf("WARN") >= 0)
                            return "#FFCA63"
                        if (modelData.indexOf("[BLAZE]") >= 0)
                            return blaze.accentSoft
                        return "#C8CEDE"
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }
        }
    }
}
