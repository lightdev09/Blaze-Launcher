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
        if (blaze.authInProgress) {
            blaze.cancelMicrosoftLogin()
        }
    }

    Connections {
        target: blaze
        function onAuthSucceeded() {
            modal.close()
        }
    }

    Overlay.modal: Rectangle {
        color: "#B806060A"
    }

    background: Rectangle {
        color: "#12121C"
        radius: 2
        border.color: "#32324E"
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 20

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: "Accounts & Microsoft Sign-In"
                    color: "#F4F4FC"
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                }
                Text {
                    text: "Refresh tokens are encrypted locally via Windows DPAPI."
                    color: "#8A8AA6"
                    font.pixelSize: 12
                }
            }
            TactileButton {
                text: "Close"
                variant: "ghost"
                implicitHeight: 30
                onClicked: modal.close()
            }
        }

        Rectangle {
            visible: blaze.authError.length > 0
            Layout.fillWidth: true
            implicitHeight: errTxt.implicitHeight + 18
            radius: 2
            color: "#2E1218"
            border.color: "#D94452"
            border.width: 1

            Text {
                id: errTxt
                anchors.fill: parent
                anchors.margins: 9
                text: blaze.authError
                color: "#FFD4D8"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }

        // Saved accounts
        ColumnLayout {
            visible: blaze.accounts.length > 0
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: "SAVED ACCOUNTS"
                color: "#82829E"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.0
            }

            Repeater {
                model: blaze.accounts
                delegate: Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 50
                    radius: 2
                    color: "#0C0C14"
                    border.color: modelData.active ? "#7857FF" : "#222234"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.username
                                color: "#F4F4FC"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                            Text {
                                text: modelData.kind + "  ·  " + modelData.uuidShort
                                color: "#8888A4"
                                font.pixelSize: 11
                            }
                        }

                        Rectangle {
                            visible: modelData.active
                            radius: 2
                            color: "#211B3D"
                            border.color: "#7857FF"
                            border.width: 1
                            implicitWidth: 60
                            implicitHeight: 22
                            Text {
                                anchors.centerIn: parent
                                text: "ACTIVE"
                                color: "#C8BAFF"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        TactileButton {
                            visible: !modelData.active
                            text: "Switch"
                            variant: "primary"
                            implicitHeight: 28
                            onClicked: blaze.selectAccount(modelData.id)
                        }

                        TactileButton {
                            text: "Remove"
                            variant: "danger"
                            implicitHeight: 28
                            onClicked: blaze.removeAccount(modelData.id)
                        }
                    }
                }
            }
        }

        // Online Microsoft Login card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: msCol.implicitHeight + 24
            radius: 2
            color: "#0D0D15"
            border.color: "#242438"
            border.width: 1

            ColumnLayout {
                id: msCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                Text {
                    text: "MICROSOFT ACCOUNT (XBOX LIVE / MOJANG)"
                    color: "#82829E"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.0
                }

                RowLayout {
                    visible: !blaze.authInProgress
                    Layout.fillWidth: true
                    spacing: 8

                    TactileButton {
                        Layout.fillWidth: true
                        text: "Browser Sign-In (PKCE)"
                        variant: "emerald"
                        pixelFont: true
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: blaze.startMicrosoftBrowserLogin()
                    }

                    TactileButton {
                        Layout.fillWidth: true
                        text: "Device Code Sign-In"
                        variant: "primary"
                        pixelFont: true
                        fontSize: 11
                        implicitHeight: 38
                        onClicked: blaze.startMicrosoftLogin()
                    }
                }

                ColumnLayout {
                    visible: blaze.authInProgress
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: blaze.authStatus
                        color: "#CACAE0"
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        visible: blaze.authUserCode.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 72
                        radius: 2
                        color: "#08080D"
                        border.color: "#7857FF"
                        border.width: 1

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Enter this code at " + blaze.authUrl
                                color: "#9898B4"
                                font.pixelSize: 11
                            }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 12
                                Text {
                                    text: blaze.authUserCode
                                    color: "#E0D8FF"
                                    font.family: "Consolas"
                                    font.pixelSize: 22
                                    font.weight: Font.Bold
                                    font.letterSpacing: 4
                                }
                                TactileButton {
                                    text: "Copy"
                                    variant: "ghost"
                                    implicitHeight: 28
                                    onClicked: blaze.copyToClipboard(blaze.authUserCode)
                                }
                            }
                        }
                    }

                    TactileButton {
                        text: "Cancel Sign-In"
                        variant: "danger"
                        implicitHeight: 32
                        onClicked: blaze.cancelMicrosoftLogin()
                    }
                }
            }
        }

        // Offline Test Profile card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: offCol.implicitHeight + 24
            radius: 2
            color: "#0D0D15"
            border.color: "#242438"
            border.width: 1

            ColumnLayout {
                id: offCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Text {
                    text: "OFFLINE PROFILE (LOCAL / SINGLEPLAYER)"
                    color: "#82829E"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.0
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: offlineInput
                        Layout.fillWidth: true
                        implicitHeight: 36
                        text: "BlazePlayer"
                        color: "#F4F4FC"
                        placeholderText: "Username..."
                        placeholderTextColor: "#62627C"
                        font.pixelSize: 13
                        leftPadding: 10
                        background: Rectangle {
                            radius: 2
                            color: "#08080D"
                            border.color: offlineInput.activeFocus ? "#7857FF" : "#26263A"
                            border.width: 1
                        }
                    }

                    TactileButton {
                        text: "Add Profile"
                        variant: "primary"
                        implicitHeight: 36
                        onClicked: blaze.addOfflineAccount(offlineInput.text)
                    }
                }
            }
        }
    }
}
