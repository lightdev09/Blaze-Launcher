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
    readonly property string title: editor.text.trim().split("\n", 1)[0].replace(/^#+\s*/, "") || "New note"
    signal message(string text)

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
        if (previewMode && rendered.selectedText) return rendered.selectedText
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
                placeholderText: "# My notes\n\n- [ ] Gather supplies\n- [ ] Mark base coordinates\n\nThe first line names your note."
                placeholderTextColor: blaze.themeTextDim
                background: null
                onTextChanged: if (!pad.loading && !readOnly) {
                    pad.dirty = true
                    autosave.restart()
                }
                Keys.onPressed: function(event) {
                    if (event.matches(StandardKey.Save)) { pad.flush(true); event.accepted = true }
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
            TextArea {
                id: rendered
                objectName: "scratchPreview"
                readOnly: true
                textFormat: TextEdit.RichText
                text: pad.previewMode ? scratchpad.preview(editor.text) : ""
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
