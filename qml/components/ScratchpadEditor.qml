import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: pad
    spacing: 10
    clip: true
    property string scopeKey: ""
    property string noteId: ""
    property bool loading: false
    property bool dirty: false
    property bool stored: false
    property bool previewMode: false
    property bool dismissed: false
    readonly property string title: editor.text.trim().split("\n", 1)[0].replace(/^#+\s*/, "") || "New note"
    signal message(string text)
    readonly property var choices: dismissed || previewMode || !visible || loading || editor.inputMethodComposing ||
                                   editor.selectionStart !== editor.selectionEnd ? [] :
                                   scratchpad.suggestions(editor.text, editor.cursorPosition, blaze.selectedVersion)
    function task(item, checked) {
        return (checked ? "- [x] " : "- [ ] ") + item.displayName + " × " + item.count
    }
    function accept(item) {
        var end = editor.cursorPosition
        var start = editor.text.lastIndexOf("\n", end - 1) + 1
        var line = task(item, item.checked) + "\n"
        editor.remove(start, end)
        editor.insert(start, line)
        editor.cursorPosition = start + line.length
        editor.forceActiveFocus()
    }
    function toggle(item) {
        var lines = editor.text.split("\n")
        lines[item.line] = task(item, !item.checked)
        editor.text = lines.join("\n")
        flush()
    }

    function begin(scope, id) {
        var data = id ? scratchpad.readNote(scope, id) : {ok:true, text:""}
        if (!data.ok) { message("Could not open this note"); return false }
        loading = true
        scopeKey = scope
        noteId = id || scratchpad.newNoteId()
        stored = !!id
        editor.text = data.text
        editor.cursorPosition = 0
        dirty = false
        previewMode = !!data.text
        loading = false
        Qt.callLater(function() {
            if (pad.visible) (pad.previewMode ? rendered : editor).forceActiveFocus()
        })
        return true
    }
    function flush(explicitSave) {
        autosave.stop()
        if (!noteId || (!dirty && !explicitSave)) return true
        if (!scratchpad.saveNote(scopeKey, noteId, editor.text)) {
            dirty = true
            message("Save failed. Retry before leaving this note.")
            return false
        }
        dirty = false
        stored = true
        if (explicitSave) message("Note saved")
        return true
    }
    function discard() {
        if (stored && !scratchpad.removeNote(scopeKey, noteId)) {
            message("Could not delete this note")
            return false
        }
        autosave.stop()
        dirty = false
        noteId = ""
        stored = false
        return true
    }
    function content() {
        if (previewMode) {
            for (var i = 0; i < segments.count; ++i) {
                var part = segments.itemAt(i).item
                if (part && part.selectedText) return part.selectedText
            }
        }
        return scratchpad.plainText(!previewMode && editor.selectedText ? editor.selectedText : editor.text)
    }
    function paste() {
        var line = content().replace(/[\r\n\u2028\u2029]+/g, " ").trim()
        if (line.length > 256) { message("Select up to 256 characters to paste"); return }
        if (flush() && !blaze.pasteScratchpad(line, openChat.checked)) message("Open Minecraft chat and try again")
    }

    Timer { id: autosave; interval: 350; onTriggered: pad.flush() }

    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            text: pad.dirty ? "Unsaved" : pad.previewMode ? (width < 114 ? "Preview" : "Markdown preview")
                  : (width < 150 ? "Markdown" : "First line names your note")
            color: pad.dirty ? blaze.accentSoft : blaze.themeTextMuted
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            elide: Text.ElideRight
        }
        NoteButton {
            text: pad.previewMode ? "Edit" : "Preview"
            onClicked: {
                pad.previewMode = !pad.previewMode
                if (pad.previewMode) rendered.forceActiveFocus()
                else editor.forceActiveFocus()
            }
        }
        NoteButton {
            text: "Save"
            objectName: "saveNote"
            variant: "primary"
            onClicked: pad.flush(true)
        }
    }
    Rectangle {
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: 1
        clip: true
        radius: blaze.themeRadiusControl
        color: Qt.alpha(blaze.themeBgInput, 0.65)
        border.width: blaze.themeFrameWidth
        border.color: !pad.previewMode && editor.activeFocus ? blaze.accentBright : blaze.themeBorderStrong
        ScrollView {
            anchors.fill: parent
            anchors.margins: 6
            id: writing
            clip: true
            visible: !pad.previewMode
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            TextArea {
                id: editor
                objectName: "scratchEditor"
                readOnly: !pad.noteId
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                persistentSelection: true
                color: blaze.themeTextPrimary
                selectionColor: blaze.accentBright
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                padding: 8
                placeholderText: "# My notes\n\nType a material and press Enter to add a checkbox.\nTry 64 stone or oak planks x12."
                placeholderTextColor: blaze.themeTextDim
                background: null
                onCursorPositionChanged: pad.dismissed = false
                onTextChanged: if (!pad.loading && !readOnly) {
                    pad.dismissed = false
                    pad.dirty = true
                    autosave.restart()
                }
                Keys.onPressed: function(event) {
                    if (event.matches(StandardKey.Save)) { pad.flush(true); event.accepted = true; return }
                    if ((event.modifiers & ~Qt.KeypadModifier) || !pad.choices.length) return
                    if (event.key === Qt.Key_Escape) { pad.dismissed = true; event.accepted = true; return }
                    var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                    if (event.key === Qt.Key_Tab || (enter && pad.choices[0].confident)) {
                        pad.accept(pad.choices[0])
                        event.accepted = true
                    }
                }
            }
        }
        ScrollView {
            anchors.fill: parent
            anchors.margins: 8
            clip: true
            visible: pad.previewMode
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            Column {
                id: rendered
                width: parent.width
                spacing: 4
                Repeater {
                    id: segments
                    model: pad.previewMode ? scratchpad.noteRows(editor.text, blaze.selectedVersion) : []
                    Loader {
                        required property var modelData
                        width: rendered.width
                        sourceComponent: modelData.blockId ? materialRow : prose
                    }
                }
            }
        }
        ColumnLayout {
            visible: pad.choices.length > 0
            id: completions
            x: 12
            width: parent.width - 24
            readonly property real caret: editor.cursorRectangle.y - writing.contentItem.contentY + 6
            readonly property real below: caret + editor.cursorRectangle.height + 5
            y: below + height + 6 <= parent.height ? below : Math.max(5, caret - height - 5)
            spacing: 2
            Repeater {
                model: pad.choices.slice(0, Math.max(1, Math.floor((writing.height - 32) / 72)))
                Button {
                    id: option
                    required property int index
                    required property var modelData
                    objectName: "suggestMaterial"
                    Layout.fillWidth: true
                    implicitHeight: 34
                    padding: 5
                    focusPolicy: Qt.NoFocus
                    Accessible.name: "Add " + modelData.count + " " + modelData.displayName
                    onClicked: pad.accept(modelData)
                    background: Rectangle {
                        radius: blaze.themeRadiusControl
                        color: option.hovered ? blaze.themeBgCardHover : blaze.themeBgCardAlt
                        border.color: option.hovered || option.index === 0 ? blaze.accentColor : blaze.themeBorderSubtle
                    }
                    contentItem: RowLayout {
                        spacing: 7
                        Image {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            asynchronous: true
                            source: option.modelData.icon
                            smooth: false
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            text: option.modelData.displayName
                            textFormat: Text.PlainText
                            font.family: blaze.uiFontFamily
                            font.pixelSize: 13
                            elide: Text.ElideRight
                            color: blaze.themeTextPrimary
                        }
                        Text {
                            text: "×" + option.modelData.count
                            color: blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            visible: option.index === 0
                            text: option.modelData.confident ? "Enter" : "Tab"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            color: blaze.themeTextMuted
                        }
                    }
                }
            }
        }
    }
    Component {
        id: prose
        TextArea {
            objectName: "scratchPreview"
            readOnly: true
            textFormat: TextEdit.RichText
            text: parent.modelData.html
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            persistentSelection: true
            color: blaze.themeTextPrimary
            selectionColor: blaze.accentBright
            font.family: blaze.uiFontFamily
            font.pixelSize: 14
            background: null
            onLinkActivated: function(link) {
                if (/^https?:\/\//i.test(link)) blaze.openUrl(link)
            }
        }
    }
    Component {
        id: materialRow
        Rectangle {
            id: row
            readonly property var entry: parent.modelData
            implicitHeight: 44
            color: blaze.themeBgCardAlt
            border.color: blaze.themeBorderSubtle
            radius: blaze.themeRadiusControl
            RowLayout {
                anchors.fill: parent
                anchors.margins: 7
                MaterialCheck {
                    entry: row.entry
                    done: row.entry.checked
                    onClicked: pad.toggle(row.entry)
                }
                MaterialPin {
                    visible: !row.entry.checked
                    entry: row.entry
                    origin: "note/" + pad.scopeKey + "/" + pad.noteId
                }
            }
        }
    }
    CheckBox {
        id: openChat
        Layout.fillWidth: true
        text: "Open chat with T before pasting"
        implicitHeight: 24
        indicator: Rectangle {
            width: 15; height: 15
            anchors.verticalCenter: parent.verticalCenter
            color: openChat.checked ? blaze.accentBright : blaze.themeBgInput
            border.color: openChat.checked ? blaze.accentBright : blaze.themeBorderStrong
            Text { anchors.centerIn: parent; text: openChat.checked ? "\u2713" : ""; color: "#ffffff"; font.bold: true }
        }
        contentItem: Text {
            leftPadding: 23
            text: openChat.text
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            verticalAlignment: Text.AlignVCenter
            color: blaze.themeTextPrimary
            elide: Text.ElideRight
        }
    }
    RowLayout {
        Layout.fillWidth: true
        NoteButton {
            Layout.fillWidth: true
            text: pad.width < 320 ? "Copy" : "Copy text"
            iconKind: "copy"
            enabledButton: editor.length > 0
            onClicked: {
                blaze.copyToClipboard(pad.content())
                pad.message("Copied plain text")
            }
        }
        NoteButton {
            Layout.fillWidth: true
            text: pad.width < 320 ? "Paste" : "Paste to chat"
            variant: "primary"
            enabledButton: editor.length > 0
            onClicked: pad.paste()
            ToolTip.visible: isHovered
            ToolTip.text: "Paste into Minecraft chat without sending"
        }
    }
    component NoteButton: TactileButton {
        variant: "ghost"
        pixelFont: true
        fontSize: 10
        implicitHeight: 32
        implicitWidth: 84
    }
}
