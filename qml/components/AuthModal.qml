import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: modal
    anchors.centerIn: Overlay.overlay
    width: 500
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    onClosed: {
        if (blaze.authInProgress) blaze.cancelMicrosoftLogin()
    }

    Connections {
        target: blaze
        function onAuthSucceeded() { modal.close() }
    }

    Overlay.modal: Rectangle { color: "#B807080B" }
    background: Rectangle { color: "#181A22"; radius: 14; border.color: "#2E3344"; border.width: 1 }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 22

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true; spacing: 2
                Text { text: "Accounts & Microsoft Sign-In"; color: "#F4F5F8"; font.pixelSize: 18; font.weight: Font.Bold }
                Text { text: "Tokens are encrypted locally with Windows DPAPI."; color: "#8E95A8"; font.pixelSize: 12 }
            }
            TactileButton { text: "Close"; variant: "ghost"; implicitHeight: 30; onClicked: modal.close() }
        }

        Rectangle {
            visible: blaze.authError.length > 0
            Layout.fillWidth: true
            implicitHeight: errTxt.implicitHeight + 18
            radius: 10
            color: "#2E1218"; border.color: "#E04452"; border.width: 1
            Text {
                id: errTxt; anchors.fill: parent; anchors.margins: 9
                text: blaze.authError; color: "#FFD4D8"; font.pixelSize: 12; wrapMode: Text.WordWrap
            }
        }

        ColumnLayout {
            visible: blaze.accounts.length > 0
            Layout.fillWidth: true; spacing: 6
            Text { text: "SAVED PROFILES"; color: "#8890A4"; font.pixelSize: 11; font.weight: Font.Bold }

            Repeater {
                model: blaze.accounts
                delegate: Rectangle {
                    Layout.fillWidth: true; implicitHeight: 52; radius: 10
                    color: "#111319"
                    border.color: modelData.active ? "#FF8A24" : "#252936"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: modelData.username; color: "#F4F5F8"; font.pixelSize: 13; font.weight: Font.Bold; elide: Text.ElideRight; Layout.fillWidth: true }
                            Text { text: modelData.kind + "  ·  " + modelData.uuidShort; color: "#8890A4"; font.pixelSize: 11 }
                        }
                        Rectangle {
                            visible: modelData.active
                            radius: 6; color: "#281B12"; border.color: "#FF8A24"; border.width: 1
                            implicitWidth: 64; implicitHeight: 22
                            Text { anchors.centerIn: parent; text: "ACTIVE"; color: "#FFA652"; font.pixelSize: 10; font.weight: Font.Bold }
                        }
                        TactileButton {
                            visible: !modelData.active
                            text: "Switch"; variant: "primary"; implicitHeight: 30
                            onClicked: blaze.selectAccount(modelData.id)
                        }
                        TactileButton {
                            text: "Remove"; variant: "danger"; implicitHeight: 30
                            onClicked: blaze.removeAccount(modelData.id)
                        }
                    }
                }
            }
        }

        // Microsoft Login
        Rectangle {
            Layout.fillWidth: true; implicitHeight: msCol.implicitHeight + 24; radius: 12
            color: "#12141B"; border.color: "#252936"; border.width: 1
            ColumnLayout {
                id: msCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                Text { text: "MICROSOFT ACCOUNT (ONLINE)"; color: "#8890A4"; font.pixelSize: 11; font.weight: Font.Bold }

                RowLayout {
                    visible: !blaze.authInProgress
                    Layout.fillWidth: true; spacing: 8
                    TactileButton {
                        Layout.fillWidth: true; text: "Browser Sign-In (PKCE)"; variant: "emerald"; implicitHeight: 38
                        onClicked: blaze.startMicrosoftBrowserLogin()
                    }
                    TactileButton {
                        Layout.fillWidth: true; text: "Device Code"; variant: "primary"; implicitHeight: 38
                        onClicked: blaze.startMicrosoftLogin()
                    }
                }

                ColumnLayout {
                    visible: blaze.authInProgress
                    Layout.fillWidth: true; spacing: 8
                    Text { text: blaze.authStatus; color: "#D6DCE8"; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    Rectangle {
                        visible: blaze.authUserCode.length > 0
                        Layout.fillWidth: true; implicitHeight: 72; radius: 10
                        color: "#0C0D12"; border.color: "#FF8A24"; border.width: 1
                        ColumnLayout {
                            anchors.centerIn: parent; spacing: 4
                            Text { Layout.alignment: Qt.AlignHCenter; text: "Enter code at " + blaze.authUrl; color: "#9AA1B4"; font.pixelSize: 11 }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter; spacing: 12
                                Text { text: blaze.authUserCode; color: "#FFB267"; font.family: "Consolas"; font.pixelSize: 22; font.weight: Font.Bold; font.letterSpacing: 3 }
                                TactileButton { text: "Copy"; variant: "ghost"; implicitHeight: 28; onClicked: blaze.copyToClipboard(blaze.authUserCode) }
                            }
                        }
                    }
                    TactileButton { text: "Cancel"; variant: "danger"; implicitHeight: 32; onClicked: blaze.cancelMicrosoftLogin() }
                }
            }
        }

        // Offline Profile
        Rectangle {
            Layout.fillWidth: true; implicitHeight: offCol.implicitHeight + 24; radius: 12
            color: "#12141B"; border.color: "#252936"; border.width: 1
            ColumnLayout {
                id: offCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                Text { text: "OFFLINE PROFILE (LOCAL / SINGLEPLAYER)"; color: "#8890A4"; font.pixelSize: 11; font.weight: Font.Bold }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    TextField {
                        id: offlineInput; Layout.fillWidth: true; implicitHeight: 38; text: "BlazePlayer"
                        color: "#F4F5F8"; font.pixelSize: 13; leftPadding: 12
                        background: Rectangle { radius: 8; color: "#0C0D12"; border.color: offlineInput.activeFocus ? "#FF8A24" : "#272B38"; border.width: 1 }
                    }
                    TactileButton { text: "Add Profile"; variant: "primary"; implicitHeight: 38; onClicked: blaze.addOfflineAccount(offlineInput.text) }
                }
            }
        }
    }
}
