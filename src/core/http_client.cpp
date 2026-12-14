#include <QSaveFile>
#include <QCryptographicHash>
#include "core/http_client.h"
#include "core/paths.h"

#include <array>
#include <cstdio>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <winhttp.h>
#endif

namespace blaze::http {

namespace {

#ifdef _WIN32
struct WinHttpHandle {
    HINTERNET h = nullptr;
    WinHttpHandle() = default;
    explicit WinHttpHandle(HINTERNET handle) : h(handle) {}
    ~WinHttpHandle() {
        if (h) WinHttpCloseHandle(h);
    }
    WinHttpHandle(const WinHttpHandle&) = delete;
    WinHttpHandle& operator=(const WinHttpHandle&) = delete;
    explicit operator bool() const { return h != nullptr; }
};

std::string LastWinError(const char* step) {
    DWORD err = GetLastError();
    std::ostringstream oss;
    oss << step << " failed (WinHTTP error " << err << ")";
    return oss.str();
}

struct ParsedUrl {
    bool is_https = true;
    std::wstring host;
    INTERNET_PORT port = INTERNET_DEFAULT_HTTPS_PORT;
    std::wstring path_and_query;
};

bool CrackUrl(const std::string& url, ParsedUrl& out, std::string& err) {
    std::wstring wurl = paths::Utf8ToWide(url);
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);

    std::vector<wchar_t> host_buf(512, L'\0');
    std::vector<wchar_t> path_buf(4096, L'\0');
    std::vector<wchar_t> extra_buf(4096, L'\0');

    uc.lpszHostName = host_buf.data();
    uc.dwHostNameLength = static_cast<DWORD>(host_buf.size());
    uc.lpszUrlPath = path_buf.data();
    uc.dwUrlPathLength = static_cast<DWORD>(path_buf.size());
    uc.lpszExtraInfo = extra_buf.data();
    uc.dwExtraInfoLength = static_cast<DWORD>(extra_buf.size());

    if (!WinHttpCrackUrl(wurl.c_str(), static_cast<DWORD>(wurl.size()), 0, &uc)) {
        err = LastWinError("WinHttpCrackUrl");
        return false;
    }

