import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: guideModal
    z: 100
    anchors.centerIn: Overlay.overlay
    width: Math.min(760, parent ? parent.width - 48 : 760)
    height: Math.min(680, parent ? parent.height - 48 : 680)
    modal: true
    focus: true
    closePolicy: (guideModal.openedOnCreate && guideModal.countdownRemaining > 0)
                 ? Popup.NoAutoClose
                 : (Popup.CloseOnEscape | Popup.CloseOnPressOutside)

    property string mode: "playit" // "playit", "port_forward", "localhost"
    property bool openedOnCreate: false
    property bool requiresConsent: false
    property bool consentChecked: false
    property int serverPort: 25565
    property string publicAddress: ""
    property int countdownRemaining: 0
    property bool neverShowAgainChecked: false

    signal consentConfirmed()
    signal consentSwitchToPlayit()

    Timer {
        id: createCountdownTimer
        interval: 1000
        repeat: true
        running: guideModal.opened && guideModal.openedOnCreate && !guideModal.requiresConsent && guideModal.countdownRemaining > 0
        onTriggered: {
            if (guideModal.countdownRemaining > 0) {
                guideModal.countdownRemaining -= 1
            }
        }
    }

    function openForMode(targetMode, fromCreate, portNum, pubAddr) {
        mode = (targetMode === "port_forward" || targetMode === "localhost") ? targetMode : "playit"
        openedOnCreate = Boolean(fromCreate)
        requiresConsent = false
        consentChecked = false
        countdownRemaining = openedOnCreate ? 15 : 0
        neverShowAgainChecked = false
        serverPort = Number(portNum || blaze.selectedServerConfig.port || 25565)
        publicAddress = pubAddr || blaze.serverTunnelAddress || blaze.selectedServerConfig.playitPublicAddress || ""
        guideFlick.contentY = 0
        open()
    }

    function openPortForwardConsent(portNum) {
        mode = "port_forward"
        openedOnCreate = false
        requiresConsent = true
        consentChecked = false
        countdownRemaining = 0
        neverShowAgainChecked = false
        serverPort = Number(portNum || blaze.selectedServerConfig.port || 25565)
        publicAddress = ""
        guideFlick.contentY = 0
        open()
    }

    Overlay.modal: Rectangle { color: "#CC050608" }

    background: Rectangle {
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusCard
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.color: blaze.themeBorderStrong
            border.width: 1
        }
    }

    component GuideHeadingBlock: ColumnLayout {
        id: blk
        property string heading: ""
        property string bodyText: ""
        property bool showDivider: true

        Layout.fillWidth: true
        spacing: 6

        Rectangle {
            visible: blk.showDivider
            Layout.fillWidth: true
            Layout.topMargin: 6
            Layout.bottomMargin: 4
            height: 1
            color: blaze.themeBorderSubtle
        }

        Text {
            text: blk.heading
            color: blaze.accentSoft
            font.family: blaze.pixelFontFamily
            font.pixelSize: 12
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
        }

        Text {
            Layout.fillWidth: true
            text: blk.bodyText
            textFormat: Text.PlainText
            color: blaze.themeTextSecondary
            font.family: blaze.uiFontFamily
            font.pixelSize: 12
            lineHeight: 1.45
            wrapMode: Text.WordWrap
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text {
                        text: (guideModal.mode === "port_forward" && guideModal.requiresConsent)
                              ? "Security Warning: Direct Port Forwarding"
                              : (guideModal.mode === "playit"
                                 ? "How playit.gg Public Tunnel Works"
                                 : (guideModal.mode === "port_forward"
                                    ? "How Direct Port Forwarding Works"
                                    : "How Localhost-Only Mode Works"))
                        color: (guideModal.mode === "port_forward" && guideModal.requiresConsent) ? "#FFAE63" : blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 16
                    }
                    Text {
                        text: guideModal.requiresConsent
                              ? "Please review the security risks and confirm consent before enabling direct port forwarding."
                              : (guideModal.openedOnCreate
                                 ? "Your server has been created. Here is a clear breakdown of how your connection works before you start."
                                 : "Plain-English guide for how Blaze Launcher connects this server.")
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    Layout.alignment: Qt.AlignTop
                    visible: guideModal.requiresConsent || !(guideModal.openedOnCreate && guideModal.countdownRemaining > 0)
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    onClicked: guideModal.close()
                }
            }

            // Live address strip if already assigned for playit.gg
            Rectangle {
                visible: guideModal.mode === "playit" && guideModal.publicAddress.length > 0
                Layout.fillWidth: true
                implicitHeight: pubAddrRow.implicitHeight + 18
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: "#12291B"
                    border.color: "#27B85A"
                    border.width: 1
                }
                RowLayout {
                    id: pubAddrRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: "YOUR PUBLIC PLAYIT.GG ADDRESS"
                            color: "#5CE083"
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: guideModal.publicAddress
                            color: "#FFFFFF"
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                        }
                    }
                    Item { Layout.fillWidth: true }
                    TactileButton {
                        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                        text: "Copy Address"
                        variant: "emerald"
                        fontSize: 10
                        implicitHeight: 30
                        onClicked: blaze.copyToClipboard(guideModal.publicAddress)
                    }
                }
            }

            // Single Uniform Document Page (only shows the selected mode's guide)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgInput
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                Flickable {
                    id: guideFlick
                    anchors.fill: parent
                    anchors.margins: 16
                    clip: true
                    contentWidth: width
                    contentHeight: guideContentCol.implicitHeight + 8
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: guideContentCol
                        width: guideFlick.width - 14
                        spacing: 10

                        // =====================================================
                        // PLAYIT.GG UNIFORM GUIDE
                        // =====================================================
                        ColumnLayout {
                            visible: guideModal.mode === "playit"
                            Layout.fillWidth: true
                            spacing: 10

                            GuideHeadingBlock {
                                showDivider: false
                                heading: "How playit.gg Works"
                                bodyText: "Normally, your home Wi-Fi router blocks people on the internet from reaching your PC. playit.gg acts like a safe bridge between your computer and your friends.\n\nWhen you start your server, Blaze automatically launches the official playit.gg helper program on your PC. That program connects outward to playit.gg's servers and assigns you a public Minecraft address (like cool-fox.gl.joinmc.link). When your friends type that address into Minecraft, playit.gg passes their game traffic straight through the bridge to your local server on port " + guideModal.serverPort + "."
                            }

                            GuideHeadingBlock {
                                heading: "Why You Need to Download the playit.gg Agent"
                                bodyText: "A Minecraft server on its own only listens on your own computer. Something on your PC must stay connected to playit.gg's network to forward player traffic.\n\nBlaze Launcher automatically downloads the official, digitally signed playitd.exe agent from playit.gg's GitHub releases into Blaze's own tools folder. There is no separate installer, no admin prompt, and no permanent Windows background service. Blaze automatically starts the agent with your server and shuts it down whenever your server stops or Blaze closes."
                            }

                            GuideHeadingBlock {
                                heading: "Why This Is Safer and Easier Than Port Forwarding"
                                bodyText: "- Your real home IP stays hidden: Friends only ever see a playit.gg address, never your home IP address, protecting you from IP leaks and basic DDoS attacks.\n- Zero router configuration: You do not need to log into your router, set up static IPs, or open permanent ports on your home firewall.\n- Works on almost any internet connection: Many ISPs (fiber, 5G/4G hotspots, apartments, college Wi-Fi) use CGNAT, which makes traditional port forwarding impossible. playit.gg works right through it."
                            }

                            GuideHeadingBlock {
                                heading: "Why You Need to Log In / Claim Once"
                                bodyText: "The very first time you start a playit.gg server, Blaze displays a one-time claim link (https://playit.gg/claim/...). Clicking it in your browser links your PC's agent to your playit.gg account.\n\nLogging in with a free playit.gg account keeps your public Minecraft address permanent so your friends can save it once and never need a new IP. You can also click 'Continue as Guest' to test quickly, though playit.gg may expire guest tunnels later — a free verified account is strongly recommended."
                            }

                            GuideHeadingBlock {
                                heading: "Why Blaze Needs Full Access to the Agent (Agent Key)"
                                bodyText: "When you approve the claim link, playit.gg gives Blaze an Agent Key saved strictly on your local computer (inside Blaze's tools/playit folder). Blaze never sends this key anywhere else.\n\nBlaze uses this key so you do not have to configure anything manually on playit.gg's website:\n- Checks if you already have a Minecraft Java tunnel on this PC.\n- Automatically creates a Minecraft Java tunnel if you do not have one yet.\n- Automatically updates the tunnel's local port if you change your server port.\n- Reads your public join address so it appears right inside Blaze.\n\nYou can remove or revoke this key anytime in Server Settings -> Network & Ports -> Unlink / Reset playit.gg Account, or directly on the playit.gg website."
                            }

                            GuideHeadingBlock {
                                heading: "How Your Friends Join Your Server"
                                bodyText: "1. Click Start Server and wait until the server icon border turns green and your PUBLIC address appears.\n2. Click the Copy button next to your public address and send it to your friends.\n3. Your friends open Minecraft (same Minecraft version, plus the same modpack if your server uses mods), go to Multiplayer -> Add Server or Direct Connection, paste the address, and join.\n\nYour friends do NOT need playit.gg or Blaze Launcher installed. You (the host) can join using localhost:" + guideModal.serverPort + " for zero lag, or using the same public address."
                            }

                            GuideHeadingBlock {
                                heading: "The 2-Agent & Free Account Limitation (and How to Pass It)"
                                bodyText: "What the limitation is:\nA free playit.gg account allows up to 2 agents (2 computers/installs linked at once) and up to 4 free tunnels total. If you unlink and re-claim multiple times without deleting old agents on playit.gg, your account can hit the 2-agent cap.\n\nHow Blaze helps automatically:\nBlaze shares ONE single agent across all servers you create on this PC (so you only ever use 1 agent slot), and automatically creates a dedicated tunnel with its own unique public address for each playit.gg server.\n\nHow to pass or fix the limit if you hit it:\n- Reuse an existing tunnel (Free): If you create more than 4 playit.gg servers and hit the free tunnel limit, Blaze automatically shows a prompt letting you pick an existing tunnel to reuse for the server.\n- Clean up old agents or tunnels (Free): Open https://playit.gg/account/agents or https://playit.gg/account/tunnels in your browser and delete any old entries you no longer use. Slots free up immediately.\n- Upgrade to playit.gg Premium (Paid): Unlocks additional agents, more tunnels, custom domains (play.yourdomain.com), and dedicated IPs.\n- Switch to Port Forwarding (Free alternative): If your router and ISP allow direct port forwarding, there are no agent or tunnel limits at all."
                            }

                            GuideHeadingBlock {
                                heading: "Problems You Might Face (and Quick Fixes)"
                                bodyText: "- Slightly higher ping: Traffic routes through playit.gg's nearest datacenter (usually +15 to +40 ms extra). This is normal for free relays and works smoothly for survival or modded worlds.\n- Browser says 'Agent is offline' right after claiming: Wait 5 to 10 seconds. Blaze automatically starts playitd.exe the moment you approve the claim, and the page updates as soon as it connects.\n- Server goes offline when you close Blaze or sleep your PC: Because the server runs on your own computer, friends can only play while your PC, Blaze Launcher, and the server are running.\n- Windows Defender Firewall prompt: If Windows asks whether to allow Java or playitd.exe, allow access on Private networks.\n- Proximity Voice Chat (Simple Voice Chat / Plasmo Voice): Voice chat uses a separate UDP port (default 24454). You will need an extra UDP tunnel on playit.gg for in-game voice chat to work through playit."
                            }

                            GuideHeadingBlock {
                                heading: "What Blaze Does Automatically Behind the Scenes"
                                bodyText: "- Downloads official signed playitd.exe once into Blaze's local tools folder.\n- Keeps your playit.gg secret strictly on your local computer.\n- Starts playitd.exe automatically whenever you start this server and stops it automatically when the server stops.\n- Binds both the Minecraft server and playitd.exe to a Windows Job Object so neither process can ever stay stuck running in the background after you stop the server or close Blaze."
                            }
                        }

                        // =====================================================
                        // PORT FORWARDING UNIFORM GUIDE
                        // =====================================================
                        ColumnLayout {
                            visible: guideModal.mode === "port_forward"
                            Layout.fillWidth: true
                            spacing: 10

                            // Highlighted Yellow Security Warning Callout
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: pfSecWarnCol.implicitHeight + 24
                                radius: blaze.themeRadiusControl
                                color: "#362A0C"
                                border.color: "#E5B724"
                                border.width: 1

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 4
                                    radius: blaze.isModernTheme ? 2 : 0
                                    color: "#FFD54A"
                                }

                                ColumnLayout {
                                    id: pfSecWarnCol
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 14
                                    anchors.topMargin: 12
                                    anchors.bottomMargin: 12
                                    spacing: 6

                                    Text {
                                        text: "Security Warning: Direct Port Forwarding"
                                        color: "#FFE066"
                                        font.family: blaze.pixelFontFamily
                                        font.pixelSize: 12
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: "Hosting via direct port forwarding exposes your real home public IP address to anyone who connects.\n\n- DDoS Attacks: Your IP can be targeted to knock your home internet offline.\n- Location Exposure: Reveals your ISP and approximate city-level location.\n- Automated Bots: Open ports are routinely swept by scanners looking for unprotected servers to grief.\n\nOnly share your address with people you fully trust (and turn on your server whitelist). If you're playing with strangers or hosting publicly, use playit.gg instead to keep your IP hidden.\n\nDisclaimer: Blaze Launcher and its developers are not responsible or liable for IP exposure, network outages, attacks, or any resulting damages."
                                        textFormat: Text.PlainText
                                        color: "#F7ECCB"
                                        font.family: blaze.uiFontFamily
                                        font.pixelSize: 12
                                        lineHeight: 1.45
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }

                            GuideHeadingBlock {
                                heading: "How Direct Port Forwarding Works"
                                bodyText: "Port forwarding tells your home Wi-Fi router: 'Whenever someone connects to my home internet on TCP port " + guideModal.serverPort + ", send that traffic directly to my PC.'\n\nWhen you start a Port Forwarding server, Blaze Launcher automatically attempts UPnP IGD and NAT-PMP on your router to open TCP port " + guideModal.serverPort + " (plus UDP port 24454 automatically if Simple Voice Chat or Plasmo Voice is installed), fetches your public IP, and checks for ISP CGNAT. When your server stops, Blaze cleanly removes the temporary port mappings."
                            }

                            GuideHeadingBlock {
                                heading: "Manual Router Setup (Only If UPnP / NAT-PMP Is Disabled)"
                                bodyText: "If your router has UPnP and NAT-PMP turned off, Blaze will let you know and display your PC's LAN IPv4 address. To forward manually:\n1. Open your router's admin page in a web browser (usually 192.168.0.1 or 192.168.1.1) and log in.\n2. Open Port Forwarding / Virtual Server / NAT settings and add a new rule:\n   - Protocol: TCP (or TCP/UDP)\n   - External & Internal Port: " + guideModal.serverPort + "\n   - Internal / Local IP: your PC's LAN IPv4 shown in Server Settings -> Network & Ports\n3. Allow Java through Windows Defender Firewall when prompted.\n4. Share <your-public-ip>:" + guideModal.serverPort + " with your friends."
                            }

                            GuideHeadingBlock {
                                heading: "Problems You Might Face"
                                bodyText: "- CGNAT (Very Common): Many modern fiber, 5G/4G mobile hotspot, apartment, and college ISPs share one public IP among many customers. If your ISP uses CGNAT, port forwarding will NOT work — use playit.gg Tunnel instead.\n- Sharing your home IP: Anyone you give the address to sees your home public IP. Only share it with trusted friends.\n- Dynamic IP changes: Your ISP may change your public IP after router restarts, meaning friends will occasionally need the new IP.\n- Voice Chat mods: If you use Simple Voice Chat or Plasmo Voice, also forward UDP port 24454."
                            }

                            GuideHeadingBlock {
                                heading: "Switching to playit.gg Later"
                                bodyText: "If port forwarding does not work on your router or ISP, you do not need to recreate your server. Open Server Settings -> Network & Ports and change your Connection Mode to playit.gg at any time."
                            }
                        }

                        // =====================================================
                        // LOCALHOST ONLY UNIFORM GUIDE
                        // =====================================================
                        ColumnLayout {
                            visible: guideModal.mode === "localhost"
                            Layout.fillWidth: true
                            spacing: 10

                            GuideHeadingBlock {
                                showDivider: false
                                heading: "How Localhost-Only Mode Works"
                                bodyText: "Your server runs completely locally on this computer with no external tunnel and no internet exposure. This is ideal for testing plugins or mods, building privately, or playing solo with server plugins."
                            }

                            GuideHeadingBlock {
                                heading: "How to Join Your Server"
                                bodyText: "- On this same PC: Open Minecraft -> Multiplayer -> Direct Connection -> type localhost:" + guideModal.serverPort + " and join.\n- Friends on the exact same Wi-Fi / LAN: Share your PC's local IPv4 address (like 192.168.1.42:" + guideModal.serverPort + ") and allow Java through Windows Firewall on Private networks.\n- Friends over the internet cannot join until you switch your Connection Mode to playit.gg or Port Forwarding in Server Settings -> Network & Ports."
                            }

                            GuideHeadingBlock {
                                heading: "Making Your Server Public Later"
                                bodyText: "You can turn this private server into a public server anytime without losing your world or plugins — open Server Settings -> Network & Ports and change your Connection Mode to playit.gg or Port Forwarding."
                            }
                        }
                    }
                }
            }

            // Port Forwarding Consent Checkbox (Confirmation Mode Only)
            CheckBox {
                id: pfConsentChk
                visible: guideModal.requiresConsent
                Layout.fillWidth: true
                checked: guideModal.consentChecked
                onToggled: guideModal.consentChecked = checked
                text: "I understand that my home IP will be exposed, accept full responsibility for the risks, and agree that Blaze Launcher is not liable."
                indicator: Rectangle {
                    implicitWidth: 18; implicitHeight: 18
                    y: parent.height / 2 - height / 2
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: pfConsentChk.checked ? blaze.accentColor : blaze.themeBgPopup
                        border.color: pfConsentChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                        border.width: 1
                        Canvas {
                            visible: pfConsentChk.checked
                            anchors.centerIn: parent
                            width: 10; height: 8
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
                    text: pfConsentChk.text
                    leftPadding: pfConsentChk.indicator.width + 8
                    color: blaze.themeTextPrimary
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    verticalAlignment: Text.AlignVCenter
                }
            }

            // Footer Buttons (Confirmation Mode: Use playit.gg Instead [Primary] | Enable Direct Hosting [Warning, disabled until checked])
            RowLayout {
                visible: guideModal.requiresConsent
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                TactileButton {
                    text: "Use playit.gg Instead"
                    variant: "primary"
                    fontSize: 11
                    implicitWidth: 196
                    implicitHeight: 38
                    onClicked: {
                        guideModal.close()
                        guideModal.consentSwitchToPlayit()
                    }
                }

                TactileButton {
                    text: "Enable Direct Hosting"
                    variant: "danger"
                    fontSize: 11
                    implicitWidth: 196
                    implicitHeight: 38
                    enabledButton: guideModal.consentChecked
                    onClicked: {
                        guideModal.close()
                        guideModal.consentConfirmed()
                    }
                }
            }

            // Footer Buttons (Standard Guide Mode)
            RowLayout {
                visible: !guideModal.requiresConsent
                Layout.fillWidth: true
                spacing: 12

                TactileButton {
                    visible: guideModal.mode === "playit"
                    text: "Open playit.gg Agents Dashboard"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openUrl("https://playit.gg/account/agents")
                }

                Item { Layout.fillWidth: true }

                CheckBox {
                    id: neverShowChk
                    visible: guideModal.openedOnCreate
                    checked: guideModal.neverShowAgainChecked
                    onToggled: guideModal.neverShowAgainChecked = checked
                    text: "Never show again"
                    indicator: Rectangle {
                        implicitWidth: 18; implicitHeight: 18
                        y: parent.height / 2 - height / 2
                        color: blaze.themeBgFrame
                        Rectangle {
                            anchors.fill: parent; anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: neverShowChk.checked ? blaze.accentColor : blaze.themeBgPopup
                            border.color: neverShowChk.checked ? blaze.accentSoft : blaze.themeBorderStrong
                            border.width: 1
                            Canvas {
                                visible: neverShowChk.checked
                                anchors.centerIn: parent
                                width: 10; height: 8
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
                        text: neverShowChk.text
                        leftPadding: neverShowChk.indicator.width + 8
                        color: blaze.themeTextSecondary
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                TactileButton {
                    readonly property bool lockedByTimer: guideModal.openedOnCreate && guideModal.countdownRemaining > 0
                    enabledButton: !lockedByTimer
                    text: guideModal.openedOnCreate
                          ? (lockedByTimer ? ("Continue in " + guideModal.countdownRemaining + "s") : "Got It — Open Server")
                          : "Close"
                    variant: guideModal.openedOnCreate ? (lockedByTimer ? "ghost" : "emerald") : "primary"
                    fontSize: 11
                    implicitWidth: guideModal.openedOnCreate ? 196 : 112
                    implicitHeight: 36
                    onClicked: {
                        if (guideModal.openedOnCreate && guideModal.neverShowAgainChecked) {
                            blaze.setHideServerNetworkGuide(true)
                        }
                        guideModal.close()
                    }
                }
            }
        }
    }
}
