import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 540
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal requestCreateInstance()

    property string targetPlatform: "modrinth"
    property string targetProjectId: ""
    property string targetProjectType: "mod"
    property string targetVersionId: ""
    property string targetTitle: ""
    property string targetSlug: ""
    property string targetIconKey: ""
    property string targetIconUrl: ""
    property var eligibleInstances: []

    readonly property bool moddedOnly: targetProjectType === "mod" || targetProjectType === "shader"
    readonly property bool isDatapack: targetProjectType === "datapack"

    function openForProject(platform, projectId, projectType, versionId, title, slug, iconKey, iconUrl) {
        targetPlatform = platform || "modrinth"
        targetProjectId = projectId || ""
        targetProjectType = (projectType || "mod").toLowerCase()
        targetVersionId = versionId || ""
        targetTitle = title || ""
        targetSlug = slug || ""
        targetIconKey = iconKey || ""
        targetIconUrl = iconUrl || ""
        eligibleInstances = blaze.getInstancesForInstall(targetPlatform, targetProjectId, targetProjectType)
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
        spacing: 14

        // Header: Project Icon + Title + Close X
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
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
                        id: hdrProjImg
                        anchors.fill: parent
                        source: modal.targetIconKey.length > 0 ? ("image://modicon/" + modal.targetIconKey) : ""
                        asynchronous: true
                        smooth: true
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                    Text {
                        visible: hdrProjImg.status !== Image.Ready
                        anchors.centerIn: parent
                        text: (modal.targetTitle || "MC").substring(0, 2).toUpperCase()
                        color: blaze.accentSoft
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 12
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Install to Instance"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                Text {
                    text: "Choose which instance should receive '" + modal.targetTitle + "'"
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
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

        // Eligibility Info Strip
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 34
            color: blaze.themeBgInput
            border.color: blaze.themeBorderSubtle
            border.width: 1

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                text: modal.isDatapack
                      ? "Data packs install per-world. Choose an instance and target world below."
                      : (modal.moddedOnly
                         ? "Showing modded instances only (Vanilla instances cannot run mods or shaders)."
                         : "Resource packs can be installed into any modded or Vanilla instance.")
                color: "#9EA6BA"
                font.family: blaze.monoFontFamily
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        // Eligible Instances List
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: modal.eligibleInstances.length > 0
                                    ? Math.min(340, modal.eligibleInstances.length * 70 + 16)
                                    : 148
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgInput
                border.color: blaze.themeBorder
                border.width: 1
            }

            ListView {
                id: instPickList
                visible: modal.eligibleInstances.length > 0
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6
                clip: true
                model: modal.eligibleInstances

                delegate: Rectangle {
                    id: instPickRow
                    width: instPickList.width
                    height: modal.isDatapack ? 102 : 64
                    color: blaze.themeBgFrame

                    readonly property bool pinnedVer: modal.targetVersionId.length > 0
                    readonly property string st: (modelData.installState === "modpack")
                                                 ? "modpack"
                                                 : (pinnedVer ? "none" : (modelData.installState || "none"))
                    readonly property var instWorlds: modelData.worlds || []
                    property int selectedWorldIdx: 0

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: pickRowHover.hovered ? "#1E2433" : "#151924"
                        border.width: 1
                        border.color: st === "update"
                                      ? "#B87822"
                                      : (st === "installed"
                                         ? "#255939"
                                         : (pickRowHover.hovered ? blaze.accentBright : "#272D3E"))
                        Behavior on color { ColorAnimation { duration: 100 } }
                    }

                    HoverHandler { id: pickRowHover }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                color: blaze.themeBgFrame
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: "#1A1F2C"
                                    border.color: "#323A50"
                                    border.width: 1
                                    clip: true
                                    Image {
                                        anchors.centerIn: parent
                                        width: Boolean(modelData.hasCustomIcon) ? (parent.width - 2) : 28
                                        height: Boolean(modelData.hasCustomIcon) ? (parent.height - 2) : 28
                                        source: modelData.iconUrl || "qrc:/qt/qml/BlazeLauncher/assets/icons/default_mc_icon.png"
                                        fillMode: Boolean(modelData.hasCustomIcon) ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: modelData.name || "Instance"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: (modelData.loader || "Vanilla") + " " + (modelData.mcVersion || "") +
                                          "  |  " + (modelData.group || "Ungrouped") +
                                          (!modal.isDatapack && st === "installed" && (modelData.installedVersion || "").length > 0
                                           ? ("  |  " + modelData.installedVersion)
                                           : "")
                                    color: "#8B93A8"
                                    font.family: blaze.monoFontFamily
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            TactileButton {
                                text: modal.isDatapack
                                      ? (instPickRow.instWorlds.length > 0 ? "Install" : "No Worlds")
                                      : (st === "modpack"
                                         ? "Modpack"
                                         : (st === "installed" ? "Installed" : (st === "update" ? "Update" : "Install")))
                                iconKind: (!modal.isDatapack && (st === "installed" || st === "modpack")) ? "check" : ""
                                variant: modal.isDatapack
                                         ? (instPickRow.instWorlds.length > 0 ? "primary" : "ghost")
                                         : ((st === "installed" || st === "modpack")
                                            ? "installed"
                                            : (st === "update" ? "amber" : "primary"))
                                fontSize: 10
                                enabledButton: !blaze.modsBusy &&
                                               (modal.isDatapack
                                                ? instPickRow.instWorlds.length > 0
                                                : (st !== "installed" && st !== "modpack"))
                                implicitWidth: 108
                                implicitHeight: 34
                                ToolTip.visible: isHovered && ((!modal.isDatapack && st === "modpack") || (modal.isDatapack && instPickRow.instWorlds.length === 0))
                                ToolTip.delay: 200
                                ToolTip.text: modal.isDatapack
                                              ? "Launch this instance and create a singleplayer world first."
                                              : "Included in this modpack — enable 'Edit modpack as instance' in Settings -> Installation to modify."
                                onClicked: {
                                    if (modal.isDatapack) {
                                        var w = instPickRow.instWorlds[Math.min(instPickRow.selectedWorldIdx, instPickRow.instWorlds.length - 1)]
                                        if (w && w.folderName) {
                                            blaze.installDatapackToWorld(
                                                modelData.id,
                                                w.folderName,
                                                modal.targetPlatform,
                                                modal.targetProjectId,
                                                modal.targetVersionId,
                                                modal.targetTitle
                                            )
                                            modal.close()
                                        }
                                    } else {
                                        blaze.installProjectToInstance(
                                            modelData.id,
                                            modal.targetPlatform,
                                            modal.targetProjectId,
                                            modal.targetProjectType,
                                            modal.targetVersionId,
                                            modal.targetTitle,
                                            modal.targetSlug,
                                            modelData.installedFileName || "",
                                            modal.targetIconUrl
                                        )
                                        modal.close()
                                    }
                                }
                            }
                        }

                        // World picker row inside each instance when installing a Data Pack
                        RowLayout {
                            visible: modal.isDatapack
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: "WORLD:"
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 9
                            }

                            OreComboBox {
                                visible: instPickRow.instWorlds.length > 0
                                Layout.fillWidth: true
                                implicitHeight: 32
                                model: instPickRow.instWorlds
                                textRole: "displayName"
                                currentIndex: instPickRow.selectedWorldIdx
                                onActivated: function(idx) { instPickRow.selectedWorldIdx = idx }
                            }

                            Text {
                                visible: instPickRow.instWorlds.length === 0
                                text: "No saved worlds found in this instance."
                                color: "#7B8397"
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }

            // Empty State when no modded instances exist
            ColumnLayout {
                visible: modal.eligibleInstances.length === 0
                anchors.centerIn: parent
                width: parent.width - 36
                spacing: 8

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: modal.moddedOnly ? "No modded instances available" : "No instances available"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: modal.moddedOnly
                          ? "Create a Fabric, Quilt, Forge, or NeoForge instance first to install mods and shaders."
                          : "Create an instance first to install content."
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                }
                TactileButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: "New Instance"
                    iconKind: "plus"
                    variant: "emerald"
                    fontSize: 11
                    implicitHeight: 34
                    onClicked: {
                        modal.close()
                        modal.requestCreateInstance()
                    }
                }
            }
        }
    }
}