    out.is_https = (uc.nScheme == INTERNET_SCHEME_HTTPS);
    out.host.assign(uc.lpszHostName, uc.dwHostNameLength);
    out.port = uc.nPort;
    out.path_and_query.assign(uc.lpszUrlPath, uc.dwUrlPathLength);
    if (uc.dwExtraInfoLength > 0) {
        out.path_and_query.append(uc.lpszExtraInfo, uc.dwExtraInfoLength);
    }
    if (out.path_and_query.empty()) {
        out.path_and_query = L"/";
    }
    return true;
}

// File lengths and digests describe the downloaded bytes. Only negotiate
// automatic content decoding on the separate API session.
template<bool Decode = true>
HINTERNET SharedSession() {
    static WinHttpHandle session = []() {
#ifdef WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY
        DWORD access_type = WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY;
#else
        DWORD access_type = WINHTTP_ACCESS_TYPE_DEFAULT_PROXY;
#endif
        HINTERNET h = WinHttpOpen(L"BlazeLauncher/0.2.0 (Windows NT; BlazeLauncher)",
                                  access_type,
                                  WINHTTP_NO_PROXY_NAME,
                                  WINHTTP_NO_PROXY_BYPASS,
                                  0);
        if (h) {
            WinHttpSetTimeouts(h, 15000, 15000, 30000, 60000);
            DWORD redirect_policy = WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS;
            WinHttpSetOption(h, WINHTTP_OPTION_REDIRECT_POLICY, &redirect_policy, sizeof(redirect_policy));
            DWORD max_conns = 16;
            WinHttpSetOption(h, WINHTTP_OPTION_MAX_CONNS_PER_SERVER, &max_conns, sizeof(max_conns));
#ifdef WINHTTP_OPTION_DECOMPRESSION
            if constexpr (Decode) {
                DWORD decomp = WINHTTP_DECOMPRESSION_FLAG_ALL;
                WinHttpSetOption(h, WINHTTP_OPTION_DECOMPRESSION, &decomp, sizeof(decomp));
            }
#endif
#if defined(WINHTTP_OPTION_ENABLE_HTTP_PROTOCOL) && defined(WINHTTP_PROTOCOL_FLAG_HTTP2)
            DWORD http2 = WINHTTP_PROTOCOL_FLAG_HTTP2;
            WinHttpSetOption(h, WINHTTP_OPTION_ENABLE_HTTP_PROTOCOL, &http2, sizeof(http2));
#endif
        }
        return WinHttpHandle(h);
    }();
    return session.h;
}

Response PerformRequest(const std::wstring& method,
                        const std::string& url,
                        const std::string& body,
                        const std::map<std::string, std::string>& headers) {
    Response resp;
    HINTERNET session = SharedSession();
    if (!session) {
        resp.error = "Failed to initialize WinHTTP session";
        return resp;
    }

    ParsedUrl parsed;
    if (!CrackUrl(url, parsed, resp.error)) {
        return resp;
    }

    WinHttpHandle conn(WinHttpConnect(session, parsed.host.c_str(), parsed.port, 0));
    if (!conn) {
        resp.error = LastWinError("WinHttpConnect");
        return resp;
    }

    DWORD flags = parsed.is_https ? WINHTTP_FLAG_SECURE : 0;
    WinHttpHandle req(WinHttpOpenRequest(conn.h,
                                         method.c_str(),
                                         parsed.path_and_query.c_str(),
                                         nullptr,
                                         WINHTTP_NO_REFERER,
                                         WINHTTP_DEFAULT_ACCEPT_TYPES,
                                         flags));
    if (!req) {
        resp.error = LastWinError("WinHttpOpenRequest");
        return resp;
    }

    std::wstring header_block;
    for (const auto& [k, v] : headers) {
        header_block += paths::Utf8ToWide(k + ": " + v + "\r\n");
    }

    BOOL sent = WinHttpSendRequest(
        req.h,
        header_block.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : header_block.c_str(),
        header_block.empty() ? 0 : static_cast<DWORD>(header_block.size()),
        body.empty() ? WINHTTP_NO_REQUEST_DATA : const_cast<char*>(body.data()),
        static_cast<DWORD>(body.size()),
        static_cast<DWORD>(body.size()),
        0);

    if (!sent) {
        resp.error = LastWinError("WinHttpSendRequest");
        return resp;
    }

    if (!WinHttpReceiveResponse(req.h, nullptr)) {
        resp.error = LastWinError("WinHttpReceiveResponse");
        return resp;
    }

    DWORD status_code = 0;
    DWORD status_size = sizeof(status_code);
    WinHttpQueryHeaders(req.h,
                        WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                        WINHTTP_HEADER_NAME_BY_INDEX,
                        &status_code,
                        &status_size,
                        WINHTTP_NO_HEADER_INDEX);
    resp.status_code = static_cast<int>(status_code);

    std::array<char, 16384> buf{};
    for (;;) {
        DWORD avail = 0;
        if (!WinHttpQueryDataAvailable(req.h, &avail)) {
            resp.error = LastWinError("WinHttpQueryDataAvailable");
            return resp;
        }
        if (avail == 0) break;
        while (avail > 0) {
            DWORD to_read = (avail < buf.size()) ? avail : static_cast<DWORD>(buf.size());
            DWORD read = 0;
            if (!WinHttpReadData(req.h, buf.data(), to_read, &read)) {
                resp.error = LastWinError("WinHttpReadData");
                return resp;
            }
            if (read == 0) break;
            resp.body.append(buf.data(), read);
            avail -= read;
        }
    }

    return resp;
}
#endif

} // namespace

std::string Client::UrlEncode(const std::string& value) {
    std::ostringstream escaped;
    escaped.fill('0');
    escaped << std::hex << std::uppercase;
    for (unsigned char c : value) {
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') {
            escaped << static_cast<char>(c);
        } else {
            escaped << '%' << std::setw(2) << static_cast<int>(c);
        }
    }
    return escaped.str();
}

