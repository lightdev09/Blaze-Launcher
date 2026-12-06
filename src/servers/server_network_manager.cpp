#include "servers/server_network_manager.h"
#include "core/http_client.h"

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <winhttp.h>
#endif

#include <algorithm>
#include <array>
#include <cctype>
#include <chrono>
#include <cstring>
#include <fstream>
#include <regex>
#include <sstream>

namespace blaze::servers {

namespace {

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string Trim(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

bool ParseIpv4Octets(const std::string& ip, std::array<int, 4>& octets) {
    std::string t = Trim(ip);
    int a = -1, b = -1, c = -1, d = -1;
    char extra = 0;
    if (std::sscanf(t.c_str(), "%d.%d.%d.%d%c", &a, &b, &c, &d, &extra) != 4) return false;
    if (a < 0 || a > 255 || b < 0 || b > 255 || c < 0 || c > 255 || d < 0 || d > 255) return false;
    octets = {a, b, c, d};
    return true;
}

bool IsValidIpv4(const std::string& ip) {
    std::array<int, 4> o{};
    return ParseIpv4Octets(ip, o);
}

bool IsTailscaleRange(const std::string& ip) {
    std::array<int, 4> o{};
    if (!ParseIpv4Octets(ip, o)) return false;
    return o[0] == 100 && o[1] >= 64 && o[1] <= 127;
}

bool IsLoopbackOrLinkLocal(const std::string& ip) {
    std::array<int, 4> o{};
    if (!ParseIpv4Octets(ip, o)) return true;
    if (o[0] == 127 || o[0] == 0) return true;
    if (o[0] == 169 && o[1] == 254) return true;
    return false;
}

#ifdef _WIN32
struct WsaGuard {
    bool ok = false;
    WsaGuard() {
        WSADATA wd{};
        ok = (WSAStartup(MAKEWORD(2, 2), &wd) == 0);
    }
    ~WsaGuard() {
        if (ok) WSACleanup();
    }
};

std::string WideToUtf8(const wchar_t* ws) {
    if (!ws || !*ws) return {};
    int len = WideCharToMultiByte(CP_UTF8, 0, ws, -1, nullptr, 0, nullptr, nullptr);
    if (len <= 1) return {};
    std::string out(static_cast<size_t>(len - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, ws, -1, out.data(), len, nullptr, nullptr);
    return out;
}

std::wstring Utf8ToWide(const std::string& s) {
    if (s.empty()) return {};
    int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
    if (len <= 1) return {};
    std::wstring out(static_cast<size_t>(len - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, out.data(), len);
    return out;
}

std::string ResolveUrl(const std::string& base_url, const std::string& rel) {
    std::string r = Trim(rel);
    if (r.empty()) return {};
    if (Lower(r).rfind("http://", 0) == 0 || Lower(r).rfind("https://", 0) == 0) {
        return r;
    }
    // Extract scheme://host[:port] from base_url
    auto scheme_pos = base_url.find("://");
    if (scheme_pos == std::string::npos) return r;
    auto path_pos = base_url.find('/', scheme_pos + 3);
    std::string origin = (path_pos == std::string::npos) ? base_url : base_url.substr(0, path_pos);
    if (r[0] == '/') return origin + r;
    std::string base_dir = base_url;
    auto last_slash = base_dir.rfind('/');
    if (last_slash != std::string::npos && last_slash > scheme_pos + 2) {
        base_dir = base_dir.substr(0, last_slash + 1);
    } else {
        base_dir = origin + "/";
    }
    return base_dir + r;
}

bool HttpPostSoap(const std::string& url,
                  const std::string& soap_action,
                  const std::string& xml_body,
                  int& out_status,
                  std::string& out_response) {
    out_status = 0;
    out_response.clear();

    std::wstring wurl = Utf8ToWide(url);
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    wchar_t host_buf[256]{};
    wchar_t path_buf[1024]{};
    uc.lpszHostName = host_buf;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path_buf;
    uc.dwUrlPathLength = 1024;
    if (!WinHttpCrackUrl(wurl.c_str(), 0, 0, &uc)) {
        return false;
    }

    HINTERNET hSession = WinHttpOpen(L"BlazeLauncher-UPnP/1.0",
                                     WINHTTP_ACCESS_TYPE_NO_PROXY,
                                     WINHTTP_NO_PROXY_NAME,
                                     WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) return false;
    WinHttpSetTimeouts(hSession, 2500, 2500, 2500, 3000);

    HINTERNET hConnect = WinHttpConnect(hSession, host_buf, uc.nPort, 0);
    if (!hConnect) {
        WinHttpCloseHandle(hSession);
        return false;
    }

    DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
    HINTERNET hRequest = WinHttpOpenRequest(hConnect, L"POST", path_buf,
                                            nullptr, WINHTTP_NO_REFERER,
                                            WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    if (!hRequest) {
        WinHttpCloseHandle(hConnect);
        WinHttpCloseHandle(hSession);
        return false;
    }

    std::wstring hdrs = L"Content-Type: text/xml; charset=\"utf-8\"\r\nSOAPACTION: \"" +
                        Utf8ToWide(soap_action) + L"\"\r\n";

    BOOL sent = WinHttpSendRequest(hRequest,
                                   hdrs.c_str(), static_cast<DWORD>(-1),
                                   const_cast<char*>(xml_body.data()),
                                   static_cast<DWORD>(xml_body.size()),
                                   static_cast<DWORD>(xml_body.size()),
                                   0);
    bool ok = false;
    if (sent && WinHttpReceiveResponse(hRequest, nullptr)) {
        DWORD status_code = 0;
        DWORD status_size = sizeof(status_code);
        WinHttpQueryHeaders(hRequest,
                            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX,
                            &status_code, &status_size, WINHTTP_NO_HEADER_INDEX);
        out_status = static_cast<int>(status_code);

        DWORD avail = 0;
        while (WinHttpQueryDataAvailable(hRequest, &avail) && avail > 0) {
            std::string chunk(avail, '\0');
            DWORD read = 0;
            if (WinHttpReadData(hRequest, chunk.data(), avail, &read) && read > 0) {
                out_response.append(chunk.data(), read);
            } else {
                break;
            }
        }
        ok = (out_status >= 200 && out_status < 300);
    }

    WinHttpCloseHandle(hRequest);
    WinHttpCloseHandle(hConnect);
    WinHttpCloseHandle(hSession);
    return ok;
}

std::string ExtractXmlTagValue(const std::string& xml, const std::string& tag) {
    // Case-insensitive search for <tag>value</tag> or <ns:tag>value</ns:tag>
    std::string low = Lower(xml);
    std::string ltag = Lower(tag);
    size_t pos = 0;
    while (pos < low.size()) {
        auto lt = low.find('<', pos);
        if (lt == std::string::npos) break;
        auto gt = low.find('>', lt + 1);
        if (gt == std::string::npos) break;
        std::string inside = Trim(low.substr(lt + 1, gt - lt - 1));
        if (!inside.empty() && inside[0] != '/') {
            // Strip attributes if present
            auto sp = inside.find_first_of(" \t\r\n");
            std::string name = (sp == std::string::npos) ? inside : inside.substr(0, sp);
            auto colon = name.rfind(':');
            std::string local_name = (colon == std::string::npos) ? name : name.substr(colon + 1);
            if (local_name == ltag) {
                // Find matching closing tag
                size_t close_pos = low.find("</", gt + 1);
                while (close_pos != std::string::npos) {
                    auto close_gt = low.find('>', close_pos + 2);
                    if (close_gt == std::string::npos) break;
                    std::string cname = Trim(low.substr(close_pos + 2, close_gt - close_pos - 2));
                    auto ccolon = cname.rfind(':');
                    std::string clocal = (ccolon == std::string::npos) ? cname : cname.substr(ccolon + 1);
                    if (clocal == ltag) {
                        return Trim(xml.substr(gt + 1, close_pos - (gt + 1)));
                    }
                    close_pos = low.find("</", close_gt + 1);
                }
            }
        }
        pos = gt + 1;
    }
    return {};
}

struct UpnpServiceEndpoint {
    std::string control_url;
    std::string service_type;
};

bool DiscoverUpnpIgd(const std::atomic<bool>& cancel_flag, UpnpServiceEndpoint& out_ep) {
    out_ep = {};
    WsaGuard wsa;
    if (!wsa.ok) return false;

    SOCKET sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock == INVALID_SOCKET) return false;

    DWORD rcv_timeout = 700;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&rcv_timeout), sizeof(rcv_timeout));

    sockaddr_in mcast{};
    mcast.sin_family = AF_INET;
    mcast.sin_port = htons(1900);
    inet_pton(AF_INET, "239.255.255.250", &mcast.sin_addr);

    static const char* kSearchTargets[] = {
        "urn:schemas-upnp-org:device:InternetGatewayDevice:1",
        "urn:schemas-upnp-org:service:WANIPConnection:1",
        "urn:schemas-upnp-org:service:WANPPPConnection:1"
    };

    std::vector<std::string> locations;
    for (const char* st : kSearchTargets) {
        if (cancel_flag.load()) break;
        std::ostringstream req;
        req << "M-SEARCH * HTTP/1.1\r\n"
            << "HOST: 239.255.255.250:1900\r\n"
            << "MAN: \"ssdp:discover\"\r\n"
            << "MX: 2\r\n"
            << "ST: " << st << "\r\n\r\n";
        std::string pkt = req.str();
        sendto(sock, pkt.data(), static_cast<int>(pkt.size()), 0,
               reinterpret_cast<const sockaddr*>(&mcast), sizeof(mcast));

        auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(1100);
        while (std::chrono::steady_clock::now() < deadline && !cancel_flag.load()) {
            char buf[2048]{};
            sockaddr_in from{};
            int from_len = sizeof(from);
            int n = recvfrom(sock, buf, sizeof(buf) - 1, 0, reinterpret_cast<sockaddr*>(&from), &from_len);
            if (n <= 0) break;
            buf[n] = '\0';
            std::istringstream iss(buf);
            std::string line;
            while (std::getline(iss, line)) {
                std::string low_line = Lower(line);
                if (low_line.rfind("location:", 0) == 0) {
                    std::string loc = Trim(line.substr(9));
                    if (!loc.empty() && std::find(locations.begin(), locations.end(), loc) == locations.end()) {
                        locations.push_back(loc);
                    }
                }
            }
            if (!locations.empty()) break;
        }
        if (!locations.empty()) break;
    }

    closesocket(sock);
    if (locations.empty() || cancel_flag.load()) return false;

    static const char* kPreferredServices[] = {
        "urn:schemas-upnp-org:service:WANIPConnection:2",
        "urn:schemas-upnp-org:service:WANIPConnection:1",
        "urn:schemas-upnp-org:service:WANPPPConnection:1"
    };

    for (const std::string& loc : locations) {
        if (cancel_flag.load()) return false;
        auto resp = http::Client::Get(loc);
        if (!resp.Ok() || resp.body.empty()) continue;

        const std::string& xml = resp.body;
        const std::string low_xml = Lower(xml);

        // Scan <service>...</service> blocks
        size_t pos = 0;
        while (pos < low_xml.size()) {
            auto sstart = low_xml.find("<service>", pos);
            if (sstart == std::string::npos) break;
            auto send = low_xml.find("</service>", sstart);
            if (send == std::string::npos) break;
            std::string block = xml.substr(sstart, send - sstart + 10);
            pos = send + 10;

            std::string stype = ExtractXmlTagValue(block, "serviceType");
            std::string ctrl = ExtractXmlTagValue(block, "controlURL");
            if (stype.empty() || ctrl.empty()) continue;

            for (const char* pref : kPreferredServices) {
                if (Lower(stype) == Lower(pref)) {
                    out_ep.service_type = stype;
                    out_ep.control_url = ResolveUrl(loc, ctrl);
                    return true;
                }
            }
        }
    }
    return false;
}

std::string UpnpGetExternalIp(const UpnpServiceEndpoint& ep) {
    std::ostringstream body;
    body << "<?xml version=\"1.0\"?>"
         << "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
         << "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
         << "<s:Body><u:GetExternalIPAddress xmlns:u=\"" << ep.service_type << "\"/>"
         << "</s:Body></s:Envelope>";
    int status = 0;
    std::string resp;
    if (!HttpPostSoap(ep.control_url, ep.service_type + "#GetExternalIPAddress", body.str(), status, resp)) {
        return {};
    }
    std::string ip = ExtractXmlTagValue(resp, "NewExternalIPAddress");
    return IsValidIpv4(ip) ? ip : std::string{};
}

bool UpnpAddPortMapping(const UpnpServiceEndpoint& ep,
                        int port,
                        const std::string& protocol,
                        const std::string& internal_ip,
                        const std::string& description) {
    auto try_lease = [&](int lease_seconds) -> bool {
        std::ostringstream body;
        body << "<?xml version=\"1.0\"?>"
             << "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
             << "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
             << "<s:Body><u:AddPortMapping xmlns:u=\"" << ep.service_type << "\">"
             << "<NewRemoteHost></NewRemoteHost>"
             << "<NewExternalPort>" << port << "</NewExternalPort>"
             << "<NewProtocol>" << protocol << "</NewProtocol>"
             << "<NewInternalPort>" << port << "</NewInternalPort>"
             << "<NewInternalClient>" << internal_ip << "</NewInternalClient>"
             << "<NewEnabled>1</NewEnabled>"
             << "<NewPortMappingDescription>" << description << "</NewPortMappingDescription>"
             << "<NewLeaseDuration>" << lease_seconds << "</NewLeaseDuration>"
             << "</u:AddPortMapping></s:Body></s:Envelope>";
        int status = 0;
        std::string resp;
        return HttpPostSoap(ep.control_url, ep.service_type + "#AddPortMapping", body.str(), status, resp);
    };
    // Try permanent lease first (0); some routers only allow finite lease durations (e.g. 3600s)
    if (try_lease(0)) return true;
    return try_lease(3600);
}

void UpnpDeletePortMapping(const PortForwardMapping& m) {
    if (m.control_url.empty() || m.service_type.empty() || m.external_port <= 0) return;
    std::ostringstream body;
    body << "<?xml version=\"1.0\"?>"
         << "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
         << "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
         << "<s:Body><u:DeletePortMapping xmlns:u=\"" << m.service_type << "\">"
         << "<NewRemoteHost></NewRemoteHost>"
         << "<NewExternalPort>" << m.external_port << "</NewExternalPort>"
         << "<NewProtocol>" << m.protocol << "</NewProtocol>"
         << "</u:DeletePortMapping></s:Body></s:Envelope>";
    int status = 0;
    std::string resp;
    HttpPostSoap(m.control_url, m.service_type + "#DeletePortMapping", body.str(), status, resp);
}

bool NatPmpGetExternalIp(const std::string& gateway_ip, std::string& out_ip) {
    out_ip.clear();
    if (!IsValidIpv4(gateway_ip)) return false;
    WsaGuard wsa;
    if (!wsa.ok) return false;

    SOCKET sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock == INVALID_SOCKET) return false;

    DWORD timeout = 800;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof(timeout));

