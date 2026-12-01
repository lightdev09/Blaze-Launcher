import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 660
    height: 520
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal requestOpenFullProject(string platform, string projectId, string title, string iconKey, string projectType)

    readonly property var d: blaze.versionChangelog || ({})
    readonly property string vType: (d.versionType || "release").toLowerCase()

    function openForVersion(platform, projectId, versionId, projectTitle, versionNumber, iconKey, author, projectType) {
        blaze.fetchVersionChangelog(
            platform || "modrinth",
            projectId || "",
            versionId || "",
            projectTitle || "",
            versionNumber || "",
            iconKey || "",
            author || "",
            projectType || "mod"
        )
        chScroll.ScrollBar.vertical.position = 0
        modal.open()
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 95; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.97; duration: 95; easing.type: Easing.InQuad }
        }
    }

    Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
    background: Rectangle {
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.color: blaze.themeBorderStrong
            border.width: 1
        }
    }

    contentItem: ColumnLayout {
        spacing: 12

        // Header: Mod Icon + Name + Channel Badge + Version Subtitle + Close X
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                color: blaze.themeBgFrame
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCardHover
                    border.color: "#363E56"
                    border.width: 1
                    clip: true
                    Image {
                        id: vIconImg
                        anchors.fill: parent
                        source: (modal.d.iconKey || "").length > 0 ? ("image://modicon/" + modal.d.iconKey) : ""
                        asynchronous: true
                        smooth: true
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                    Text {
                        visible: vIconImg.status !== Image.Ready
                        anchors.centerIn: parent
                        text: (modal.d.projectTitle || "MC").substring(0, 2).toUpperCase()
                        color: blaze.accentSoft
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: modal.d.projectTitle || "Version Changelog"
                        color: "#F6F7FA"
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 15
                        elide: Text.ElideRight
                        Layout.maximumWidth: 360
                    }

                    Rectangle {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        color: modal.vType === "release" ? "#153622" : (modal.vType === "beta" ? "#33240F" : "#36161B")
                        border.width: 1
                        border.color: modal.vType === "release" ? "#28C764" : (modal.vType === "beta" ? "#E89B2D" : "#E04856")
                        Text {
                            anchors.centerIn: parent
                            text: modal.vType === "release" ? "R" : (modal.vType === "beta" ? "B" : "A")
                            color: modal.vType === "release" ? "#6EF0A0" : (modal.vType === "beta" ? "#FFD080" : "#FF96A0")
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                Text {
                    text: ((modal.d.name || modal.d.versionNumber || "").length > 0
                           ? (modal.d.name || modal.d.versionNumber)
                           : "Release Notes") +
                          ((modal.d.author || "").length > 0 ? ("  |  by " + modal.d.author) : "")
                    color: blaze.themeTextMuted
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                Layout.alignment: Qt.AlignTop
                text: ""
                iconKind: "close"
                variant: "ghost"
                implicitWidth: 34
                implicitHeight: 34
                ToolTip.visible: isHovered
                ToolTip.delay: 300
                ToolTip.text: "Close"
                onClicked: modal.close()
            }
        }

        // Metadata Strip (Version Number | Loaders | MC Versions | Date | Size | Downloads)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 34
            color: blaze.themeBgInput
            border.color: blaze.themeBorderSubtle
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Text {
                    text: {
                        var parts = []
                        if ((modal.d.versionNumber || "").length > 0) parts.push(modal.d.versionNumber)
                        if ((modal.d.loadersLabel || "").length > 0) parts.push(modal.d.loadersLabel)
                        if ((modal.d.gameVersionsLabel || "").length > 0) parts.push("MC " + modal.d.gameVersionsLabel)
                        if ((modal.d.datePublished || "").length > 0) parts.push(modal.d.datePublished)
                        if ((modal.d.fileSizeLabel || "").length > 0 && modal.d.fileSizeLabel !== "-") parts.push(modal.d.fileSizeLabel)
                        if ((modal.d.downloadsLabel || "").length > 0 && modal.d.downloadsLabel !== "-") parts.push(modal.d.downloadsLabel + " dl")
                        return parts.join("  |  ")
                    }
                    color: "#C4CCE0"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        // Scrollable Changelog Content Panel
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgInput
                border.color: "#272D3E"
                border.width: 1
            }

            ColumnLayout {
                visible: blaze.versionChangelogBusy
                anchors.centerIn: parent
                spacing: 10

                BlazeSpinner {
                    Layout.alignment: Qt.AlignHCenter
                    size: 46
                    running: blaze.versionChangelogBusy
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Loading release notes for " + (modal.d.versionNumber || "this version") + "..."
                    color: "#B4BDD0"
                    font.family: blaze.monoFontFamily
                    font.pixelSize: 12
                }
            }

            ScrollView {
                id: chScroll
                visible: !blaze.versionChangelogBusy
                anchors.fill: parent
                anchors.margins: 14
                clip: true
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                Text {
                    width: chScroll.availableWidth - 10
                    text: {
                        if (blaze.versionChangelogError.length > 0) return blaze.versionChangelogError
                        var body = modal.d.changelog || ""
                        return body.length > 0 ? body : "No changelog notes were published for this version."
                    }
                    textFormat: (Boolean(modal.d.isHtml) && !blaze.versionChangelogBusy && blaze.versionChangelogError.length === 0)
                                ? Text.RichText
                                : Text.MarkdownText
                    wrapMode: Text.WordWrap
                    color: blaze.versionChangelogError.length > 0 ? "#FF9AA2" : "#D6DDEC"
                    linkColor: blaze.accentSoft
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 13
                    lineHeight: 1.45
                    onLinkActivated: function(link) { blaze.openUrl(link) }
                }
            }
        }

        // Footer: Open Full Project Page | Close
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            TactileButton {
                visible: (modal.d.projectId || "").length > 0
                text: "Open Project Page"
                iconKind: "external"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 36
                onClicked: {
                    var plat = modal.d.platform || "modrinth"
                    var pid = modal.d.projectId || ""
                    var title = modal.d.projectTitle || ""
                    var ik = modal.d.iconKey || ""
                    var pt = modal.d.projectType || "mod"
                    modal.close()
                    modal.requestOpenFullProject(plat, pid, title, ik, pt)
                }
            }

            Item { Layout.fillWidth: true }

            TactileButton {
                text: "Done"
                variant: "primary"
                fontSize: 11
                implicitWidth: 104
                implicitHeight: 36
                onClicked: modal.close()
            }
        }
    }
}
