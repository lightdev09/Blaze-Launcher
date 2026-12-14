import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "MaterialList.js" as Materials

Item {
    id: pad
    property bool opened: false
    property var targets: []
    property string scopeKey: ""
    property string detectedKey: ""
    property int scopeIndex: -1
    property var saved: []
    property int listIndex: -1
    readonly property var list: listIndex >= 0 && listIndex < saved.length ? saved[listIndex] : null
    property bool materials: false
    property bool previewMode: false
    property bool loading: true
    property bool dirty: false
    property bool readFailed: false
    property string status: ""
    property string error: ""
    property int completed: 0
    property var checkedRows: []
    property bool confirmRemove: false

    function flash(text) {
        status = text
        clearStatus.restart()
    }
    function flush() {
        autosave.stop()
        if (!dirty) return true
        if (!scratchpad.saveNote(scopeKey, editor.text)) {
            error = "Save failed. Your draft is still open. Retry before switching."
            return false
        }
        dirty = false
        error = ""
        flash("Saved")
        return true
    }
    function loadLists(prefer) {
        saved = scratchpad.lists(scopeKey)
        var index = saved.findIndex(function(s) { return s.id === prefer })
        selectList(index >= 0 ? index : (saved.length ? 0 : -1))
    }
    function selectList(index) {
        confirmRemove = false
        listIndex = index
        checkedRows = list ? list.rows.map(function(row) { return row.checked }) : []
        completed = checkedRows.filter(function(value) { return value }).length
        checklist.positionViewAtBeginning()
    }
    function changeScope(index) {
        if (!targets[index] || !flush()) {
            scopePicker.currentIndex = scopeIndex
            return
        }
        loading = true
        var key = targets[index].key
        var same = key === scopeKey
        scopeKey = key
        scopeIndex = index
        scopePicker.currentIndex = index
        var note = scratchpad.readNote(key)
        readFailed = !note.ok
        error = note.ok ? "" : "Cannot read note. Reopen Scratchpad to retry."
        editor.text = note.text || ""
        dirty = false
        status = ""
        loadLists(same && list ? list.id : "")
        if (!same) {
            materials = !!list && !editor.text
            previewMode = !!editor.text
        }
        loading = false
    }
    function refresh() {
        if (!flush()) return
        var choices = blaze.scratchpadTargets(true)
        var detected = choices.find(function(t) { return t.active })
        var context = detected ? detected.key : "global"
        var preferred = detectedKey === context && scopeKey ? scopeKey : context
        detectedKey = context
        targets = choices
        changeScope(Math.max(0, choices.findIndex(function(t) { return t.key === preferred })))
    }
    onOpenedChanged: {
        if (opened) refresh()
        else flush()
    }
    Component.onCompleted: if (opened && !scopeKey) refresh()
    Connections {
        target: Qt.application
        function onAboutToQuit() { pad.flush() }
    }
    Connections {
        target: scratchpad
        function onListsChanged(key, id) {
            if (key === pad.scopeKey) pad.loadLists(id)
        }
    }
    Timer { id: autosave; interval: 350; onTriggered: pad.flush() }
    Timer { id: clearStatus; interval: 2600; onTriggered: pad.status = "" }

    function toggle(index) {
        if (!list) return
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
    function content() {
        if (materials) return list ? list.rows.map(function(row, index) {
            return (pad.checkedRows[index] ? "[x] " : "[ ] ") + Materials.line(row)
        }).join("\n") : ""
        if (previewMode && rendered.selectedText) return rendered.selectedText
        return scratchpad.plainText(!previewMode && editor.selectedText ? editor.selectedText : editor.text)
    }
    function transfer(text, paste) {
        if (paste) {
            var line = text.replace(/[\r\n\u2028\u2029]+/g, " ").trim()
            if (line.length > 256) { flash("Over 256 characters. Select less text or use a row."); return }
            if (flush() && !blaze.pasteScratchpad(line, openChat.checked)) flash("Open Minecraft chat and try again")
        } else if (text.trim()) {
            blaze.copyToClipboard(text)
            flash("Copied plain text")
        }
    }
    component PadButton: TactileButton {
        variant: "ghost"
        pixelFont: false
        fontSize: 12
        implicitHeight: 32
        implicitWidth: 74
    }
    component SmallLabel: Text {
        color: blaze.themeTextMuted
        font.family: blaze.uiFontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "SCRATCHPAD"
                color: blaze.themeTextPrimary
                font.family: blaze.pixelFontFamily
                font.pixelSize: 13
                Layout.fillWidth: true
            }
            SmallLabel {
                text: pad.dirty ? "Saving…" : (pad.scopeKey === pad.detectedKey && pad.scopeKey !== "global" ? "Current game" : "Saved locally")
                color: pad.dirty ? blaze.accentSoft : blaze.themeTextMuted
            }
        }
        OreComboBox {
            id: scopePicker
            objectName: "scopePicker"
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            model: pad.targets
            textRole: "label"
            onActivated: function(index) { pad.changeScope(index) }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            PadButton {
                Layout.fillWidth: true
                text: "Notes"
                variant: !pad.materials ? "primary" : "ghost"
                onClicked: pad.materials = false
            }
            PadButton {
                Layout.fillWidth: true
                text: "Materials (" + pad.saved.length + ")"
                variant: pad.materials ? "primary" : "ghost"
                onClicked: if (pad.flush()) pad.materials = true
            }
        }

        RowLayout {
            visible: !pad.materials
            Layout.fillWidth: true
            SmallLabel {
                Layout.fillWidth: true
                text: pad.previewMode ? "Markdown preview" : "Markdown  •  Auto-save"
            }
            PadButton {
                text: pad.previewMode ? "Edit" : "Preview"
                onClicked: {
                    pad.previewMode = !pad.previewMode
                    if (!pad.previewMode) editor.forceActiveFocus()
                }
            }
        }
        Rectangle {
            Layout.fillHeight: true
            Layout.fillWidth: true
            visible: !pad.materials
            radius: blaze.themeRadiusControl
            color: Qt.alpha(blaze.themeBgInput, 0.65)
            border.color: editor.activeFocus ? blaze.accentBright : blaze.themeBorderStrong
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
                    readOnly: pad.readFailed || !pad.scopeKey
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    persistentSelection: true
                    color: blaze.themeTextPrimary
                    selectionColor: blaze.accentBright
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 13
                    padding: 8
                    placeholderText: "# My notes\n\n- [ ] Gather supplies\n- [ ] Mark base coordinates\n\nSelect text to copy just that part."
                    placeholderTextColor: blaze.themeTextDim
                    background: null
                    onTextChanged: if (!pad.loading && !readOnly) {
                        pad.dirty = true
                        autosave.restart()
                    }
                    Keys.onPressed: function(event) {
                        if (event.matches(StandardKey.Save)) { pad.flush(); event.accepted = true }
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

        ColumnLayout {
            visible: pad.materials
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            SmallLabel {
                visible: !pad.list
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "No checklists here yet.\nOpen a schematic and choose Materials → To Scratchpad."
            }
            RowLayout {
                visible: !!pad.list
                Layout.fillWidth: true
                OreComboBox {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    model: pad.saved
                    textRole: "title"
                    currentIndex: pad.listIndex
                    // Reload the saved check marks when returning to a previously edited list.
                    onActivated: function(index) { pad.loadLists(pad.saved[index].id) }
                }
                PadButton {
                    implicitWidth: 76
                    text: pad.confirmRemove ? "Confirm" : "Remove"
                    variant: pad.confirmRemove ? "danger" : "ghost"
                    onClicked: {
                        if (!pad.confirmRemove) { pad.confirmRemove = true; cancelRemove.restart() }
                        else if (!scratchpad.removeList(pad.scopeKey, pad.list.id)) pad.flash("Could not remove list")
                    }
                    Timer { id: cancelRemove; interval: 3000; onTriggered: pad.confirmRemove = false }
                }
            }
            RowLayout {
                visible: !!pad.list
                Layout.fillWidth: true
                SmallLabel {
                    text: pad.list ? pad.list.unit + "  •  " + pad.list.order : ""
                    Layout.fillWidth: true
                }
                SmallLabel {
                    text: pad.list ? pad.completed + " / " + pad.list.rows.length + " ready" : ""
                    color: blaze.accentSoft
                }
            }
            SmallLabel {
                Layout.fillWidth: true
                visible: text.length > 0
                text: pad.list ? Materials.storage(pad.list.rows, pad.list.unit) : ""
            }
            Rectangle {
                visible: !!pad.list
                Layout.fillWidth: true
                height: 3
                color: blaze.themeBorderStrong
                Rectangle {
                    color: blaze.accentBright
                    width: pad.list ? parent.width * pad.completed / pad.list.rows.length : 0
                    height: parent.height
                }
            }
            ListView {
                id: checklist
                objectName: "scratchChecklist"
                visible: !!pad.list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                model: pad.list ? pad.list.rows : []
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: checklist.width - 10
                    height: 40
                    color: rowHover.hovered ? blaze.themeBgCardHover : Qt.alpha(blaze.themeBgCardAlt, .84)
                    border.color: blaze.themeBorderSubtle
                    radius: blaze.themeRadiusSmall
                    HoverHandler { id: rowHover }
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 5
                        spacing: 7
                        CheckBox {
                            id: check
                            objectName: "materialCheck"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            checked: !!pad.checkedRows[index]
                            nextCheckState: function() { return check.checkState }
                            onClicked: pad.toggle(index)
                            indicator: Rectangle {
                                width: 16; height: 16
                                anchors.verticalCenter: parent.verticalCenter
                                color: check.checked ? blaze.accentBright : blaze.themeBgInput
                                border.color: check.checked ? blaze.accentBright : blaze.themeBorderStrong
                                Text { anchors.centerIn: parent; text: check.checked ? "✓" : ""; color: "#ffffff"; font.bold: true }
                            }
                            contentItem: RowLayout {
                                spacing: 7
                                Item { Layout.preferredWidth: 17 }
                                Image {
                                    source: modelData.icon || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    smooth: false
                                }
                                SmallLabel {
                                    Layout.fillWidth: true
                                    font.pixelSize: 12
                                    color: check.checked ? blaze.themeTextDim : blaze.themeTextPrimary
                                    font.strikeout: check.checked
                                    text: modelData.displayName
                                }
                                SmallLabel {
                                    text: modelData.quantity
                                    color: check.checked ? blaze.themeTextDim : blaze.accentSoft
                                    font.family: blaze.monoFontFamily
                                }
                            }
                            ToolTip.visible: hovered
                            ToolTip.delay: 500
                            ToolTip.text: modelData.displayName + " × " + modelData.count
                        }
                        PadButton {
                            implicitWidth: 44
                            implicitHeight: 27
                            fontSize: 10
                            text: "Copy"
                            onClicked: pad.transfer(Materials.line(modelData), false)
                        }
                        PadButton {
                            implicitWidth: 44
                            implicitHeight: 27
                            fontSize: 10
                            text: "Paste"
                            onClicked: pad.transfer(Materials.line(modelData), true)
                        }
                    }
                }
            }
        }
        CheckBox {
            id: openChat
            text: "Open chat with T"
            implicitHeight: 24
            indicator: Rectangle {
                width: 15; height: 15
                anchors.verticalCenter: parent.verticalCenter
                color: openChat.checked ? blaze.accentBright : blaze.themeBgInput
                border.color: openChat.checked ? blaze.accentBright : blaze.themeBorderStrong
                Text { anchors.centerIn: parent; text: openChat.checked ? "✓" : ""; color: "#ffffff" }
            }
            contentItem: SmallLabel {
                leftPadding: 23
                text: openChat.text
                verticalAlignment: Text.AlignVCenter
                color: blaze.themeTextPrimary
            }
        }
        SmallLabel {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: pad.error || pad.status ? blaze.accentSoft : blaze.themeTextMuted
            text: pad.error || pad.status || (openChat.checked ? "Paste opens chat with T. It never sends." : "Open chat before Blaze Bar. Paste never sends.")
        }
        RowLayout {
            Layout.fillWidth: true
            PadButton {
                Layout.fillWidth: true
                text: pad.error ? "Retry" : pad.materials ? "Copy list" : "Copy text"
                enabledButton: !!pad.error || (pad.materials ? !!pad.list : editor.length > 0)
                onClicked: {
                    if (pad.error) pad.refresh()
                    else pad.transfer(pad.content(), false)
                }
            }
            PadButton {
                Layout.fillWidth: true
                text: "Paste to chat"
                variant: "primary"
                enabledButton: pad.materials ? !!pad.list : editor.length > 0
                onClicked: pad.transfer(pad.content(), true)
            }
        }
    }
}
