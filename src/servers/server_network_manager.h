#pragma once

#include <atomic>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::servers {

struct LocalNetworkInfo {
    std::string lan_ip;
    std::string gateway_ip;
    std::string tailscale_ip;
};

struct VoiceChatInfo {
    bool detected = false;
    std::string plugin_name; // "Simple Voice Chat" or "Plasmo Voice"
    int udp_port = 0;        // Usually 24454
};

struct PortForwardMapping {
    std::string protocol;     // "TCP" or "UDP"
    int external_port = 0;
    int internal_port = 0;
    std::string internal_ip;
    std::string method;       // "upnp" or "natpmp"
    std::string control_url;  // UPnP SOAP control URL
    std::string service_type; // UPnP serviceType
    std::string gateway_ip;   // NAT-PMP gateway IP
};

struct PortForwardResult {
    bool mapped = false;
    std::string method;       // "upnp", "natpmp", or ""
    std::string lan_ip;
    std::string gateway_ip;
    std::string router_wan_ip;
    std::string public_ip;
    bool cgnat_detected = false;
    std::string cgnat_reason;
    bool voice_udp_mapped = false;
    int voice_udp_port = 0;
    std::string voice_plugin_name;
    std::string error;
    std::vector<PortForwardMapping> active_mappings;
};

using NetworkStatusCallback = std::function<void(const std::string& status)>;

class ServerNetworkManager {
public:
    // Detects primary LAN IPv4, default gateway IPv4, and optional Tailscale IPv4 (100.64.0.0/10)
    static LocalNetworkInfo DetectLocalNetworkInfo();

    // Queries public IPv4 via HTTPS (ipify / icanhazip / amazonaws fallback)
    static std::string FetchPublicIpv4();

    // Scans <server_dir>/plugins and <server_dir>/mods for Simple Voice Chat or Plasmo Voice
    // and reads the configured UDP port (default 24454)
    static VoiceChatInfo DetectVoiceChatConfig(const std::filesystem::path& server_dir);

    // Checks whether an IPv4 address lies in RFC 6598 (100.64.0.0/10) or RFC 1918 private space
    static bool IsCgnatOrPrivateIpv4(const std::string& ip);

    // Attempts UPnP IGD first, then NAT-PMP fallback to forward TCP <mc_port> (and optional UDP <voice_udp_port>).
    // Also queries external public IP and compares with router WAN IP to detect CGNAT automatically.
    static PortForwardResult OpenPortForwarding(int mc_port,
                                                int voice_udp_port,
                                                const std::string& voice_plugin_name,
                                                const std::atomic<bool>& cancel_flag,
                                                NetworkStatusCallback on_status);

    // Releases all previously created UPnP / NAT-PMP port mappings cleanly
    static void ClosePortForwarding(const std::vector<PortForwardMapping>& mappings);
};

} // namespace blaze::servers
