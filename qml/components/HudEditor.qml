import QtQuick

FocusScope {
    id: editor
    required property bool inGame
    signal finished()
    focus: true
    Component.onCompleted: forceActiveFocus()

    // Edit a draft. Closing the bar, losing focus or cancelling discards it.
    property real draftX: blaze.pinX
    property real draftY: blaze.pinY
    readonly property int travelX: Math.max(0, width - preview.width - 16)
    readonly property int travelY: Math.max(0, height - preview.height - 16)
    readonly property var pins: scratchpad.pins.filter(p => p.instance === blaze.selectedId)
    readonly property var samples: ["stone", "bricks", "oak_log", "glass"].map((name, i) => ({
        displayName: ["Stone", "Bricks", "Oak Log", "Glass"][i],
        count: [64, 123, 21, 48][i],
        icon: blaze.selectedVersion && blaze.selectedVersion !== "-"
              ? "image://materialunit/block/" + encodeURIComponent(blaze.selectedVersion) + "/" + name : ""
    }))

    function position(pixels, travel, previous, snap) {
        if (travel <= 0) return previous
        if (snap && Math.abs(pixels - travel / 2) <= 5) return 0.5
        return Math.max(0, Math.min(1, pixels / travel))
    }
    function save() {
        blaze.setPinPosition(draftX, draftY)
        finished()
    }

    Keys.onPressed: event => {
        const step = event.modifiers & Qt.ShiftModifier ? 10 : 1
        event.accepted = true
        switch (event.key) {
        case Qt.Key_Left:
        case Qt.Key_Right:
            draftX = position(draftX * travelX + (event.key === Qt.Key_Left ? -step : step), travelX, draftX, false)
            break
        case Qt.Key_Up:
        case Qt.Key_Down:
            draftY = position(draftY * travelY + (event.key === Qt.Key_Up ? -step : step), travelY, draftY, false)
            break
        case Qt.Key_Return:
        case Qt.Key_Enter: save(); break
        case Qt.Key_Escape: finished(); break
        default: event.accepted = false
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(blaze.themeBgWindow, editor.inGame ? .22 : 1)
        Repeater {
            model: Math.floor(editor.width / 128) * 2 + 1
            Rectangle {
                required property int index
                x: Math.round(editor.width / 2) + (index - Math.floor(editor.width / 128)) * 64
                width: 1
                height: editor.height
                color: index !== Math.floor(editor.width / 128) ? Qt.alpha(blaze.themeTextPrimary, .07)
                       : Qt.alpha(blaze.accentBright, editor.draftX === .5 ? .95 : .32)
            }
        }
        Repeater {
            model: Math.floor(editor.height / 128) * 2 + 1
            Rectangle {
                required property int index
                y: Math.round(editor.height / 2) + (index - Math.floor(editor.height / 128)) * 64
                height: 1
                width: editor.width
                color: index !== Math.floor(editor.height / 128) ? Qt.alpha(blaze.themeTextPrimary, .07)
                       : Qt.alpha(blaze.accentBright, editor.draftY === .5 ? .95 : .32)
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            color: "transparent"
            border.color: Qt.alpha(blaze.themeTextPrimary, .25)
        }
    }

    PinnedMaterials {
        id: preview
        objectName: "hudPreview"
        x: 8 + Math.round(editor.travelX * editor.draftX)
        y: 8 + Math.round(editor.travelY * editor.draftY)
        width: Math.min(implicitWidth, Math.max(1, editor.width - 16))
        height: implicitHeight
        styleName: blaze.pinLayout
        onLeft: editor.draftX < .5
        items: (editor.pins.length ? editor.pins : editor.samples).slice(0,
               Math.min(blaze.pinLimit, capacity(editor.width - 16, editor.height - 16)))

        Rectangle {
            anchors.fill: parent
            anchors.margins: -4
            color: "transparent"
            radius: blaze.themeRadiusControl
            border.width: 2
            border.color: blaze.accentBright
        }
        MouseArea {
            id: grip
            anchors.fill: parent
            anchors.margins: -4
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property point offset
            onPressed: mouse => {
                editor.forceActiveFocus()
                offset = mapToItem(preview, mouse.x, mouse.y)
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                const p = mapToItem(editor, mouse.x, mouse.y)
                const snap = !(mouse.modifiers & Qt.ShiftModifier)
                editor.draftX = editor.position(p.x - offset.x - 8, editor.travelX, editor.draftX, snap)
                editor.draftY = editor.position(p.y - offset.y - 8, editor.travelY, editor.draftY, snap)
            }
        }
    }

    // Keep the controls out of the drag path, including the four corners.
    Rectangle {
        id: tools
        visible: !grip.pressed
        readonly property bool above: preview.y > editor.height - preview.y - preview.height
        readonly property bool beside: Math.max(preview.y, editor.height - preview.y - preview.height) < 66
        readonly property bool stackButtons: beside && Math.max(preview.x, editor.width - preview.x - preview.width) < 204
        width: actions.width + 16
        height: actions.height + 16
        x: beside ? (editor.draftX < .5 ? editor.width - width - 8 : 8) : Math.round((editor.width - width) / 2)
        y: above ? 8 : editor.height - height - 8
        color: blaze.themeBgCard
        radius: blaze.themeRadiusCard
        border.color: blaze.themeBorderStrong
        Grid {
            id: actions
            columns: tools.stackButtons ? 1 : 3
            anchors.centerIn: parent
            spacing: 8
            Column {
                visible: !tools.beside && editor.width >= 560
                width: 300
                spacing: 2
                Text {
                    text: (editor.inGame ? "Custom HUD" : "HUD preview") + (editor.pins.length ? "" : "  ·  Sample items")
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                    color: blaze.accentSoft
                }
                Text {
                    text: "Drag or use arrows to move. Hold Shift to skip snap."
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    color: blaze.themeTextSecondary
                }
            }
            TactileButton {
                objectName: "cancelHud"
                text: "Cancel"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 34
                onClicked: editor.finished()
            }
            TactileButton {
                objectName: "saveHud"
                text: "Save"
                fontSize: 10
                implicitHeight: 34
                onClicked: editor.save()
            }
        }
    }
}
