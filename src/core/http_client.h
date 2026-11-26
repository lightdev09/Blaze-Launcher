#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <string>

namespace blaze::http {

struct Response {
    int status_code = 0;
    std::string body;
    std::string error;

    bool Ok() const { return error.empty() && status_code >= 200 && status_code < 300; }
};

using ProgressCallback = std::function<void(uint64_t downloaded_bytes, uint64_t total_bytes)>;

// Thread-safe HTTPS client (WinHTTP on Windows)
class Client {
public:
    static Response Get(const std::string& url,
                        const std::map<std::string, std::string>& headers = {});

    static Response PostJson(const std::string& url,
                             const std::string& json_body,
                             const std::map<std::string, std::string>& headers = {});

    static Response PostForm(const std::string& url,
                             const std::map<std::string, std::string>& form_fields,
                             const std::map<std::string, std::string>& headers = {});

    static bool DownloadFile(const std::string& url,
                             const std::filesystem::path& destination,
                             std::string& out_error,
                             ProgressCallback progress = nullptr,
                             const std::atomic<bool>* cancel_flag = nullptr);

    static std::string UrlEncode(const std::string& value);
};

} // namespace blaze::http