    sockaddr_in gw{};
    gw.sin_family = AF_INET;
    gw.sin_port = htons(5351);
    inet_pton(AF_INET, gateway_ip.c_str(), &gw.sin_addr);

    uint8_t req[2] = {0, 0}; // Version 0, Opcode 0 (External Address Request)
    sendto(sock, reinterpret_cast<const char*>(req), sizeof(req), 0,
           reinterpret_cast<const sockaddr*>(&gw), sizeof(gw));

    uint8_t resp[16]{};
    int n = recv(sock, reinterpret_cast<char*>(resp), sizeof(resp), 0);
    closesocket(sock);

    if (n >= 12 && resp[0] == 0 && resp[1] == 128 && resp[2] == 0 && resp[3] == 0) {
        char ip_buf[32]{};
        std::snprintf(ip_buf, sizeof(ip_buf), "%u.%u.%u.%u", resp[8], resp[9], resp[10], resp[11]);
        out_ip = ip_buf;
        return true;
    }
    return false;
}

bool NatPmpMapPort(const std::string& gateway_ip, int port, bool is_tcp, uint32_t lifetime_sec) {
    if (!IsValidIpv4(gateway_ip) || port <= 0 || port > 65535) return false;
    WsaGuard wsa;
    if (!wsa.ok) return false;

    SOCKET sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock == INVALID_SOCKET) return false;

