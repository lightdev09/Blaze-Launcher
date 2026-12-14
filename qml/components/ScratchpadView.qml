import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "MaterialList.js" as Materials

Item {
    id: pad
    clip: true
    property bool opened: false
    property string page: "library"
    property string scopeKey: ""
    property string scopeLabel: ""
    property string detectedKey: ""
    property var targets: []
    property var entries: []
    property var list: null
    property var checkedRows: []
    property int completed: 0
    property string status: ""
    property bool confirming: false

    function flash(text) {
        status = text
        clearStatus.restart()
    }
    function library() {
        var items = []
        scratchpad.lists(scopeKey).forEach(function(sheet) {
            var checked = sheet.rows.filter(function(row) { return row.checked }).length
            items.push({kind:"list", title:sheet.title, detail:checked + " / " + sheet.rows.length, sheet:sheet})
        })
        scratchpad.notes(scopeKey).forEach(function(note) {
            items.push({kind:"note", title:note.title, id:note.id})
        })
        entries = items
    }
    function back() {
        if (page === "note" && !noteEditor.flush()) return
        actions.close()
        page = "library"
        status = ""
        list = null
        library()
    }
    function changeScope(target) {
        scopeKey = target.key
        scopeLabel = target.label
        back()
    }
    function refresh() {
        if (!noteEditor.flush()) return
        targets = blaze.scratchpadTargets(true)
        var detected = targets.find(function(t) { return t.active }) || targets[0]
        var previous = targets.find(function(t) { return t.key === pad.scopeKey })
        var target = detectedKey === detected.key && previous ? previous : detected
        detectedKey = detected.key
        if (target.key !== scopeKey || page === "scopes") changeScope(target)
        else if (page === "library") library()
    }
    function openNote(id) {
        status = ""
        if (noteEditor.begin(scopeKey, id)) page = "note"
    }
    function openList(sheet) {
        status = ""
        list = sheet
        checkedRows = sheet.rows.map(function(row) { return row.checked })
        completed = checkedRows.filter(function(value) { return value }).length
        page = "list"
        checklist.positionViewAtBeginning()
    }
    function toggle(index) {
        var next = !checkedRows[index]
        if (!scratchpad.checkItem(scopeKey, list.id, index, next)) {
            flash("Could not save checkbox")
            return
        }
        var changes = checkedRows.slice()
        changes[index] = next
        checkedRows = changes
        completed += next ? 1 : -1
    }
    function copyList() {
        var text = list.rows.map(function(row, index) {
            return (pad.checkedRows[index] ? "[x] " : "[ ] ") + Materials.line(row, pad.list.unit)
        }).join("\n")
        blaze.copyToClipboard(text)
        flash("List copied")
        actions.close()
    }
    function removeCurrent() {
        if (!confirming) { confirming = true; return }
        actions.close()
        if (page === "list") {
            if (!scratchpad.removeList(scopeKey, list.id)) { flash("Could not delete this list"); return }
        } else if (!noteEditor.discard()) return
        back()
    }

    onOpenedChanged: {
        if (opened) refresh()
        else { actions.close(); noteEditor.flush() }
    }
    Component.onCompleted: if (opened && !scopeKey) refresh()
    Connections {
        target: Qt.application
        function onAboutToQuit() { noteEditor.flush() }
    }
    Connections {
        target: scratchpad
        function onListsChanged(key, id) {
            if (key !== pad.scopeKey) return
            if (pad.page === "library") pad.library()
            else if (pad.page === "list" && pad.list.id === id) {
                var sheet = scratchpad.lists(key).find(function(s) { return s.id === id })
                if (sheet) pad.openList(sheet)
            }
        }
    }
    Timer { id: clearStatus; interval: 2200; onTriggered: pad.status = "" }

    component LabelText: Text {
        color: blaze.themeTextPrimary
        font.family: blaze.uiFontFamily
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component IconAction: TactileButton {
        required property string glyph
        required property string hint
        text: ""
        iconKind: glyph
        variant: "ghost"
        implicitWidth: 32
        implicitHeight: 32
        Layout.minimumWidth: implicitWidth
        Accessible.role: Accessible.Button
        Accessible.name: hint
        Accessible.onPressAction: clicked()
        activeFocusOnTab: true
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        ToolTip.visible: isHovered || activeFocus
        ToolTip.delay: 380
        ToolTip.text: hint
    }
    component PadFrame: Rectangle {
        property bool highlighted: false
        property bool selected: false
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusControl
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            color: parent.highlighted ? blaze.themeBgCardHover : Qt.alpha(blaze.themeBgCardAlt, .92)
            border.color: parent.highlighted ? blaze.accentBright : blaze.themeBorderSubtle
            radius: blaze.themeRadiusSmall
            Rectangle {
                visible: blaze.isVolcanicTheme && !parent.parent.selected
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: blaze.themeBorderStrong
            }
            Rectangle {
                visible: parent.parent.selected
                width: 3
                height: parent.height
                color: blaze.accentBright
            }
        }
    }
    component LibraryButton: Button {
        id: card
        property string glyph: ""
        property string detail: ""
        implicitHeight: 48
        padding: 12
        clip: true
        background: PadFrame {
            highlighted: card.hovered || card.visualFocus
            selected: card.glyph === "list"
        }
        contentItem: RowLayout {
            spacing: 10
            MaterialIcon { visible: !!card.glyph; kind: card.glyph; ink: card.glyph === "list" ? blaze.accentSoft : blaze.themeTextMuted }
            LabelText {
                id: titleText
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                text: card.text
            }
            LabelText { visible: !!text; text: card.detail; color: blaze.themeTextMuted; font.pixelSize: 12 }
            MaterialIcon { kind: "next"; ink: blaze.themeTextMuted; implicitWidth: 14; implicitHeight: 14 }
        }
        ToolTip.visible: hovered && titleText.truncated
        ToolTip.text: text
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            IconAction {
                visible: pad.page !== "library"
                glyph: "arrow_left"
                hint: "Back to Scratchpad"
                onClicked: pad.back()
            }
            LabelText {
                Layout.fillWidth: true
                text: pad.page === "library" ? "SCRATCHPAD" : pad.page === "scopes" ? "Choose a scope"
                      : pad.page === "note" ? noteEditor.title : pad.list ? pad.list.title : ""
                Layout.preferredWidth: 1
                font.family: blaze.pixelFontFamily
                font.pixelSize: blaze.isVolcanicTheme ? 12 : 15
            }
            TactileButton {
                visible: pad.page === "library"
                text: "+ New note"
                objectName: "newNote"
                fontSize: 11
                pixelFont: true
                implicitHeight: 32
                onClicked: pad.openNote("")
            }
            LabelText {
                visible: pad.page === "list"
                font.pixelSize: 12
                color: blaze.accentSoft
                text: pad.list ? pad.completed + " / " + pad.list.rows.length : ""
            }
            IconAction {
                objectName: "moreActions"
                visible: pad.page === "list" || pad.page === "note"
                glyph: "dots"
                hint: "More options"
                onClicked: actions.open()
            }
        }
        Rectangle {
            visible: pad.page === "list"
            Layout.fillWidth: true
            implicitHeight: 3
            color: blaze.themeBorderStrong
            Rectangle {
                color: blaze.accentBright
                width: pad.list ? parent.width * pad.completed / pad.list.rows.length : 0
                height: parent.height
            }
        }
        LibraryButton {
            visible: pad.page === "library"
            Layout.fillWidth: true
            implicitHeight: 38
            objectName: "scopeButton"
            text: pad.scopeLabel
            detail: pad.scopeKey === pad.detectedKey && pad.scopeKey !== "global" ? "Current game" : "Scope"
            onClicked: pad.page = "scopes"
        }
        ListView {
            id: libraryView
            objectName: "scratchLibrary"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: pad.page === "library" || pad.page === "scopes"
            readonly property bool choosing: pad.page === "scopes"
            clip: true
            spacing: 6
            model: choosing ? pad.targets : pad.entries
            ScrollBar.vertical: ScrollBar {}
            delegate: LibraryButton {
                required property var modelData
                width: libraryView.width - 8
                glyph: modelData.kind || ""
                text: modelData.label || modelData.title || ""
                detail: modelData.key === pad.scopeKey ? "Selected" : modelData.detail || ""
                onClicked: {
                    if (libraryView.choosing) pad.changeScope(modelData)
                    else if (modelData.kind === "note") pad.openNote(modelData.id)
                    else pad.openList(modelData.sheet)
                }
            }
            LabelText {
                visible: !libraryView.count
                anchors.centerIn: parent
                width: parent.width - 20
                horizontalAlignment: Text.AlignHCenter
                color: blaze.themeTextMuted
                wrapMode: Text.WordWrap
                text: "Create a note or open a schematic and choose\nMaterials → To Scratchpad."
            }
        }

        ScratchpadEditor {
            id: noteEditor
            Layout.preferredWidth: 1
            objectName: "noteEditor"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: pad.page === "note"
            onMessage: function(text) { pad.flash(text) }
        }

        ListView {
            id: checklist
            objectName: "scratchChecklist"
            visible: pad.page === "list"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 3
            model: pad.list ? pad.list.rows : []
            ScrollBar.vertical: ScrollBar {}
            delegate: PadFrame {
                id: itemRow
                required property var modelData
                required property int index
                readonly property bool done: !!pad.checkedRows[index]
                width: checklist.width - 8
                height: 48
                clip: true
                highlighted: rowHover.hovered || check.visualFocus
                selected: done
                HoverHandler { id: rowHover }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 7
                    spacing: 6
                    CheckBox {
                        id: check
                        objectName: "materialCheck"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        clip: true
                        Layout.fillHeight: true
                        checked: itemRow.done
                        Accessible.name: itemRow.modelData.displayName
                        nextCheckState: function() { return check.checkState }
                        onClicked: pad.toggle(itemRow.index)
                        padding: 0
                        indicator: Rectangle {
                            width: 16; height: 16
                            anchors.verticalCenter: parent.verticalCenter
                            color: check.checked ? blaze.accentBright : blaze.themeBgInput
                            border.color: check.checked || check.visualFocus ? blaze.accentBright : blaze.themeBorderStrong
                            Text { anchors.centerIn: parent; text: check.checked ? "✓" : ""; color: "#ffffff"; font.bold: true }
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Item { Layout.preferredWidth: 16 }
                            Image {
                                source: itemRow.modelData.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                smooth: false
                                opacity: itemRow.done ? .6 : 1
                            }
                            LabelText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                font.pixelSize: 12
                                color: itemRow.done ? blaze.themeTextDim : blaze.themeTextPrimary
                                font.strikeout: itemRow.done
                                text: itemRow.modelData.displayName
                            }
                            MaterialAmount {
                                entry: itemRow.modelData
                                Layout.minimumWidth: implicitWidth
                                unit: pad.list ? pad.list.unit : "Exact"
                                tint: itemRow.done ? blaze.themeTextDim : blaze.accentSoft
                                opacity: itemRow.done ? .65 : 1
                            }
                        }
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: itemRow.modelData.displayName + " × " + itemRow.modelData.count
                    }
                    IconAction {
                        objectName: "copyMaterial"
                        glyph: "copy"
                        hint: "Copy " + itemRow.modelData.displayName
                        onClicked: {
                            blaze.copyToClipboard(Materials.line(itemRow.modelData, pad.list.unit))
                            pad.flash("Item copied")
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: actions
        x: pad.width - width - 14
        y: 50
        width: Math.min(250, pad.width - 28)
        padding: 8
        focus: true
        onAboutToShow: pad.confirming = false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            color: blaze.themeBgPopup
            border.color: blaze.themeBorderStrong
            radius: blaze.themeRadiusControl
        }
        contentItem: ColumnLayout {
            spacing: 6
            LabelText {
                visible: pad.page === "list" && !pad.confirming
                Layout.fillWidth: true
                text: pad.list ? pad.list.unit + "  ·  " + pad.list.order : ""
                color: blaze.themeTextMuted
                font.pixelSize: 12
            }
            LabelText {
                visible: !!text && !pad.confirming
                Layout.fillWidth: true
                text: pad.list ? Materials.storage(pad.list.rows, pad.list.unit) : ""
                wrapMode: Text.WordWrap
                color: blaze.themeTextMuted
                font.pixelSize: 12
            }
            TactileButton {
                visible: pad.page === "list" && !pad.confirming
                objectName: "copyList"
                Layout.fillWidth: true
                text: "Copy list"
                iconKind: "copy"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 34
                onClicked: pad.copyList()
            }
            LabelText {
                visible: pad.confirming
                Layout.fillWidth: true
                text: pad.page === "list" ? "Delete this checklist?" : "Delete this note?"
            }
            TactileButton {
                Layout.fillWidth: true
                objectName: "deleteEntry"
                text: pad.confirming ? "Confirm deletion" : pad.page === "list" ? "Delete list" : "Delete note"
                variant: pad.confirming ? "danger" : "ghost"
                fontSize: 11
                implicitHeight: 34
                onClicked: pad.removeCurrent()
            }
            TactileButton {
                visible: pad.confirming
                Layout.fillWidth: true
                text: "Cancel"
                variant: "ghost"
                pixelFont: true
                implicitHeight: 32
                onClicked: actions.close()
            }
        }
    }
    Rectangle {
        visible: !!pad.status
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        color: blaze.themeBgPopup
        border.color: blaze.accentBright
        radius: blaze.themeRadiusSmall
        width: Math.min(pad.width - 24, toast.implicitWidth + 28)
        height: toast.height + 14
        LabelText {
            id: toast
            anchors.centerIn: parent
            width: parent.width - 20
            wrapMode: Text.WordWrap
            text: pad.status
        }
    }
}
