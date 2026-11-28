import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Rectangle {
    id: root
    color: "#111318"

    signal requestOpenProject(string platform, string projectId, string title, string iconKey, string projectType)
    signal requestPickInstanceInstall(string platform, string projectId, string projectType, string title, string slug, string iconKey, string iconUrl)

    property string activePlatform: "modrinth"
    property string activeType: "mod"
    property string activeSort: "downloads"
    property int currentPage: 1

    readonly property var modrinthSortOptions: [
        { label: "Downloads", value: "downloads" },
        { label: "Relevance", value: "relevance" },
        { label: "Release Date", value: "newest" }
    ]

    readonly property var curseforgeSortOptions: [
        { label: "Popularity", value: "popularity" },
        { label: "Featured", value: "featured" },
        { label: "Total Downloads", value: "downloads" },
        { label: "Last Updated", value: "updated" },
        { label: "Release Date", value: "newest" },
        { label: "Name (A-Z)", value: "name" },
        { label: "Author (A-Z)", value: "author" }
    ]

    readonly property var sortOptions: activePlatform === "curseforge" ? curseforgeSortOptions : modrinthSortOptions

    function openWithType(pt) {
        activeType = pt
        triggerSearch(1)
    }

    function switchPlatform(plat) {
        if (root.activePlatform === plat) return
        root.activePlatform = plat
        root.activeSort = (plat === "curseforge") ? "popularity" : "downloads"
        triggerSearch(1)
    }

    function triggerSearch(page) {
        var targetPage = (page !== undefined && page >= 1) ? page : 1
        root.currentPage = targetPage
        blaze.searchMods(root.activePlatform, searchField.text, root.activeType, "", "", root.activeSort, targetPage)
        resultsList.positionViewAtBeginning()
    }

    onVisibleChanged: {
        if (visible) {
            if (blaze.modSearchResults.length === 0 && !blaze.searchBusy) {
                triggerSearch(1)
            }
        }
    }

    FileDialog {
        id: localPackDialog
        title: "Import Modpack or Instance (.mrpack / .zip)"
        nameFilters: ["Modpacks & Exports (*.mrpack *.zip)", "All files (*)"]
        onAccepted: blaze.importModpackFile(selectedFile.toString())
    }

    // Beveled OreUI Filter Chip
    component FilterChip: Rectangle {
        id: chip
        property string label: ""
        property bool activeChip: false
        signal picked()

        implicitWidth: chipTxt.implicitWidth + 28
        implicitHeight: 36
        color: "#050608"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            color: chip.activeChip ? "#271A11" : (chipMouse.containsMouse ? "#1E2330" : "#151822")
            border.width: 1
            border.color: chip.activeChip ? blaze.accentBright : (chipMouse.containsMouse ? "#384056" : "#272C3D")

            Rectangle {
                visible: chip.activeChip
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: blaze.accentBright
            }
        }

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.label
            color: chip.activeChip ? "#FFB067" : "#AEB5C6"
            font.family: blaze.pixelFontFamily
            font.pixelSize: 11
            font.weight: Font.Normal
            font.hintingPreference: Font.PreferFullHinting
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.picked()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 14

        // Top Header (Worry-free discovery — pick target instance when clicking Install)
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Discover Content"
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 18
                    font.hintingPreference: Font.PreferFullHinting
                }
                Text {
                    text: root.activeType === "modpack"
                          ? "Install any Modrinth or CurseForge modpack directly as a ready-to-play instance."
                          : "Explore mods, modpacks, resource packs, and shaders freely — choose an instance when you click Install."
                    color: "#969EB2"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                text: "Import .mrpack"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 42
                onClicked: localPackDialog.open()
            }
        }

        // Platform + Content Type Beveled Chips
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            FilterChip {
                label: "Modrinth"
                activeChip: root.activePlatform === "modrinth"
                onPicked: root.switchPlatform("modrinth")
            }
            FilterChip {
                label: "CurseForge"
                activeChip: root.activePlatform === "curseforge"
                onPicked: root.switchPlatform("curseforge")
            }

            Rectangle { width: 2; height: 22; color: "#252A38"; Layout.leftMargin: 4; Layout.rightMargin: 4 }

            FilterChip {
                label: "Mods"
                activeChip: root.activeType === "mod"
                onPicked: { root.activeType = "mod"; root.triggerSearch(1) }
            }
            FilterChip {
                label: "Modpacks"
                activeChip: root.activeType === "modpack"
                onPicked: { root.activeType = "modpack"; root.triggerSearch(1) }
            }
            FilterChip {
                label: "Resource Packs"
                activeChip: root.activeType === "resourcepack"
                onPicked: { root.activeType = "resourcepack"; root.triggerSearch(1) }
            }
            FilterChip {
                label: "Shaders"
                activeChip: root.activeType === "shader"
                onPicked: { root.activeType = "shader"; root.triggerSearch(1) }
            }

            Item { Layout.fillWidth: true }
        }

        // Search Input + Sort Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TextField {
                id: searchField
                Layout.fillWidth: true
                implicitHeight: 46
                placeholderText: "Search " + (root.activePlatform === "modrinth" ? "Modrinth" : "CurseForge") +
                                 " (Sodium, Iris, Complementary, Cobblemon, JEI)..."
                placeholderTextColor: "#666D80"
                color: "#F4F5F8"
                font.family: blaze.monoFontFamily
                font.pixelSize: 13
                leftPadding: 14
                onAccepted: root.triggerSearch(1)
                background: Rectangle {
                    color: "#050608"
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        color: "#0E1016"
                        border.color: searchField.activeFocus ? blaze.accentBright : "#292F40"
                        border.width: 1
                    }
                }
            }

            OreComboBox {
                id: sortCombo
                Layout.preferredWidth: 196
                implicitHeight: 46
                label: "SORT BY"
                model: root.sortOptions
                textRole: "label"
                displayValue: {
                    var opts = root.sortOptions
                    for (var i = 0; i < opts.length; ++i) {
                        if (opts[i].value === root.activeSort) return opts[i].label
                    }
                    return opts.length > 0 ? opts[0].label : ""
                }
                currentIndex: {
                    var opts = root.sortOptions
                    for (var i = 0; i < opts.length; ++i) {
                        if (opts[i].value === root.activeSort) return i
                    }
                    return 0
                }
                onActivated: function(index) {
                    var opts = root.sortOptions
                    if (index >= 0 && index < opts.length) {
                        root.activeSort = opts[index].value
                        root.triggerSearch(1)
                    }
                }
            }

            TactileButton {
                text: blaze.searchBusy ? "Searching" : "Search"
                variant: "primary"
                fontSize: 12
                enabledButton: !blaze.searchBusy
                implicitWidth: 120
                implicitHeight: 46
                onClicked: root.triggerSearch(1)
            }
        }

        // Mod & Modpack Results List (with native WIC WebP + PNG/SVG ModIconProvider!)
        ListView {
            id: resultsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            model: blaze.modSearchResults

            delegate: Rectangle {
                width: resultsList.width
                height: 88
                color: "#050608"

                readonly property bool isModpackRow: modelData.projectType === "modpack"
                readonly property bool isThisBusy: blaze.modsBusy && blaze.busyProjectId === modelData.projectId

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: rowHover.containsMouse ? "#1D212E" : "#161922"
                    border.color: rowHover.containsMouse ? "#3B435B" : "#272C3D"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }
                }

                MouseArea {
                    id: rowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestOpenProject(
                        modelData.platform || "modrinth",
                        modelData.projectId || "",
                        modelData.title || "",
                        modelData.iconKey || "",
                        modelData.projectType || "mod"
                    )
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    // Sharp Beveled Mod Icon Thumbnail (supports .webp, .png, .jpg, .svg!)
                    Rectangle {
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        color: "#050608"

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            color: "#1F2432"
                            border.color: "#32384C"
                            border.width: 1
                            clip: true

                            Image {
                                id: modIconImg
                                anchors.fill: parent
                                source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                asynchronous: true
                                smooth: true
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }

                            Text {
                                visible: modIconImg.status !== Image.Ready
                                anchors.centerIn: parent
                                text: (modelData.title || "MC").substring(0, 2).toUpperCase()
                                color: blaze.accentSoft
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: modelData.title
                                color: "#F4F5F8"
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 13
                                font.hintingPreference: Font.PreferFullHinting
                                elide: Text.ElideRight
                                Layout.maximumWidth: resultsList.width * 0.42
                            }
                            Text {
                                visible: (modelData.author || "").length > 0
                                text: "by " + modelData.author
                                color: "#8890A4"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                color: "#0E1016"
                                border.color: "#2B3144"
                                border.width: 1
                                implicitWidth: dlTxt.implicitWidth + 12
                                implicitHeight: 20
                                Text {
                                    id: dlTxt
                                    anchors.centerIn: parent
                                    text: modelData.downloadsLabel
                                    color: "#B4BCD0"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            text: modelData.summary
                            color: "#9AA2B5"
                            font.family: "Segoe UI"
                            font.pixelSize: 12
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    TactileButton {
                        text: {
                            if (parent.parent.isModpackRow) return parent.parent.isThisBusy ? "Installing" : "Install Pack"
                            if (parent.parent.isThisBusy) return "Installing"
                            return "Install"
                        }
                        variant: {
                            if (parent.parent.isModpackRow) return "emerald"
                            if (parent.parent.isThisBusy) return "ghost"
                            return "primary"
                        }
                        fontSize: 11
                        enabledButton: !blaze.modsBusy
                        implicitWidth: parent.parent.isModpackRow ? 136 : 120
                        implicitHeight: 38
                        onClicked: {
                            if (parent.parent.isModpackRow) {
                                blaze.installModpackFromHub(modelData.platform, modelData.projectId, "", modelData.iconUrl || "", modelData.title || "")
                            } else {
                                root.requestPickInstanceInstall(
                                    modelData.platform || "modrinth",
                                    modelData.projectId || "",
                                    modelData.projectType || "mod",
                                    modelData.title || "",
                                    modelData.slug || "",
                                    modelData.iconKey || "",
                                    modelData.iconUrl || ""
                                )
                            }
                        }
                    }
                }
            }

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                visible: blaze.modSearchResults.length === 0
                anchors.centerIn: parent
                width: Math.min(480, parent.width - 40)
                spacing: 10

                BlazeSpinner {
                    visible: blaze.searchBusy
                    Layout.alignment: Qt.AlignHCenter
                    size: 52
                    running: blaze.searchBusy
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: blaze.searchBusy
                          ? "Loading projects..."
                          : (blaze.modsError.length > 0 ? "Configuration Notice" : "No matching projects")
                    color: "#F4F5F8"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: blaze.modsError.length > 0
                          ? blaze.modsError
                          : "Try broadening your search or changing filters."
                    color: "#8E95A8"
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                }
            }

            // Subtle page-transition loading pill overlay when paginating existing results
            Rectangle {
                visible: blaze.searchBusy && blaze.modSearchResults.length > 0
                anchors.centerIn: parent
                width: pageLoadRow.implicitWidth + 30
                height: 44
                color: "#050608"
                z: 5

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    color: "#EB141720"
                    border.color: blaze.accentBright
                    border.width: 1
                }

                RowLayout {
                    id: pageLoadRow
                    anchors.centerIn: parent
                    spacing: 10
                    BlazeSpinner { size: 24; running: visible }
                    Text {
                        text: "Loading page " + root.currentPage + "..."
                        color: "#F4F5F8"
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                    }
                }
            }
        }

        PaginationBar {
            Layout.fillWidth: true
            visible: blaze.modSearchResults.length > 0 || blaze.modsTotalPages > 1
            currentPage: blaze.modsPage
            totalPages: blaze.modsTotalPages
            totalHits: blaze.modsTotalHits
            pageSize: blaze.modsPageSize
            busy: blaze.searchBusy
            onPageRequested: function(page) { root.triggerSearch(page) }
        }
    }
}