    DWORD timeout = 800;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof(timeout));

    sockaddr_in gw{};
    gw.sin_family = AF_INET;
    gw.sin_port = htons(5351);
    inet_pton(AF_INET, gateway_ip.c_str(), &gw.sin_addr);

    uint8_t req[12]{};
    req[0] = 0;                // Version 0
    req[1] = is_tcp ? 2 : 1;   // Opcode 2 = TCP, 1 = UDP
    req[2] = 0; req[3] = 0;    // Reserved
    uint16_t p_be = htons(static_cast<uint16_t>(port));
    std::memcpy(req + 4, &p_be, 2); // Internal port
    std::memcpy(req + 6, &p_be, 2); // Requested external port
    uint32_t lt_be = htonl(lifetime_sec);
    std::memcpy(req + 8, &lt_be, 4);

    sendto(sock, reinterpret_cast<const char*>(req), sizeof(req), 0,
           reinterpret_cast<const sockaddr*>(&gw), sizeof(gw));

    uint8_t resp[16]{};
    int n = recv(sock, reinterpret_cast<char*>(resp), sizeof(resp), 0);
    closesocket(sock);

    const uint8_t expected_op = static_cast<uint8_t>(128 + (is_tcp ? 2 : 1));
    return (n >= 16 && resp[0] == 0 && resp[1] == expected_op && resp[2] == 0 && resp[3] == 0);
}
#endif

