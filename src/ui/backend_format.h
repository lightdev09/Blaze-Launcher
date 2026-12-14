#pragma once
#include <QString>
#include <chrono>
#include <cctype>
#include <filesystem>
#include <iomanip>
#include <sstream>

namespace blaze::ui {

inline std::string ToLowerAscii(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

inline QString FormatBytesCompact(uint64_t bytes) {
    if (bytes >= 1048576) return QString::number(bytes / 1048576.0, 'f', 2) + QStringLiteral(" MB");
    if (bytes >= 1024) return QString::number(bytes / 1024.0, 'f', 0) + QStringLiteral(" KB");
    if (bytes > 0) return QString::number(bytes) + QStringLiteral(" B");
    return QStringLiteral("-");
}

inline QString FormatFileModifiedTime(const std::filesystem::file_time_type& ftime) {
    try {
        auto sctp = std::chrono::time_point_cast<std::chrono::system_clock::duration>(
            ftime - std::filesystem::file_time_type::clock::now() + std::chrono::system_clock::now());
        std::time_t tt = std::chrono::system_clock::to_time_t(sctp);
        std::tm tm_buf{};
#ifdef _WIN32
        localtime_s(&tm_buf, &tt);
#else
        localtime_r(&tt, &tm_buf);
#endif
        std::ostringstream oss;
        oss << std::put_time(&tm_buf, "%Y-%m-%d %H:%M");
        return QString::fromStdString(oss.str());
    } catch (...) {
        return QString();
    }
}

} // namespace blaze::ui
