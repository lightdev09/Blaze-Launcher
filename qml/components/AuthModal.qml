import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 520
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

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

    onClosed: {
        if (blaze.authInProgress) blaze.cancelMicrosoftLogin()
    }

    Connections {
        target: blaze
        function onAuthSucceeded() { modal.close() }
    }

    Overlay.modal: Rectangle { color: "#C0050608" }
    background: Rectangle {
        color: "#050608"
        Rectangle {
            anchors.fill: parent; anchors.margins: 2
            color: "#161922"; border.color: "#343B50"; border.width: 1
        }
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 22

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true; spacing: 3
                Text { text: "Accounts & Sign-In"; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 15; Layout.fillWidth: true }
                Text { text: "Tokens are encrypted locally with Windows DPAPI."; color: "#8E95A8"; font.family: "Segoe UI"; font.pixelSize: 12; Layout.fillWidth: true }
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

        Rectangle {
            visible: blaze.authError.length > 0
            Layout.fillWidth: true
            implicitHeight: errTxt.implicitHeight + 20
            color: "#050608"
            Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#2E1218"; border.color: "#C62D39"; border.width: 1 }
            Text {
                id: errTxt; anchors.fill: parent; anchors.margins: 10
                text: blaze.authError; color: "#FFD4D8"; font.family: "Segoe UI"; font.pixelSize: 12; wrapMode: Text.WordWrap
            }
        }

        ColumnLayout {
            visible: blaze.accounts.length > 0
            Layout.fillWidth: true; spacing: 6
            Text { text: "SAVED PROFILES"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

            Repeater {
                model: blaze.accounts
                delegate: Rectangle {
                    Layout.fillWidth: true; implicitHeight: 54; color: "#050608"
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 2
                        color: "#11141C"
                        border.color: modelData.active ? blaze.accentBright : "#272C3D"
                        border.width: modelData.active ? 2 : 1
                    }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text { text: modelData.username; color: "#F4F5F8"; font.family: blaze.pixelFontFamily; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                            Text { text: modelData.kind + "  |  " + modelData.uuidShort; color: "#8890A4"; font.family: blaze.monoFontFamily; font.pixelSize: 10 }
                        }
                        Rectangle {
                            visible: modelData.active
                            color: blaze.accentTint; border.color: blaze.accentBright; border.width: 1
                            implicitWidth: 68; implicitHeight: 24
                            Text { anchors.centerIn: parent; text: "ACTIVE"; color: blaze.accentSoft; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
                        }
                        TactileButton {
                            visible: !modelData.active
                            text: "Switch"; variant: "primary"; fontSize: 10; implicitHeight: 32
                            onClicked: blaze.selectAccount(modelData.id)
                        }
                        TactileButton {
                            text: "Remove"; variant: "danger"; fontSize: 10; implicitHeight: 32
                            onClicked: blaze.removeAccount(modelData.id)
                        }
                    }
                }
            }
        }

        // Microsoft Login
        Rectangle {
            Layout.fillWidth: true; implicitHeight: msCol.implicitHeight + 28; color: "#050608"
            Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#12151E"; border.color: "#272C3D"; border.width: 1 }
            ColumnLayout {
                id: msCol; anchors.fill: parent; anchors.margins: 14; spacing: 10
                Text { text: "MICROSOFT ACCOUNT (ONLINE)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }

                RowLayout {
                    visible: !blaze.authInProgress
                    Layout.fillWidth: true; spacing: 8
                    TactileButton {
                        Layout.fillWidth: true; text: "Browser Sign-In"; variant: "emerald"; fontSize: 11; implicitHeight: 40
                        onClicked: blaze.startMicrosoftBrowserLogin()
                    }
                    TactileButton {
                        Layout.fillWidth: true; text: "Device Code"; variant: "primary"; fontSize: 11; implicitHeight: 40
                        onClicked: blaze.startMicrosoftLogin()
                    }
                }

                ColumnLayout {
                    visible: blaze.authInProgress
                    Layout.fillWidth: true; spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        BlazeSpinner {
                            size: 30
                            running: blaze.authInProgress
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text { text: blaze.authStatus; color: "#D6DCE8"; font.family: "Segoe UI"; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    }
                    Rectangle {
                        visible: blaze.authUserCode.length > 0
                        Layout.fillWidth: true; implicitHeight: 74; color: "#050608"
                        Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#0C0E14"; border.color: blaze.accentBright; border.width: 1 }
                        ColumnLayout {
                            anchors.centerIn: parent; spacing: 4
                            Text { Layout.alignment: Qt.AlignHCenter; text: "Enter code at " + blaze.authUrl; color: "#9AA1B4"; font.family: blaze.monoFontFamily; font.pixelSize: 11 }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter; spacing: 12
                                Text { text: blaze.authUserCode; color: blaze.accentSoft; font.family: blaze.monoFontFamily; font.pixelSize: 22; font.weight: Font.Bold; font.letterSpacing: 3 }
                                TactileButton { text: "Copy"; variant: "ghost"; fontSize: 10; implicitHeight: 30; onClicked: blaze.copyToClipboard(blaze.authUserCode) }
                            }
                        }
                    }
                    TactileButton { text: "Cancel"; variant: "danger"; fontSize: 10; implicitHeight: 34; onClicked: blaze.cancelMicrosoftLogin() }
                }
            }
        }

        // Dev-only Offline Profile (compiled in only when -DBLAZE_ENABLE_DEV_OFFLINE=ON)
        Rectangle {
            visible: blaze.devOfflineEnabled
            Layout.fillWidth: true; implicitHeight: offCol.implicitHeight + 28; color: "#050608"
            Rectangle { anchors.fill: parent; anchors.margins: 2; color: "#12151E"; border.color: "#272C3D"; border.width: 1 }
            ColumnLayout {
                id: offCol; anchors.fill: parent; anchors.margins: 14; spacing: 8
                Text { text: "DEV OFFLINE PROFILE (TESTING ONLY)"; color: "#9AA2B5"; font.family: blaze.pixelFontFamily; font.pixelSize: 10 }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    TextField {
                        id: offlineInput; Layout.fillWidth: true; implicitHeight: 40; text: "BlazePlayer"
                        color: "#F4F5F8"; font.family: blaze.monoFontFamily; font.pixelSize: 13; leftPadding: 12
                        background: Rectangle {
                            color: "#050608"
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 2
                                color: "#0C0E14"; border.color: offlineInput.activeFocus ? blaze.accentBright : "#292F40"; border.width: 1
                            }
                        }
                    }
                    TactileButton { text: "Add Profile"; variant: "primary"; fontSize: 11; implicitHeight: 40; onClicked: blaze.addOfflineAccount(offlineInput.text) }
                }
            }
        }
    }
}