int ParseSimpleVoiceChatPort(const std::filesystem::path& props_file) {
    std::ifstream ifs(props_file);
    if (!ifs) return 24454;
    std::string line;
    while (std::getline(ifs, line)) {
        std::string t = Trim(line);
        if (t.empty() || t[0] == '#') continue;
        auto eq = t.find('=');
        if (eq == std::string::npos) continue;
        if (Lower(Trim(t.substr(0, eq))) == "port") {
            try {
                int p = std::stoi(Trim(t.substr(eq + 1)));
                if (p >= 1024 && p <= 65535) return p;
            } catch (...) {}
        }
    }
    return 24454;
}

int ParsePlasmoVoicePort(const std::filesystem::path& toml_file) {
    std::ifstream ifs(toml_file);
    if (!ifs) return 24454;
    std::string line;
    bool in_host = false;
    while (std::getline(ifs, line)) {
        std::string t = Trim(line);
        if (t.empty() || t[0] == '#') continue;
        if (t[0] == '[') {
            in_host = (Lower(t).find("host") != std::string::npos);
            continue;
        }
        if (in_host) {
            auto eq = t.find('=');
            if (eq == std::string::npos) continue;
            if (Lower(Trim(t.substr(0, eq))) == "port") {
                try {
                    int p = std::stoi(Trim(t.substr(eq + 1)));
                    if (p >= 1024 && p <= 65535) return p;
                } catch (...) {}
            }
        }
    }
    return 24454;
}

} // namespace

