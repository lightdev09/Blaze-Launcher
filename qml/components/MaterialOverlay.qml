import QtQuick
import QtQuick.Window

Window {
    id: overlay
    title: "Blaze Materials"
    readonly property Window barWindow: blaze.blazeBarWindow
    readonly property bool editing: blaze.blazeBarVisible
    transientParent: editing ? barWindow : null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowDoesNotAcceptFocus | (editing ? 0 : Qt.WindowTransparentForInput)
    color: "transparent"
    property var game: ({})
    readonly property var rows: scratchpad.pins.filter(p => p.instance === game.instance)
    readonly property int availableWidth: editing && barWindow && barWindow.screen
        ? Math.min(game.width || 0, barWindow.screen.width - blaze.blazeBarWidth)
        : game.width || 0
    readonly property int limit: Math.min(blaze.pinLimit, body.capacity(availableWidth - 16, (game.height || 0) - 16))
    readonly property int pages: Math.ceil(rows.length / limit)
    property int page: 0
    readonly property string instance: game.instance || ""
    visible: !!instance && rows.length > 0 && game.width >= 240 && game.height >= 140
    width: Math.min(body.implicitWidth, Math.max(1, availableWidth - 16))
    height: body.implicitHeight

    // Position is relative to the space left after the current page fits.
    // This also anchors short last pages to the same edge or center.
    readonly property int leftEdge: (game.x || 0) + 8
    readonly property int topEdge: (game.y || 0) + 8
    readonly property int travelX: Math.max(0, (game.width || 0) - width - 16)
    readonly property int travelY: Math.max(0, (game.height || 0) - height - 16)
    readonly property int savedX: leftEdge + Math.round(blaze.pinX * travelX)
    readonly property int savedY: topEdge + Math.round(blaze.pinY * travelY)
    // Park covered pins beside the drawer so they're reachable without
    // obscuring controls. Dragging always uses the full game rectangle.
    readonly property bool covered: editing && savedX < blaze.blazeBarX + blaze.blazeBarWidth
                                     && savedX + width > blaze.blazeBarX
    readonly property int besideBar: blaze.blazeBarEdge === "left"
        ? blaze.blazeBarX + blaze.blazeBarWidth + 8 : blaze.blazeBarX - width - 8
    x: grip.dragging ? grip.dragX : covered ? besideBar : savedX
    y: grip.dragging ? grip.dragY : savedY

    Binding {
        target: overlay.barWindow
        property: "opacity"
        value: 0.15
        when: !!overlay.barWindow && grip.dragging
    }

    Timer {
        interval: 200
        repeat: true
        triggeredOnStart: true
        running: scratchpad.pins.length > 0 && blaze.isRunning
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
    onEditingChanged: if (editing) resetPages()
    onInstanceChanged: resetPages()
    onLimitChanged: resetPages()
    Connections {
        target: scratchpad
        function onPinsChanged() { overlay.resetPages() }
    }
    Connections {
        target: blaze
        function onPinDisplayChanged() { overlay.resetPages() }
        function onBlazeBarChanged() {
            if (overlay.editing && overlay.visible) Qt.callLater(overlay.raise)
        }
    }
    Timer {
        id: rotation
        interval: blaze.pinSeconds * 1000
        running: overlay.visible && overlay.pages > 1 && !overlay.editing
        repeat: true
        onTriggered: overlay.page = (overlay.page + 1) % overlay.pages
    }

    PinnedMaterials {
        id: body
        width: overlay.width
        styleName: blaze.pinLayout
        onLeft: grip.dragging ? grip.dragX < overlay.leftEdge + overlay.travelX / 2 : blaze.pinX < 0.5
        items: overlay.rows.slice(overlay.page * overlay.limit, (overlay.page + 1) * overlay.limit)
    }

    MouseArea {
        id: grip
        anchors.fill: parent
        enabled: overlay.editing
        hoverEnabled: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point offset
        property bool dragging: false
        property int dragX
        property int dragY

        onPressed: mouse => { offset = Qt.point(mouse.x, mouse.y) }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (!dragging && Math.abs(mouse.x - offset.x) + Math.abs(mouse.y - offset.y) < 3) return
            const cursor = mapToGlobal(mouse.x, mouse.y)
            dragX = Math.round(Math.max(overlay.leftEdge, Math.min(overlay.leftEdge + overlay.travelX, cursor.x - offset.x)))
            dragY = Math.round(Math.max(overlay.topEdge, Math.min(overlay.topEdge + overlay.travelY, cursor.y - offset.y)))
            dragging = true
        }
        onReleased: {
            if (!dragging) return
            blaze.setPinPosition(overlay.travelX ? (dragX - overlay.leftEdge) / overlay.travelX : blaze.pinX,
                                 overlay.travelY ? (dragY - overlay.topEdge) / overlay.travelY : blaze.pinY)
            dragging = false
        }
        onCanceled: dragging = false
        onEnabledChanged: if (!enabled) dragging = false
    }
}
