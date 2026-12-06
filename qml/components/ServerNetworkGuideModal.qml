import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: guideModal
    anchors.centerIn: Overlay.overlay
    width: Math.min(760, parent ? parent.width - 48 : 760)
    height: Math.min(680, parent ? parent.height - 48 : 680)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    property string mode: "playit" // "playit", "port_forward", "localhost"
    property bool openedOnCreate: false
    property int serverPort: 25565
    property string publicAddress: ""

    function openForMode(targetMode, fromCreate, portNum, pubAddr) {
        mode = (targetMode === "port_forward" || targetMode === "localhost") ? targetMode : "playit"
        openedOnCreate = Boolean(fromCreate)
        serverPort = Number(portNum || blaze.selectedServerConfig.port || 25565)
        publicAddress = pubAddr || blaze.serverTunnelAddress || blaze.selectedServerConfig.playitPublicAddress || ""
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

    component GuideSection: Rectangle {
        id: secCard
        property string heading: ""
        property string badge: ""
        property color badgeColor: blaze.accentSoft
        property string bodyText: ""
        property bool accentLeft: false

        Layout.fillWidth: true
        implicitHeight: secCol.implicitHeight + 24
        color: blaze.themeBgFrame
        radius: blaze.themeRadiusCard

        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgInput
            border.color: secCard.accentLeft ? blaze.accentBorderMuted : blaze.themeBorder
            border.width: 1

            Rectangle {
                visible: secCard.accentLeft
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 3
                color: blaze.accentBright
            }
        }

        ColumnLayout {
            id: secCol
            anchors.fill: parent
            anchors.leftMargin: secCard.accentLeft ? 16 : 14
            anchors.rightMargin: 14
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: secCard.heading
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 12
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }

                Rectangle {
                    visible: secCard.badge.length > 0
                    implicitWidth: badgeTxt.implicitWidth + 12
                    implicitHeight: 18
                    radius: blaze.themeRadiusSmall
                    color: blaze.themeBgPopup
                    border.color: secCard.badgeColor
                    border.width: 1
                    Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        text: secCard.badge
                        color: secCard.badgeColor
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: secCard.bodyText
                textFormat: Text.PlainText
                color: blaze.themeTextSecondary
                font.family: blaze.uiFontFamily
                font.pixelSize: 12
                lineHeight: 1.42
                wrapMode: Text.WordWrap
            }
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
                        text: guideModal.mode === "playit"
                              ? "How playit.gg Public Tunnel Works"
                              : (guideModal.mode === "port_forward"
                                 ? "How Direct Port Forwarding Works"
                                 : "How Localhost-Only Mode Works")
                        color: blaze.themeTextPrimary
                        font.family: blaze.pixelFontFamily
                        font.pixelSize: 16
                    }
                    Text {
                        text: guideModal.openedOnCreate
                              ? "Your server has been created. Here is a plain-English breakdown of how your connection works before you start."
                              : "Plain-English reference for how Blaze Launcher connects your Minecraft server."
                        color: blaze.themeTextMuted
                        font.family: blaze.uiFontFamily
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }

                TactileButton {
                    text: ""
                    iconKind: "close"
                    variant: "ghost"
                    implicitWidth: 34
                    implicitHeight: 34
                    onClicked: guideModal.close()
                }
            }

            // Mode switcher pills so user can read/compare any of the 3 modes
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    text: "playit.gg Tunnel"
                    variant: guideModal.mode === "playit" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: { guideModal.mode = "playit"; guideFlick.contentY = 0 }
                }
                TactileButton {
                    text: "Port Forwarding"
                    variant: guideModal.mode === "port_forward" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: { guideModal.mode = "port_forward"; guideFlick.contentY = 0 }
                }
                TactileButton {
                    text: "Localhost Only"
                    variant: guideModal.mode === "localhost" ? "primary" : "ghost"
                    fontSize: 10
                    implicitHeight: 32
                    onClicked: { guideModal.mode = "localhost"; guideFlick.contentY = 0 }
                }
                Item { Layout.fillWidth: true }
            }

            // Scrollable Plain-English Explanation Body
            Flickable {
                id: guideFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: guideContentCol.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: guideContentCol
                    width: guideFlick.width - 14
                    spacing: 10

                    // =========================================================
                    // MODE 1: PLAYIT.GG FULL PLAIN-ENGLISH GUIDE
                    // =========================================================
                    ColumnLayout {
                        visible: guideModal.mode === "playit"
                        Layout.fillWidth: true
                        spacing: 10

                        // Live address highlight card if already assigned
                        Rectangle {
                            visible: guideModal.publicAddress.length > 0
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
                                    Text { text: "YOUR PUBLIC PLAYIT.GG ADDRESS"; color: "#5CE083"; font.family: blaze.pixelFontFamily; font.pixelSize: 9 }
                                    Text { text: guideModal.publicAddress; color: "#FFFFFF"; font.family: blaze.monoFontFamily; font.pixelSize: 12; font.weight: Font.Bold }
                                }
                                TactileButton {
                                    text: "Copy Address"
                                    variant: "emerald"
                                    fontSize: 10
                                    implicitHeight: 30
                                    onClicked: blaze.copyToClipboard(guideModal.publicAddress)
                                }
                            }
                        }

                        GuideSection {
                            accentLeft: true
                            heading: "1. How playit.gg Works"
                            badge: "OVERVIEW"
                            bodyText: "Normally, your home Wi-Fi router blocks people on the internet from reaching your PC. playit.gg acts like a safe bridge between your computer and your friends.\n\nWhen you turn on the tunnel, Blaze runs the official playit.gg helper program on your PC. That program connects outward to playit.gg's servers and gets you a public Minecraft address (like cool-fox.gl.joinmc.link). When your friends type that address into Minecraft, playit.gg passes their game traffic straight through that bridge to your local server on port " + guideModal.serverPort + "."
                        }

                        GuideSection {
                            heading: "2. Why You Need to Download the playit.gg Agent"
                            badge: "SIGNED BINARY"
                            badgeColor: "#5CE083"
                            bodyText: "A Minecraft server on its own only listens on your own PC (localhost). Something on your computer must stay connected to playit.gg's network to forward player traffic.\n\nBlaze Launcher automatically downloads the official, digitally signed playitd.exe agent from playit.gg's GitHub releases into Blaze's tools folder. There is no separate installer, no admin prompt, and no permanent Windows background service. Blaze automatically stops the agent whenever your server stops or Blaze closes."
                        }

                        GuideSection {
                            heading: "3. Why This Is Safer and Easier Than Port Forwarding"
                            badge: "RECOMMENDED"
                            badgeColor: "#5CE083"
                            bodyText: "- Your real home IP stays hidden: Friends only ever see a playit.gg address, never your home IP address, protecting you from IP leaks and basic DDoS attacks.\n- Zero router configuration: You do not need to log into your router, set up static IPs, or open permanent ports on your home firewall.\n- Works on almost any internet connection: Many ISPs (fiber, 5G/4G hotspots, apartments, college Wi-Fi) use CGNAT, which makes traditional port forwarding impossible. playit.gg works right through it."
                        }

                        GuideSection {
                            heading: "4. Why You Need to Log In / Claim Once"
                            badge: "ONE-TIME STEP"
                            badgeColor: "#FFCA63"
                            bodyText: "The very first time you start a playit.gg tunnel, Blaze shows a claim link (https://playit.gg/claim/...). Clicking it in your browser links your computer's agent to your playit.gg account.\n\nLogging in with a free playit.gg account keeps your public Minecraft address permanent so your friends can save it once and never need a new IP. (You can click 'Continue as Guest' to test quickly, but playit.gg may expire guest tunnels later — a free verified account is strongly recommended.)"
                        }

                        GuideSection {
                            heading: "5. Why Blaze Needs Full Access to the Agent (Agent Key)"
                            badge: "PRIVACY & CONTROL"
                            bodyText: "When you approve the claim link, playit.gg gives Blaze an Agent Key saved locally on your PC (inside Blaze's tools/playit folder). Blaze never sends this key to any third party.\n\nBlaze uses this key strictly so you do not have to configure anything manually on playit.gg's website:\n- Checks if you already have a Minecraft Java tunnel on this PC.\n- Automatically creates a Minecraft Java tunnel if you do not have one yet.\n- Automatically updates the tunnel's local port if you change your server port.\n- Reads your public join address so it appears right inside Blaze.\n\nYou can revoke or unlink this key anytime in Server Settings -> Network & Ports -> Unlink / Reset playit.gg Account, or directly on playit.gg."
                        }

                        GuideSection {
                            heading: "6. How Your Friends Join Your Server"
                            badge: "NO MODS NEEDED FOR FRIENDS"
                            badgeColor: "#5CE083"
                            bodyText: "1. Click Start Server and wait until the server icon border turns green and your PUBLIC address appears.\n2. Click the Copy button next to your public address and send it to your friends.\n3. Your friends open Minecraft (same Minecraft version — plus the same modpack if your server uses mods), click Multiplayer -> Add Server or Direct Connection, paste the address, and join.\n\nYour friends do NOT need playit.gg or Blaze Launcher installed. You (the host) can join using localhost:" + guideModal.serverPort + " for zero lag, or using the same public address."
                        }

                        GuideSection {
                            heading: "7. The 2-Agent & Free Account Limitation (and How to Pass It)"
                            badge: "FREE TIER LIMITS"
                            badgeColor: "#FFCA63"
                            bodyText: "What the limitation is:\nA free playit.gg account allows up to 2 agents (meaning 2 machines/installs linked at once) and up to 4 free tunnels total. If you unlink and re-claim multiple times without removing old agents on playit.gg, your account can hit the 2-agent cap.\n\nHow Blaze helps automatically:\nBlaze shares ONE single agent across all servers you create on this PC and automatically re-points its Minecraft tunnel when you switch servers — so you only ever use 1 agent slot no matter how many servers you make in Blaze.\n\nHow to pass or fix the limit if you hit it:\n- Clean up old agents (Free): Open https://playit.gg/account/agents in your browser and delete any old/offline agents you no longer use. Slots free up immediately.\n- Reuse one tunnel across servers (Free): Since you normally run one local server at a time, keep reusing the same tunnel instead of creating duplicates.\n- Upgrade to playit.gg Premium (Paid): Unlocks additional agents, more tunnels, custom domains (play.yourdomain.com), and dedicated IPs.\n- Switch to Port Forwarding (Free alternative): If your router & ISP allow direct port forwarding, there are no agent or tunnel limits at all."
                        }

                        GuideSection {
                            heading: "8. Problems You Might Face (and Quick Fixes)"
                            badge: "TROUBLESHOOTING"
                            badgeColor: "#FF8A96"
                            bodyText: "- Slightly higher ping: Traffic travels through playit.gg's nearest datacenter (usually +15 to +40 ms extra). This is normal for free relays and completely fine for survival or modded worlds.\n- Browser says 'Agent is offline' right after claiming: Wait 5 to 10 seconds. Blaze automatically starts playitd.exe the moment you approve the claim, and the page updates as soon as it connects.\n- Server goes offline when you close Blaze or sleep your PC: Because the server runs on your own computer, friends can only play while your PC, Blaze Launcher, and the server are running.\n- Windows Defender Firewall prompt: If Windows asks whether to allow Java or playitd.exe, allow access on Private networks.\n- Proximity Voice Chat (Simple Voice Chat / Plasmo Voice): Voice chat uses a separate UDP port (default 24454). You will need an extra UDP tunnel on playit.gg for in-game voice chat to work through playit."
                        }

                        GuideSection {
                            heading: "9. Full Summary of What Blaze Does Automatically"
                            badge: "TRANSPARENCY"
                            bodyText: "- Downloads official signed playitd.exe once into Blaze's local tools folder.\n- Keeps your playit.gg secret strictly on your local computer.\n- Starts playitd.exe automatically when you click Go Public (or on Start Server when Auto-Start is enabled).\n- Binds both the Minecraft server and playitd.exe to a Windows Job Object so neither process can ever stay stuck running in the background after you stop the server or close Blaze."
                        }
                    }

                    // =========================================================
                    // MODE 2: PORT FORWARDING PLAIN-ENGLISH GUIDE
                    // =========================================================
                    ColumnLayout {
                        visible: guideModal.mode === "port_forward"
                        Layout.fillWidth: true
                        spacing: 10

                        GuideSection {
                            accentLeft: true
                            heading: "1. How Direct Port Forwarding Works"
                            badge: "LOWEST PING"
                            badgeColor: "#5CE083"
                            bodyText: "Port forwarding tells your home Wi-Fi router: 'Whenever someone connects to my home internet on TCP port " + guideModal.serverPort + ", send that traffic directly to my PC.'\n\nBecause there is no middleman relay server, your friends connect straight to your computer with the lowest possible ping, no third-party account, and no agent or tunnel limits."
                        }

                        GuideSection {
                            heading: "2. What You Need to Set Up on Your Router"
                            badge: "MANUAL ROUTER STEP"
                            badgeColor: "#FFCA63"
                            bodyText: "1. Find your PC's local IP address (for example 192.168.1.42) by running 'ipconfig' in Command Prompt (look for IPv4 Address).\n2. Open your router's admin page in a web browser (usually 192.168.0.1 or 192.168.1.1) and log in.\n3. Open Port Forwarding / Virtual Server / NAT settings and add a new rule:\n   - Protocol: TCP (or TCP/UDP)\n   - External & Internal Port: " + guideModal.serverPort + "\n   - Internal / Local IP: your PC's local IPv4 address\n4. Allow Java through Windows Defender Firewall when prompted.\n5. Look up your public IP (search 'what is my ip') and share <your-public-ip>:" + guideModal.serverPort + " with your friends."
                        }

                        GuideSection {
                            heading: "3. Problems You Might Face"
                            badge: "THINGS TO KNOW"
                            badgeColor: "#FF8A96"
                            bodyText: "- CGNAT (Very Common): Many modern fiber, 5G/4G mobile hotspot, apartment, and college ISPs share one public IP among many customers. If your ISP uses CGNAT, port forwarding will NOT work — switch to playit.gg Tunnel instead.\n- Sharing your home IP: Anyone you give the address to sees your home public IP. Only share it with trusted friends.\n- Dynamic IP changes: Your ISP may change your public IP after router restarts, meaning friends will occasionally need the new IP.\n- Voice Chat mods: If you use Simple Voice Chat or Plasmo Voice, also forward UDP port 24454."
                        }

                        GuideSection {
                            heading: "4. You Can Switch to playit.gg Anytime"
                            badge: "FLEXIBLE"
                            bodyText: "If port forwarding does not work on your router or ISP, you do not need to recreate your server. Just click 'Go Public (playit.gg)' right next to the server address in the server header at any time."
                        }
                    }

                    // =========================================================
                    // MODE 3: LOCALHOST ONLY PLAIN-ENGLISH GUIDE
                    // =========================================================
                    ColumnLayout {
                        visible: guideModal.mode === "localhost"
                        Layout.fillWidth: true
                        spacing: 10

                        GuideSection {
                            accentLeft: true
                            heading: "1. How Localhost-Only Mode Works"
                            badge: "PRIVATE"
                            badgeColor: blaze.accentSoft
                            bodyText: "Your server runs completely locally on this computer with no external tunnel and no internet exposure. This is ideal for testing plugins/mods, building privately, or playing solo with server plugins."
                        }

                        GuideSection {
                            heading: "2. How to Join Your Server"
                            badge: "CONNECT"
                            badgeColor: "#5CE083"
                            bodyText: "- On this same PC: Open Minecraft -> Multiplayer -> Direct Connection -> type localhost:" + guideModal.serverPort + " and join.\n- Friends on the exact same Wi-Fi / LAN: Share your PC's local IPv4 address (like 192.168.1.42:" + guideModal.serverPort + ") and allow Java through Windows Firewall on Private networks.\n- Friends over the internet cannot join until you either click 'Go Public (playit.gg)' or configure Port Forwarding."
                        }

                        GuideSection {
                            heading: "3. Want Friends to Join Later?"
                            badge: "EASY UPGRADE"
                            bodyText: "You can turn this private server into a public server anytime without losing your world or plugins — just click 'Go Public (playit.gg)' next to the server address or enable Auto-Start in Server Settings -> Network & Ports."
                        }
                    }
                }
            }

            // Footer Buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TactileButton {
                    visible: guideModal.mode === "playit"
                    text: "Open playit.gg Agents Dashboard"
                    variant: "ghost"
                    fontSize: 10
                    implicitHeight: 36
                    onClicked: blaze.openUrl("https://playit.gg/account/agents")
                }

                Item { Layout.fillWidth: true }

                TactileButton {
                    text: guideModal.openedOnCreate ? "Got It — Open Server" : "Close"
                    variant: guideModal.openedOnCreate ? "emerald" : "primary"
                    fontSize: 11
                    implicitWidth: guideModal.openedOnCreate ? 186 : 112
                    implicitHeight: 36
                    onClicked: guideModal.close()
                }
            }
        }
    }
}