bool ServerNetworkManager::IsCgnatOrPrivateIpv4(const std::string& ip) {
    std::array<int, 4> o{};
    if (!ParseIpv4Octets(ip, o)) return false;
    // RFC 6598 Shared Address Space (CGNAT): 100.64.0.0/10
    if (o[0] == 100 && o[1] >= 64 && o[1] <= 127) return true;
    // RFC 1918 Private ranges (double NAT / ISP private WAN)
    if (o[0] == 10) return true;
    if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return true;
    if (o[0] == 192 && o[1] == 168) return true;
    return false;
}

LocalNetworkInfo ServerNetworkManager::DetectLocalNetworkInfo() {
    LocalNetworkInfo info;
#ifdef _WIN32
    ULONG buf_len = 16384;
    std::vector<uint8_t> buf(buf_len);
    ULONG flags = GAA_FLAG_INCLUDE_GATEWAYS | GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
    ULONG ret = GetAdaptersAddresses(AF_INET, flags, nullptr, reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()), &buf_len);
    if (ret == ERROR_BUFFER_OVERFLOW) {
        buf.resize(buf_len);
        ret = GetAdaptersAddresses(AF_INET, flags, nullptr, reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()), &buf_len);
    }

    int best_score = -1;
    if (ret == NO_ERROR) {
        for (PIP_ADAPTER_ADDRESSES aa = reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()); aa != nullptr; aa = aa->Next) {
            if (aa->OperStatus != IfOperStatusUp) continue;
            if (aa->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;

            std::string fname = Lower(WideToUtf8(aa->FriendlyName));
            std::string desc = Lower(WideToUtf8(aa->Description));
            const bool is_tailscale = (fname.find("tailscale") != std::string::npos || desc.find("tailscale") != std::string::npos);
            const bool is_virtual = (fname.find("vethernet") != std::string::npos ||
                                     fname.find("wsl") != std::string::npos ||
                                     fname.find("docker") != std::string::npos ||
                                     desc.find("virtual") != std::string::npos ||
                                     desc.find("vmware") != std::string::npos ||
                                     desc.find("virtualbox") != std::string::npos ||
                                     desc.find("hyper-v") != std::string::npos ||
                                     desc.find("zerotier") != std::string::npos ||
                                     desc.find("radmin") != std::string::npos ||
                                     desc.find("hamachi") != std::string::npos);

            std::string adapter_ip;
            for (PIP_ADAPTER_UNICAST_ADDRESS ua = aa->FirstUnicastAddress; ua != nullptr; ua = ua->Next) {
                if (!ua->Address.lpSockaddr || ua->Address.lpSockaddr->sa_family != AF_INET) continue;
                char ip_str[INET_ADDRSTRLEN]{};
                auto* sin = reinterpret_cast<sockaddr_in*>(ua->Address.lpSockaddr);
                if (inet_ntop(AF_INET, &sin->sin_addr, ip_str, sizeof(ip_str))) {
                    std::string candidate = ip_str;
                    if (!IsLoopbackOrLinkLocal(candidate)) {
                        adapter_ip = candidate;
                        break;
                    }
                }
            }
            if (adapter_ip.empty()) continue;

            if (is_tailscale && IsTailscaleRange(adapter_ip)) {
                if (info.tailscale_ip.empty()) info.tailscale_ip = adapter_ip;
                continue;
            }

            std::string adapter_gw;
            for (PIP_ADAPTER_GATEWAY_ADDRESS_LH ga = aa->FirstGatewayAddress; ga != nullptr; ga = ga->Next) {
                if (!ga->Address.lpSockaddr || ga->Address.lpSockaddr->sa_family != AF_INET) continue;
                char gw_str[INET_ADDRSTRLEN]{};
                auto* sin = reinterpret_cast<sockaddr_in*>(ga->Address.lpSockaddr);
                if (inet_ntop(AF_INET, &sin->sin_addr, gw_str, sizeof(gw_str))) {
                    std::string candidate = gw_str;
                    if (!IsLoopbackOrLinkLocal(candidate)) {
                        adapter_gw = candidate;
                        break;
                    }
                }
            }

            int score = 0;
            if (!adapter_gw.empty()) score += 100;
            if (!is_virtual) score += 50;
            if (aa->IfType == IF_TYPE_ETHERNET_CSMACD || aa->IfType == IF_TYPE_IEEE80211) score += 25;
            if (score > best_score) {
                best_score = score;
                info.lan_ip = adapter_ip;
                info.gateway_ip = adapter_gw;
            }
        }
    }

    // Fallback via UDP socket route check if no adapter matched
    if (info.lan_ip.empty()) {
        WsaGuard wsa;
        if (wsa.ok) {
            SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
            if (s != INVALID_SOCKET) {
                sockaddr_in dst{};
                dst.sin_family = AF_INET;
                dst.sin_port = htons(80);
                inet_pton(AF_INET, "1.1.1.1", &dst.sin_addr);
                if (connect(s, reinterpret_cast<const sockaddr*>(&dst), sizeof(dst)) == 0) {
                    sockaddr_in local{};
                    int llen = sizeof(local);
                    if (getsockname(s, reinterpret_cast<sockaddr*>(&local), &llen) == 0) {
                        char buf_ip[INET_ADDRSTRLEN]{};
                        if (inet_ntop(AF_INET, &local.sin_addr, buf_ip, sizeof(buf_ip))) {
                            std::string c = buf_ip;
                            if (!IsLoopbackOrLinkLocal(c)) info.lan_ip = c;
                        }
                    }
                }
                closesocket(s);
            }
        }
    }
