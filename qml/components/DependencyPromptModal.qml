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

    property var promptData: ({})
    readonly property var depsList: promptData.dependencies || []
    property bool userHandled: false

    function openWithData(data) {
        promptData = data || ({})
        rememberCheck.checked = false
        userHandled = false
        modal.open()
    }

    onClosed: {
        if (!userHandled) {
            blaze.cancelPendingInstall()
        }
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

    Overlay.modal: Rectangle { color: "#CE050608" }
    background: Rectangle {
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.color: blaze.accentBright
            border.width: 1
        }
    }

    contentItem: ColumnLayout {
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Required Dependencies Missing"
                    color: blaze.accentSoft
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 14
                    Layout.fillWidth: true
                }
                Text {
                    text: "'" + (modal.promptData.projectTitle || "This project") + "' requires " +
                          modal.depsList.length +
                          (modal.depsList.length === 1 ? " missing dependency" : " missing dependencies") +
                          " in '" + (modal.promptData.instanceName || "instance") + "' (" +
                          (modal.promptData.loader || "") + " " + (modal.promptData.mcVersion || "") + "):"
                    color: "#C4CCE0"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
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
                ToolTip.text: "Cancel installation"
                onClicked: modal.close()
            }
        }

        // Missing Dependencies List
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(250, Math.max(76, modal.depsList.length * 66 + 14))
            color: blaze.themeBgFrame

            Rectangle {
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                radius: blaze.themeRadiusCard
                color: blaze.themeBgInput
                border.color: "#282E40"
                border.width: 1
            }

            ListView {
                id: depsListView
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6
                clip: true
                model: modal.depsList

                delegate: Rectangle {
                    width: depsListView.width
                    height: 60
                    color: blaze.themeBgFrame

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: "#161A25"
                        border.color: blaze.themeBorder
                        border.width: 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 12
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            color: blaze.themeBgFrame
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: blaze.themeFrameWidth
                                radius: blaze.themeRadiusCard
                                color: "#1F2433"
                                border.color: "#343C54"
                                border.width: 1
                                clip: true
                                Image {
                                    id: dIcon
                                    anchors.fill: parent
                                    source: (modelData.iconKey || "").length > 0 ? ("image://modicon/" + modelData.iconKey) : ""
                                    asynchronous: true
                                    smooth: true
                                    fillMode: Image.PreserveAspectCrop
                                    visible: status === Image.Ready
                                }
                                Text {
                                    visible: dIcon.status !== Image.Ready
                                    anchors.centerIn: parent
                                    text: (modelData.title || "DP").substring(0, 2).toUpperCase()
                                    color: blaze.accentSoft
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 10
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    text: modelData.title || modelData.projectId || ""
                                    color: blaze.themeTextPrimary
                                    font.family: blaze.pixelFontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Rectangle {
                                    color: blaze.accentTint
                                    border.color: blaze.accentBorderMuted
                                    border.width: 1
                                    implicitWidth: reqLbl.implicitWidth + 10
                                    implicitHeight: 18
                                    Text {
                                        id: reqLbl
                                        anchors.centerIn: parent
                                        text: "REQUIRED"
                                        color: blaze.accentSoft
                                        font.family: blaze.monoFontFamily
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                            Text {
                                visible: (modelData.summary || "").length > 0
                                text: modelData.summary || ""
                                color: "#8E96AB"
                                font.family: blaze.uiFontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            }
        }

        // Remember Choice Checkbox
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            CheckBox {
                id: rememberCheck
                text: "Remember my choice (don't ask again)"
                indicator: Rectangle {
                    implicitWidth: 20
                    implicitHeight: 20
                    y: parent.height / 2 - height / 2
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: rememberCheck.checked ? blaze.accentColor : blaze.themeBgPopup
                        border.color: rememberCheck.checked ? blaze.accentSoft : blaze.themeBorderStrong
                        border.width: 1
                        Canvas {
                            visible: rememberCheck.checked
                            anchors.centerIn: parent
                            width: 10
                            height: 8
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.fillStyle = "#FFFFFF"
                                ctx.fillRect(0, 4, 2, 2); ctx.fillRect(2, 6, 2, 2)
                                ctx.fillRect(4, 4, 2, 2); ctx.fillRect(6, 2, 2, 2); ctx.fillRect(8, 0, 2, 2)
                            }
                        }
                    }
                }
                contentItem: Text {
                    text: rememberCheck.text
                    color: "#E4E8F2"
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    leftPadding: rememberCheck.indicator.width + 8
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Text {
                text: "You can change automatic dependency handling anytime in Launcher Settings."
                color: "#7B8399"
                font.family: blaze.uiFontFamily
                font.pixelSize: 11
                leftPadding: 28
            }
        }

        // Action Buttons
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Item { Layout.fillWidth: true }

            TactileButton {
                text: "Skip Dependencies"
                variant: "ghost"
                fontSize: 11
                implicitWidth: 164
                implicitHeight: 38
                onClicked: {
                    modal.userHandled = true
                    blaze.confirmPendingInstall(false, rememberCheck.checked)
                    modal.close()
                }
            }

            TactileButton {
                text: "Install All (+" + modal.depsList.length + ")"
                variant: "emerald"
                fontSize: 11
                implicitWidth: 174
                implicitHeight: 38
                onClicked: {
                    modal.userHandled = true
                    blaze.confirmPendingInstall(true, rememberCheck.checked)
                    modal.close()
                }
            }
        }
    }
}
