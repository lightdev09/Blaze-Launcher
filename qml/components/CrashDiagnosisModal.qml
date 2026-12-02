import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: Math.min(760, Math.max(540, Overlay.overlay ? Overlay.overlay.width - 64 : 760))
    height: Math.min(
        Math.min(620, Overlay.overlay ? Overlay.overlay.height - 64 : 620),
        Math.max(250, (blaze.crashAnalysisBusy ? 160 : diagInner.implicitHeight) + 170)
    )
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    signal requestBrowseHub(string projectType)
    signal requestOpenInstanceSettings(string section)
    signal requestOpenLogsTab()
    signal requestSwitchModVersion(var modRow)

    property string confirmRemoveFile: ""

    readonly property var diag: blaze.crashDiagnosis || ({})
    readonly property bool hasDiag: Boolean(diag && diag.category && diag.category.length > 0)
    readonly property bool isCrash: Boolean(diag && diag.hasCrash)
    readonly property var suspectsList: (diag && diag.suspects) ? diag.suspects : []
    readonly property var recsList: (diag && diag.recommendations) ? diag.recommendations : []
    readonly property var evList: (diag && diag.evidenceLines) ? diag.evidenceLines : []

    onOpened: {
        confirmRemoveFile = ""
        diagScroll.contentY = 0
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
        radius: blaze.themeRadiusModal
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusModal
            color: blaze.themeBgCard
            border.color: blaze.crashAnalysisBusy
                          ? blaze.accentBorderMuted
                          : (modal.isCrash ? blaze.themeDangerBorder : blaze.themeBorderStrong)
            border.width: 1
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            spacing: 12

            // =================================================================
            // HEADER: Category Badge, Confidence, Source & Close
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: modal.isCrash ? "Crash Diagnosis" : "Log Analysis"
                            color: blaze.themeTextPrimary
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 15
                            font.weight: blaze.isVolcanicTheme ? Font.Normal : Font.Bold
                        }

                        Rectangle {
                            visible: !blaze.crashAnalysisBusy && modal.hasDiag
                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                            color: modal.isCrash ? blaze.themeDangerBg : blaze.themeSuccessBg
                            border.color: modal.isCrash ? blaze.themeDangerBorder : blaze.themeSuccessBorder
                            border.width: 1
                            implicitWidth: catBadgeLbl.implicitWidth + 14
                            implicitHeight: 22
                            Text {
                                id: catBadgeLbl
                                anchors.centerIn: parent
                                text: modal.diag.categoryLabel || "DIAGNOSIS"
                                color: modal.isCrash ? blaze.themeDangerFg : blaze.themeSuccessFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        Rectangle {
                            visible: !blaze.crashAnalysisBusy && modal.isCrash && Boolean(modal.diag.confidence)
                            radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                            color: blaze.themeBadgeBg
                            border.color: blaze.themeBorder
                            border.width: 1
                            implicitWidth: confBadgeLbl.implicitWidth + 12
                            implicitHeight: 22
                            Text {
                                id: confBadgeLbl
                                anchors.centerIn: parent
                                text: (modal.diag.confidence || "High") + " Confidence"
                                color: blaze.themeBadgeFg
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 10
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    Text {
                        text: blaze.selectedName + " (" + blaze.selectedLoader + " " + blaze.selectedVersion + ")" +
                              (modal.diag.analyzedSource ? ("  |  " + modal.diag.analyzedSource) : "")
                        color: blaze.themeTextMuted
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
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
                    ToolTip.delay: 250
                    ToolTip.text: "Close"
                    onClicked: modal.close()
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

            // =================================================================
            // SCROLLABLE BODY
            // =================================================================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Analyzing spinner state
                ColumnLayout {
                    visible: blaze.crashAnalysisBusy
                    anchors.centerIn: parent
                    spacing: 12

                    BlazeSpinner {
                        Layout.alignment: Qt.AlignHCenter
                        size: 36
                        running: blaze.crashAnalysisBusy
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Indexing installed mod JARs & diagnosing crash log..."
                        color: blaze.accentSoft
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 12
                    }
                }

                Flickable {
                    id: diagScroll
                    visible: !blaze.crashAnalysisBusy
                    anchors.fill: parent
                    clip: true
                    contentWidth: Math.max(100, width - 10)
                    contentHeight: diagInner.implicitHeight + 12
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: diagInner
                        width: diagScroll.contentWidth
                        spacing: 14

                        // 1. Plain-English Reason Card
                        Rectangle {
                            visible: modal.hasDiag
                            Layout.fillWidth: true
                            implicitHeight: reasonCol.implicitHeight + 24
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: modal.isCrash ? blaze.themeDangerBg : blaze.themeSuccessBg
                                border.color: modal.isCrash ? blaze.themeDangerBorder : blaze.themeSuccessBorder
                                border.width: 1
                            }

                            ColumnLayout {
                                id: reasonCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 12
                                spacing: 4

                                Text {
                                    text: modal.diag.title || "No crash detected"
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: modal.diag.summary || ""
                                    color: blaze.themeTextSecondary
                                    font.family: blaze.uiFontFamily
                                    font.pixelSize: 12
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // 2. Exact Solution / Recommended Steps (right below reason so the fix is immediately visible)
                        ColumnLayout {
                            visible: modal.recsList.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: modal.isCrash ? "RECOMMENDED SOLUTION" : "NOTES"
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: recsCol.implicitHeight + 20
                                color: blaze.themeBgFrame
                                radius: blaze.themeRadiusCard
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: blaze.themeFrameWidth
                                    radius: blaze.themeRadiusCard
                                    color: modal.isCrash ? blaze.themeSuccessBg : blaze.themeBgCardAlt
                                    border.color: modal.isCrash ? blaze.themeSuccessBorder : blaze.themeBorder
                                    border.width: 1
                                }
                                ColumnLayout {
                                    id: recsCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 10
                                    spacing: 6
                                    Repeater {
                                        model: modal.recsList
                                        delegate: Text {
                                            text: (modal.recsList.length > 1 ? ((index + 1) + ". ") : "") + modelData
                                            color: modal.isCrash ? blaze.themeSuccessFg : blaze.themeTextSecondary
                                            font.family: blaze.uiFontFamily
                                            font.pixelSize: 12
                                            font.weight: modal.isCrash ? Font.DemiBold : Font.Normal
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Environment Quick Fixes (RAM / Corrupt Config / Java Settings)
                        Rectangle {
                            visible: (modal.diag.recommendedRamMb || 0) > 0 ||
                                     Boolean(modal.diag.configFileRel) ||
                                     modal.diag.category === "java_mismatch"
                            Layout.fillWidth: true
                            implicitHeight: envFixCol.implicitHeight + 24
                            color: blaze.themeBgFrame
                            radius: blaze.themeRadiusCard
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: blaze.themeBgCardAlt
                                border.color: blaze.themeBorder
                                border.width: 1
                            }

                            ColumnLayout {
                                id: envFixCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 12
                                spacing: 8

                                Text {
                                    text: "QUICK ACTIONS"
                                    color: blaze.themeTextMuted
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TactileButton {
                                        visible: (modal.diag.recommendedRamMb || 0) > 0
                                        text: "Increase RAM to " + Math.round((modal.diag.recommendedRamMb || 4096) / 1024) + " GB"
                                        variant: "emerald"
                                        fontSize: 10
                                        implicitHeight: 34
                                        onClicked: blaze.increaseSelectedInstanceRam(modal.diag.recommendedRamMb)
                                    }

                                    TactileButton {
                                        visible: Boolean(modal.diag.configFileRel)
                                        text: "Open Config Folder"
                                        iconKind: "folder"
                                        variant: "primary"
                                        fontSize: 10
                                        implicitHeight: 34
                                        onClicked: blaze.revealInstanceRelativePath(modal.diag.configFileRel)
                                    }

                                    TactileButton {
                                        visible: modal.diag.category === "java_mismatch" || (modal.diag.recommendedRamMb || 0) > 0
                                        text: "Java & Memory Settings"
                                        iconKind: "gear"
                                        variant: "ghost"
                                        fontSize: 10
                                        implicitHeight: 34
                                        onClicked: {
                                            modal.close()
                                            modal.requestOpenInstanceSettings("java")
                                        }
                                    }
                                }
                            }
                        }

                        // 4. Identified Mods & One-Click Solutions (Quick Install / Switch Version / Update / Disable / Remove)
                        ColumnLayout {
                            visible: modal.suspectsList.length > 0
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: "IDENTIFIED MODS & QUICK ACTIONS"
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }

                            Repeater {
                                model: modal.suspectsList
                                delegate: Rectangle {
                                    readonly property bool isPrimary: modelData.role === "Primary Culprit" || modelData.role === "Wrong Loader"
                                    readonly property bool isMissingDep: !Boolean(modelData.installed) && modelData.role === "Missing Dependency"
                                    readonly property bool wantsSwitch: (modelData.suggestedAction || "") === "switch_version"
                                    readonly property bool wantsRemove: (modelData.suggestedAction || "") === "remove"
                                    readonly property string modNameShort: modelData.displayName || modelData.modId || "Mod"
                                    readonly property string verHint: modelData.targetVersionHint || ""
                                    Layout.fillWidth: true
                                    implicitHeight: modCardCol.implicitHeight + 22
                                    color: blaze.themeBgFrame
                                    radius: blaze.themeRadiusCard
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: blaze.themeFrameWidth
                                        radius: blaze.themeRadiusCard
                                        color: blaze.themeBgCardAlt
                                        border.color: isPrimary ? blaze.themeDangerBorder : (isMissingDep ? blaze.accentBorderMuted : blaze.themeBorder)
                                        border.width: 1
                                    }

                                    ColumnLayout {
                                        id: modCardCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 11
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Rectangle {
                                                radius: blaze.isModernTheme ? Math.round(height / 2) : blaze.themeRadiusSmall
                                                color: isPrimary ? blaze.themeDangerBg : (isMissingDep ? blaze.accentTint : blaze.themeBadgeBg)
                                                border.color: isPrimary ? blaze.themeDangerBorder : (isMissingDep ? blaze.accentBorderMuted : blaze.themeBorder)
                                                border.width: 1
                                                implicitWidth: mRoleTxt.implicitWidth + 12
                                                implicitHeight: 20
                                                Text {
                                                    id: mRoleTxt
                                                    anchors.centerIn: parent
                                                    text: (modelData.role || "SUSPECT").toUpperCase()
                                                    color: isPrimary ? blaze.themeDangerFg : (isMissingDep ? blaze.accentSoft : blaze.themeBadgeFg)
                                                    font.family: blaze.monoFontFamily
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            Text {
                                                text: modNameShort + (modelData.version ? (" " + modelData.version) : "")
                                                color: blaze.themeTextPrimary
                                                font.family: blaze.uiFontFamily
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                visible: Boolean(modelData.fileName)
                                                text: modelData.fileName || ""
                                                color: blaze.themeTextDim
                                                font.family: blaze.monoFontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideMiddle
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            visible: Boolean(modelData.reason)
                                            text: modelData.reason || ""
                                            color: blaze.themeTextSecondary
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }

                                        // Action Buttons for this Mod
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            // Missing Dependency -> One-Click Quick Install + Browse Hub
                                            TactileButton {
                                                visible: isMissingDep
                                                text: "Quick Add " + modNameShort
                                                iconKind: "plus"
                                                variant: "emerald"
                                                fontSize: 10
                                                enabledButton: !blaze.modsBusy
                                                implicitHeight: 32
                                                ToolTip.visible: isHovered
                                                ToolTip.delay: 200
                                                ToolTip.text: "Search & install '" + (modelData.modId || modNameShort) + "' compatible with " + blaze.selectedLoader + " " + blaze.selectedVersion
                                                onClicked: blaze.quickInstallDependencyMod(modelData.modId || modelData.displayName)
                                            }

                                            TactileButton {
                                                visible: isMissingDep
                                                text: "Browse Hub"
                                                variant: "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: {
                                                    modal.close()
                                                    modal.requestBrowseHub("mod")
                                                }
                                            }

                                            // Installed Mod -> Quick Switch Version (highlighted emerald when recommended fix!)
                                            TactileButton {
                                                visible: Boolean(modelData.installed) && Boolean(modelData.canSwitchVersion)
                                                text: wantsSwitch
                                                      ? ("Switch " + modNameShort + " Version" + (verHint.length > 0 ? (" (" + verHint + ")") : ""))
                                                      : "Switch Version"
                                                variant: (wantsSwitch && isPrimary) ? "emerald" : "primary"
                                                fontSize: 10
                                                implicitHeight: 32
                                                ToolTip.visible: isHovered
                                                ToolTip.delay: 200
                                                ToolTip.text: modelData.exactSolution
                                                              ? modelData.exactSolution
                                                              : ("Pick a compatible version of " + modNameShort)
                                                onClicked: {
                                                    modal.close()
                                                    modal.requestSwitchModVersion(modelData)
                                                }
                                            }

                                            // Installed Mod -> Update (if available)
                                            TactileButton {
                                                visible: Boolean(modelData.installed) && Boolean(modelData.hasUpdate) && Boolean(modelData.projectId)
                                                text: "Update to " + (modelData.latestVersion || "Latest")
                                                variant: "amber"
                                                fontSize: 10
                                                enabledButton: !blaze.modsBusy
                                                implicitHeight: 32
                                                onClicked: {
                                                    blaze.installOrUpdateProject(
                                                        modelData.platform || "modrinth",
                                                        modelData.projectId || "",
                                                        "mod",
                                                        modelData.projectTitle || modelData.displayName || "",
                                                        modelData.slug || "",
                                                        modelData.fileName || "",
                                                        modelData.iconUrl || ""
                                                    )
                                                }
                                            }

                                            // Installed Mod -> Disable / Enable toggle
                                            TactileButton {
                                                visible: Boolean(modelData.installed) && Boolean(modelData.fileName)
                                                text: Boolean(modelData.enabled) ? "Disable Mod" : "Re-Enable Mod"
                                                variant: Boolean(modelData.enabled) ? (wantsRemove ? "danger" : "ghost") : "emerald"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: blaze.toggleModByFileName(modelData.fileName)
                                            }

                                            // Installed Mod -> Safe 2-click Remove
                                            TactileButton {
                                                visible: Boolean(modelData.installed) && Boolean(modelData.fileName)
                                                text: modal.confirmRemoveFile === modelData.fileName ? "Confirm Remove?" : "Remove"
                                                variant: (modal.confirmRemoveFile === modelData.fileName || wantsRemove) ? "danger" : "ghost"
                                                fontSize: 10
                                                implicitHeight: 32
                                                onClicked: {
                                                    if (modal.confirmRemoveFile === modelData.fileName) {
                                                        modal.confirmRemoveFile = ""
                                                        blaze.removeModByFileName(modelData.fileName)
                                                    } else {
                                                        modal.confirmRemoveFile = modelData.fileName
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 5. Key Evidence Lines
                        ColumnLayout {
                            visible: modal.evList.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "KEY LOG EVIDENCE (" + modal.evList.length + " LINES)"
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 10
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: evLinesCol.implicitHeight + 18
                                radius: blaze.themeRadiusControl
                                color: "#090B0F"
                                border.color: blaze.themeBorderSubtle
                                border.width: 1

                                ColumnLayout {
                                    id: evLinesCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 9
                                    spacing: 3

                                    Repeater {
                                        model: modal.evList
                                        delegate: Text {
                                            text: modelData
                                            color: "#FFB4BC"
                                            font.family: blaze.monoFontFamily
                                            font.pixelSize: 11
                                            wrapMode: Text.WrapAnywhere
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: blaze.themeDivider }

            // =================================================================
            // FOOTER ACTIONS
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    visible: Boolean(modal.diag.simplifiedReport)
                    text: "Copy Summary"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.copyToClipboard(modal.diag.simplifiedReport || "")
                }

                TactileButton {
                    text: "Open Full Logs"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: {
                        modal.close()
                        modal.requestOpenLogsTab()
                    }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    text: "Close"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 108
                    implicitHeight: 36
                    onClicked: modal.close()
                }
            }
        }
    }
}