#endif
    return info;
}

std::string ServerNetworkManager::FetchPublicIpv4() {
    static const char* kEndpoints[] = {
        "https://api.ipify.org",
        "https://ipv4.icanhazip.com",
        "https://checkip.amazonaws.com"
    };
    for (const char* url : kEndpoints) {
        auto resp = http::Client::Get(url);
        if (resp.Ok()) {
            std::string ip = Trim(resp.body);
            if (IsValidIpv4(ip)) return ip;
        }
    }
    return {};
}

VoiceChatInfo ServerNetworkManager::DetectVoiceChatConfig(const std::filesystem::path& server_dir) {
    VoiceChatInfo info;
    std::error_code ec;
    const std::filesystem::path scan_dirs[2] = {server_dir / "plugins", server_dir / "mods"};
    for (const auto& dir : scan_dirs) {
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fname = Lower(entry.path().filename().string());
            if (fname.size() < 4 || fname.substr(fname.size() - 4) != ".jar") continue;
            if (fname.find("voicechat") != std::string::npos || fname.find("simple-voice") != std::string::npos) {
                info.detected = true;
                info.plugin_name = "Simple Voice Chat";
                auto p1 = server_dir / "plugins" / "voicechat" / "voicechat-server.properties";
                auto p2 = server_dir / "config" / "voicechat" / "voicechat-server.properties";
                if (std::filesystem::exists(p1, ec)) info.udp_port = ParseSimpleVoiceChatPort(p1);
                else if (std::filesystem::exists(p2, ec)) info.udp_port = ParseSimpleVoiceChatPort(p2);
                else info.udp_port = 24454;
                return info;
            }
            if (fname.find("plasmovoice") != std::string::npos || fname.find("plasmo-voice") != std::string::npos) {
                info.detected = true;
                info.plugin_name = "Plasmo Voice";
                auto p1 = server_dir / "plugins" / "PlasmoVoice" / "config.toml";
                auto p2 = server_dir / "config" / "plasmovoice" / "config.toml";
                if (std::filesystem::exists(p1, ec)) info.udp_port = ParsePlasmoVoicePort(p1);
                else if (std::filesystem::exists(p2, ec)) info.udp_port = ParsePlasmoVoicePort(p2);
                else info.udp_port = 24454;
                return info;
            }
        }
    }
    return info;
}

