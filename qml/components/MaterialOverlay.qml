import QtQuick
import QtQuick.Window

Window {
    id: overlay
    title: "Blaze Materials"
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    property var game: ({})
    readonly property var rows: scratchpad.pins.filter(p => p.instance === game.instance)
    readonly property int limit: Math.min(blaze.pinLimit, body.capacity((game.width || 0) - 32, (game.height || 0) - 56))
    readonly property int pages: Math.ceil(rows.length / limit)
    property int page: 0
    readonly property string instance: game.instance || ""
    visible: !!instance && rows.length > 0 && game.width >= 240 && game.height >= 140 && !blaze.blazeBarVisible
    width: Math.min(body.implicitWidth, Math.max(1, (game.width || 0) - 32))
    height: body.implicitHeight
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

    function resetPages() {
        page = 0
        if (rotation.running) rotation.restart()
    }
    onInstanceChanged: resetPages()
    onLimitChanged: resetPages()
    Connections {
        target: scratchpad
        function onPinsChanged() { overlay.resetPages() }
    }
    Connections {
        target: blaze
        function onPinDisplayChanged() { overlay.resetPages() }
    }
    Timer {
        id: rotation
        interval: blaze.pinSeconds * 1000
        running: overlay.visible && overlay.pages > 1
        repeat: true
        onTriggered: overlay.page = (overlay.page + 1) % overlay.pages
    }

    PinnedMaterials {
        id: body
        width: overlay.width
        styleName: blaze.pinLayout
        items: overlay.rows.slice(overlay.page * overlay.limit, (overlay.page + 1) * overlay.limit)
    }
}
