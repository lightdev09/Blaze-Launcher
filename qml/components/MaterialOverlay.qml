import QtQuick
import QtQuick.Layouts
import QtQuick.Window

Window {
    id: overlay
    title: "Blaze Materials"
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    property var game: ({})
    readonly property var rows: scratchpad.pins.filter(p => p.instance === game.instance)
    readonly property int limit: Math.max(1, Math.floor(((game.height || 0) - 96) / 30))
    visible: !!game.instance && rows.length > 0 && game.width >= 240 && game.height >= 140 && !blaze.blazeBarVisible
    width: Math.max(200, Math.min(286, (game.width || 0) - 32))
    height: body.implicitHeight + 20
    x: (game.x || 0) + (game.width || 0) - width - 16
    y: (game.y || 0) + 28

    Timer {
        interval: 200
        repeat: true
        triggeredOnStart: true
        running: scratchpad.pins.length > 0 && blaze.isRunning && !blaze.blazeBarVisible
        onRunningChanged: if (!running) overlay.game = ({})
        onTriggered: {
            var next = blaze.materialOverlayTarget()
            var old = overlay.game
            if (next.instance !== old.instance || next.x !== old.x || next.y !== old.y ||
                next.width !== old.width || next.height !== old.height) overlay.game = next
        }
    }
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(blaze.themeBgWindow, .86)
        border.color: blaze.themeBorderStrong
        radius: blaze.themeRadiusCard
        Rectangle { width: 3; height: parent.height; color: blaze.accentColor }
        Column {
            id: body
            anchors.fill: parent
            anchors.margins: 10
            Text {
                height: 21
                leftPadding: 4
                font.family: blaze.pixelFontFamily
                font.pixelSize: 11
                color: blaze.accentBright
                text: "MATERIALS" + (overlay.rows.length > overlay.limit ? "  +" + (overlay.rows.length - overlay.limit) : "")
            }
            Repeater {
                model: overlay.rows.slice(0, overlay.limit)
                RowLayout {
                    required property var modelData
                    width: body.width
                    height: 30
                    spacing: 8
                    Image {
                        source: modelData.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        asynchronous: true
                        smooth: false
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        text: modelData.displayName
                        textFormat: Text.PlainText
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 13
                        elide: Text.ElideRight
                        color: blaze.themeTextPrimary
                    }
                    Text {
                        text: "×" + modelData.count
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 13
                        font.bold: true
                        color: blaze.accentSoft
                    }
                }
            }
        }
    }
}