PortForwardResult ServerNetworkManager::OpenPortForwarding(int mc_port,
                                                           int voice_udp_port,
                                                           const std::string& voice_plugin_name,
                                                           const std::atomic<bool>& cancel_flag,
                                                           NetworkStatusCallback on_status) {
    PortForwardResult res;
    res.voice_udp_port = voice_udp_port;
    res.voice_plugin_name = voice_plugin_name;

    if (on_status) on_status("Detecting LAN & public IP...");
    auto local = DetectLocalNetworkInfo();
    res.lan_ip = local.lan_ip;
    res.gateway_ip = local.gateway_ip;
    if (cancel_flag.load()) return res;

    res.public_ip = FetchPublicIpv4();
    if (cancel_flag.load()) return res;

#ifdef _WIN32
    // 1. Try UPnP IGD first
    if (!res.lan_ip.empty()) {
        if (on_status) on_status("Discovering router UPnP IGD...");
        UpnpServiceEndpoint ep;
        if (DiscoverUpnpIgd(cancel_flag, ep)) {
            res.router_wan_ip = UpnpGetExternalIp(ep);
            if (on_status) on_status("Forwarding TCP port " + std::to_string(mc_port) + " via UPnP...");
            if (UpnpAddPortMapping(ep, mc_port, "TCP", res.lan_ip, "Blaze Launcher Minecraft")) {
                res.mapped = true;
                res.method = "upnp";
                PortForwardMapping m;
                m.protocol = "TCP";
                m.external_port = mc_port;
                m.internal_port = mc_port;
                m.internal_ip = res.lan_ip;
                m.method = "upnp";
                m.control_url = ep.control_url;
                m.service_type = ep.service_type;
                res.active_mappings.push_back(std::move(m));

                if (voice_udp_port >= 1024 && voice_udp_port <= 65535) {
                    if (on_status) on_status("Forwarding Voice Chat UDP port " + std::to_string(voice_udp_port) + " via UPnP...");
                    if (UpnpAddPortMapping(ep, voice_udp_port, "UDP", res.lan_ip, "Blaze Launcher Voice Chat")) {
                        res.voice_udp_mapped = true;
                        PortForwardMapping vm;
                        vm.protocol = "UDP";
                        vm.external_port = voice_udp_port;
                        vm.internal_port = voice_udp_port;
                        vm.internal_ip = res.lan_ip;
                        vm.method = "upnp";
                        vm.control_url = ep.control_url;
                        vm.service_type = ep.service_type;
                        res.active_mappings.push_back(std::move(vm));
                    }
                }
            }
        }
    }

    // 2. Fallback to NAT-PMP on default gateway if UPnP didn't map
    if (!res.mapped && !res.gateway_ip.empty() && !cancel_flag.load()) {
        if (on_status) on_status("Trying NAT-PMP on router (" + res.gateway_ip + ")...");
        std::string pmp_wan;
        if (NatPmpGetExternalIp(res.gateway_ip, pmp_wan) && res.router_wan_ip.empty()) {
            res.router_wan_ip = pmp_wan;
        }
        if (NatPmpMapPort(res.gateway_ip, mc_port, /*is_tcp=*/true, 3600)) {
            res.mapped = true;
            res.method = "natpmp";
            PortForwardMapping m;
            m.protocol = "TCP";
            m.external_port = mc_port;
            m.internal_port = mc_port;
            m.internal_ip = res.lan_ip;
            m.method = "natpmp";
            m.gateway_ip = res.gateway_ip;
            res.active_mappings.push_back(std::move(m));

            if (voice_udp_port >= 1024 && voice_udp_port <= 65535) {
                if (NatPmpMapPort(res.gateway_ip, voice_udp_port, /*is_tcp=*/false, 3600)) {
                    res.voice_udp_mapped = true;
                    PortForwardMapping vm;
                    vm.protocol = "UDP";
                    vm.external_port = voice_udp_port;
                    vm.internal_port = voice_udp_port;
                    vm.internal_ip = res.lan_ip;
                    vm.method = "natpmp";
                    vm.gateway_ip = res.gateway_ip;
                    res.active_mappings.push_back(std::move(vm));
                }
            }
        }
    }
#endif

    // 3. CGNAT Detection (comparing router WAN IP with observed internet Public IP)
    if (!res.router_wan_ip.empty()) {
        if (IsCgnatOrPrivateIpv4(res.router_wan_ip)) {
            res.cgnat_detected = true;
            res.cgnat_reason = "Your router's WAN IP (" + res.router_wan_ip +
                               ") is a private/CGNAT address instead of your public internet IP" +
                               (res.public_ip.empty() ? "." : (" (" + res.public_ip + ").")) +
                               " Friends outside your home network cannot reach direct port forwarding behind CGNAT — switch to playit.gg instead.";
        } else if (!res.public_ip.empty() && res.router_wan_ip != res.public_ip) {
            res.cgnat_detected = true;
            res.cgnat_reason = "Your router's WAN IP (" + res.router_wan_ip +
                               ") does not match your public internet IP (" + res.public_ip +
                               "), indicating ISP CGNAT or double NAT. Switch to playit.gg so friends can join without router issues.";
        }
    }

    if (!res.mapped && !res.cgnat_detected) {
        res.error = "Your router did not respond to automatic UPnP or NAT-PMP port forwarding. "
                    "Forward TCP port " + std::to_string(mc_port) +
                    (res.lan_ip.empty() ? "" : (" to " + res.lan_ip)) +
                    (voice_udp_port > 0 ? (" (and UDP port " + std::to_string(voice_udp_port) + " for " + voice_plugin_name + ")") : "") +
                    " manually in your router settings, or switch to playit.gg.";
    }

    return res;
}

void ServerNetworkManager::ClosePortForwarding(const std::vector<PortForwardMapping>& mappings) {
#ifdef _WIN32
    for (const auto& m : mappings) {
        if (m.method == "upnp") {
            UpnpDeletePortMapping(m);
        } else if (m.method == "natpmp") {
            NatPmpMapPort(m.gateway_ip, m.external_port, m.protocol == "TCP", 0);
        }
    }
#else
    (void)mappings;
#endif
}

} // namespace blaze::servers