Response Client::Get(const std::string& url, const std::map<std::string, std::string>& headers) {
#ifdef _WIN32
    return PerformRequest(L"GET", url, {}, headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::PostJson(const std::string& url,
                          const std::string& json_body,
                          const std::map<std::string, std::string>& headers) {
    auto all_headers = headers;
    all_headers["Content-Type"] = "application/json";
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"POST", url, json_body, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::PutJson(const std::string& url,
                         const std::string& json_body,
                         const std::map<std::string, std::string>& headers) {
    auto all_headers = headers;
    all_headers["Content-Type"] = "application/json";
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"PUT", url, json_body, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::PatchJson(const std::string& url,
                           const std::string& json_body,
                           const std::map<std::string, std::string>& headers) {
    auto all_headers = headers;
    all_headers["Content-Type"] = "application/json";
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"PATCH", url, json_body, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::Delete(const std::string& url,
                        const std::map<std::string, std::string>& headers) {
    auto all_headers = headers;
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"DELETE", url, {}, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::PostForm(const std::string& url,
                          const std::map<std::string, std::string>& form_fields,
                          const std::map<std::string, std::string>& headers) {
    std::string body;
    bool first = true;
    for (const auto& [k, v] : form_fields) {
        if (!first) body.push_back('&');
        first = false;
        body += UrlEncode(k) + "=" + UrlEncode(v);
    }
    auto all_headers = headers;
    all_headers["Content-Type"] = "application/x-www-form-urlencoded";
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"POST", url, body, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

Response Client::PostMultipart(const std::string& url,
                               const std::map<std::string, std::string>& fields,
                               const std::string& file_field_name,
                               const std::string& file_name,
                               const std::string& file_content_type,
                               const std::vector<uint8_t>& file_bytes,
                               const std::map<std::string, std::string>& headers) {
    const std::string boundary = "----BlazeLauncherBoundary7MA4YWxkTrZu0gW";
    std::string body;
    for (const auto& [k, v] : fields) {
        body += "--" + boundary + "\r\n";
        body += "Content-Disposition: form-data; name=\"" + k + "\"\r\n\r\n";
        body += v + "\r\n";
    }
    if (!file_field_name.empty()) {
        body += "--" + boundary + "\r\n";
        body += "Content-Disposition: form-data; name=\"" + file_field_name + "\"; filename=\"" + file_name + "\"\r\n";
        body += "Content-Type: " + file_content_type + "\r\n\r\n";
        body.append(reinterpret_cast<const char*>(file_bytes.data()), file_bytes.size());
        body += "\r\n";
    }
    body += "--" + boundary + "--\r\n";

    auto all_headers = headers;
    all_headers["Content-Type"] = "multipart/form-data; boundary=" + boundary;
    all_headers["Accept"] = "application/json";
#ifdef _WIN32
    return PerformRequest(L"POST", url, body, all_headers);
#else
    Response r;
    r.error = "HTTP client not implemented on this platform yet";
    return r;
#endif
}

bool Client::DownloadFile(const std::string& url,
                          const std::filesystem::path& destination,
                          std::string& out_error,
                          ProgressCallback progress,
                          const std::atomic<bool>* cancel_flag,
                          const std::map<std::string, std::string>& headers,
                          const std::string& expected_sha1,
                          uint64_t expected_size) {
#ifdef _WIN32
    HINTERNET session = SharedSession<false>();
    out_error.clear();
    if (!session) {
        out_error = "Failed to initialize WinHTTP session";
        return false;
    }

    ParsedUrl parsed;
    if (!CrackUrl(url, parsed, out_error)) {
        return false;
    }

    WinHttpHandle conn(WinHttpConnect(session, parsed.host.c_str(), parsed.port, 0));
    if (!conn) {
        out_error = LastWinError("WinHttpConnect");
        return false;
    }

    DWORD flags = parsed.is_https ? WINHTTP_FLAG_SECURE : 0;
    WinHttpHandle req(WinHttpOpenRequest(conn.h,
                                         L"GET",
                                         parsed.path_and_query.c_str(),
                                         nullptr,
                                         WINHTTP_NO_REFERER,
                                         WINHTTP_DEFAULT_ACCEPT_TYPES,
                                         flags));
    if (!req) {
        out_error = LastWinError("WinHttpOpenRequest");
        return false;
    }

    std::wstring header_block;
    for (const auto& [k, v] : headers) {
        header_block += paths::Utf8ToWide(k + ": " + v + "\r\n");
    }

    if (!WinHttpSendRequest(
            req.h,
            header_block.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : header_block.c_str(),
            header_block.empty() ? 0 : static_cast<DWORD>(header_block.size()),
            WINHTTP_NO_REQUEST_DATA,
            0,
            0,
            0)) {
        out_error = LastWinError("WinHttpSendRequest");
        return false;
    }

    if (!WinHttpReceiveResponse(req.h, nullptr)) {
        out_error = LastWinError("WinHttpReceiveResponse");
        return false;
    }

    DWORD status_code = 0;
    DWORD status_size = sizeof(status_code);
    WinHttpQueryHeaders(req.h,
                        WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                        WINHTTP_HEADER_NAME_BY_INDEX,
                        &status_code,
                        &status_size,
                        WINHTTP_NO_HEADER_INDEX);
    if (status_code < 200 || status_code >= 300) {
        out_error = "HTTP " + std::to_string(status_code) + " downloading " + url;
        return false;
    }

    uint64_t total_bytes = 0;
    wchar_t cl_buf[64]{};
    DWORD cl_size = sizeof(cl_buf);
    const bool has_length = WinHttpQueryHeaders(req.h, WINHTTP_QUERY_CONTENT_LENGTH,
        WINHTTP_HEADER_NAME_BY_INDEX, cl_buf, &cl_size, WINHTTP_NO_HEADER_INDEX);
    if (has_length) {
        bool parsed_length = false;
        total_bytes = QString::fromWCharArray(cl_buf).toULongLong(&parsed_length);
        if (!parsed_length || (expected_size && expected_size != total_bytes)) {
            out_error = "Unexpected Content-Length for " + destination.string();
            return false;
        }
    } else {
        total_bytes = expected_size;
    }

    std::error_code ec;
    if (!destination.parent_path().empty()) std::filesystem::create_directories(destination.parent_path(), ec);
    QSaveFile file(QString::fromStdWString(destination.wstring()));
    if (ec || !file.open(QIODevice::WriteOnly)) {
        out_error = "Cannot open file for writing: " + destination.string();
        return false;
    }
    QCryptographicHash hash(QCryptographicHash::Sha1);
    std::array<char, 32768> buf{};
    uint64_t downloaded = 0;
    for (;;) {
        if (cancel_flag && cancel_flag->load()) {
            out_error = "Download cancelled";
            return false;
        }
        DWORD avail = 0;
        if (!WinHttpQueryDataAvailable(req.h, &avail)) {
            out_error = LastWinError("WinHttpQueryDataAvailable");
            return false;
        }
        if (avail == 0) break;
        while (avail > 0) {
            if (cancel_flag && cancel_flag->load()) {
                out_error = "Download cancelled";
                return false;
            }
            DWORD to_read = (avail < buf.size()) ? avail : static_cast<DWORD>(buf.size());
            DWORD read = 0;
            if (!WinHttpReadData(req.h, buf.data(), to_read, &read)) {
                out_error = LastWinError("WinHttpReadData");
                return false;
            }
            if (read == 0) {
                out_error = "Unexpected end of download for " + destination.string();
                return false;
            }
            if (file.write(buf.data(), read) != read) {
                out_error = "Disk write error: " + destination.string();
                return false;
            }
            if (!expected_sha1.empty()) hash.addData(QByteArrayView(buf.data(), read));
            downloaded += read;
            avail -= read;
            if (progress) progress(downloaded, total_bytes);
        }
    }
    if ((has_length || expected_size) && downloaded != total_bytes) {
        out_error = "Incorrect download length for " + destination.string();
        return false;
    }
    if (!expected_sha1.empty() && hash.result().toHex().compare(QByteArray::fromStdString(expected_sha1), Qt::CaseInsensitive)) {
        out_error = "SHA-1 mismatch for " + destination.string();
        return false;
    }
    if (cancel_flag && cancel_flag->load()) {
        out_error = "Download cancelled";
        return false;
    }
    if (!file.commit()) {
        out_error = "Failed to finalize download: " + file.errorString().toStdString();
        return false;
    }
    return true;
#else
    out_error = "DownloadFile not implemented on this platform yet";
    return false;
#endif
}

} // namespace blaze::http
