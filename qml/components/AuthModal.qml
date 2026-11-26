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
        color: "#A8090B0F"
    }

    background: Rectangle {
        color: "#181C24"
        radius: 16
        border.color: "#323A4D"
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 12
        anchors.margins: 22

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "Accounts & Microsoft Sign-In"
                    color: "#FAF4EA"
                    font.family: "Segoe UI"
                    font.pixelSize: 18
                    font.weight: Font.Bold
                }
                Text {
                    text: "Refresh tokens are encrypted locally via Windows DPAPI."
                    color: "#8E99AD"
                    font.pixelSize: 12
                }
            }
            TactileButton {
                text: "Close"
                variant: "ghost"
                implicitWidth: 68
                implicitHeight: 32
                onClicked: modal.close()
            }
        }

        // Error banner
        Rectangle {
            visible: blaze.authError.length > 0
            Layout.fillWidth: true
            implicitHeight: errTxt.implicitHeight + 18
            radius: 10
            color: "#36181C"
            border.color: "#D94C5C"
            border.width: 1

            Text {
                id: errTxt
                anchors.fill: parent
                anchors.margins: 9
                text: blaze.authError
                color: "#FFD2D7"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }

        // Saved accounts
        ColumnLayout {
            visible: blaze.accounts.length > 0
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: "SAVED ACCOUNTS"
                color: "#8792A6"
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 0.7
            }

            Repeater {
                model: blaze.accounts
                delegate: Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 54
                    radius: 10
                    color: "#12151C"
                    border.color: modelData.active ? "#FF9436" : "#262C3A"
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
                                color: "#FAF4EA"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                            Text {
                                text: modelData.kind + "  |  " + modelData.uuidShort
                                color: "#8B95A8"
                                font.pixelSize: 11
                            }
                        }

                        Rectangle {
                            visible: modelData.active
                            radius: 6
                            color: "#3B2614"
                            border.color: "#FF9436"
                            border.width: 1
                            implicitWidth: 62
                            implicitHeight: 24
                            Text {
                                anchors.centerIn: parent
                                text: "ACTIVE"
                                color: "#FFD09A"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        TactileButton {
                            visible: !modelData.active
                            text: "Use"
                            variant: "emerald"
                            implicitWidth: 64
                            implicitHeight: 30
                            onClicked: blaze.selectAccount(modelData.id)
                        }

                        TactileButton {
                            text: "Remove"
                            variant: "danger"
                            implicitWidth: 74
                            implicitHeight: 30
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
            radius: 12
            color: "#13161D"
            border.color: "#272D3C"
            border.width: 1

            ColumnLayout {
                id: msCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                Text {
                    text: "MICROSOFT ACCOUNT (ONLINE)"
                    color: "#8792A6"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 0.7
                }

                TactileButton {
                    visible: !blaze.authInProgress
                    Layout.fillWidth: true
                    text: "Sign In with Microsoft"
                    variant: "emerald"
                    implicitHeight: 40
                    onClicked: blaze.startMicrosoftLogin()
                }

                ColumnLayout {
                    visible: blaze.authInProgress
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: blaze.authStatus
                        color: "#C5D0E0"
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        visible: blaze.authUserCode.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 74
                        radius: 10
                        color: "#0D1015"
                        border.color: "#FF9436"
                        border.width: 1

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Enter this code at " + blaze.authUrl
                                color: "#9AA4B8"
                                font.pixelSize: 11
                            }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 12
                                Text {
                                    text: blaze.authUserCode
                                    color: "#FFD699"
                                    font.family: "Consolas"
                                    font.pixelSize: 24
                                    font.weight: Font.Bold
                                    font.letterSpacing: 4
                                }
                                TactileButton {
                                    text: "Copy"
                                    variant: "ghost"
                                    implicitWidth: 64
                                    implicitHeight: 28
                                    onClicked: blaze.copyToClipboard(blaze.authUserCode)
                                }
                            }
                        }
                    }

                    TactileButton {
                        text: "Cancel Sign-In"
                        variant: "danger"
                        implicitHeight: 34
                        onClicked: blaze.cancelMicrosoftLogin()
                    }
                }
            }
        }

        // Dev Offline Test Profile card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: offCol.implicitHeight + 24
            radius: 12
            color: "#13161D"
            border.color: "#272D3C"
            border.width: 1

            ColumnLayout {
                id: offCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Text {
                    text: "DEV OFFLINE TEST PROFILE (SINGLEPLAYER)"
                    color: "#8792A6"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 0.7
                }

                Text {
                    text: "Launch vanilla Minecraft locally while waiting for Azure Client ID whitelisting."
                    color: "#95A0B3"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: offlineInput
                        Layout.fillWidth: true
                        implicitHeight: 38
                        text: "BlazePlayer"
                        color: "#FAF4EA"
                        placeholderText: "Test username..."
                        placeholderTextColor: "#6B758A"
                        font.pixelSize: 13
                        leftPadding: 12
                        background: Rectangle {
                            radius: 9
                            color: "#0D1015"
                            border.color: offlineInput.activeFocus ? "#FF9436" : "#2D3546"
                            border.width: 1
                        }
                    }

                    TactileButton {
                        text: "Add Profile"
                        variant: "amber"
                        implicitWidth: 118
                        implicitHeight: 38
                        onClicked: blaze.addOfflineAccount(offlineInput.text)
                    }
                }
            }
        }
    }
}
