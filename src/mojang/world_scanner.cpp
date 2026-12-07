#include "mojang/world_scanner.h"
#include "core/zip_util.h"

#include <miniz.h>
#include <nlohmann/json.hpp>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windns.h>
#endif

#include <algorithm>
#include <cctype>
#include <chrono>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <sstream>

namespace blaze::mojang {

namespace {

// Decompress GZIP buffer into raw bytes using miniz's raw tinfl
bool DecompressGzip(const std::vector<uint8_t>& gz, std::vector<uint8_t>& out) {
    if (gz.size() < 18 || gz[0] != 0x1F || gz[1] != 0x8B || gz[2] != 8) {
        return false;
    }
    uint8_t flg = gz[3];
    size_t pos = 10;

    if (flg & 0x04) { // FEXTRA
        if (pos + 2 > gz.size()) return false;
        uint16_t xlen = static_cast<uint16_t>(gz[pos] | (gz[pos + 1] << 8));
        pos += 2 + xlen;
    }
    if (flg & 0x08) { // FNAME
        while (pos < gz.size() && gz[pos] != 0) ++pos;
        ++pos;
    }
    if (flg & 0x10) { // FCOMMENT
        while (pos < gz.size() && gz[pos] != 0) ++pos;
        ++pos;
    }
    if (flg & 0x02) { // FHCRC
        pos += 2;
    }
    if (pos + 8 > gz.size()) return false;

    size_t deflate_len = gz.size() - pos - 8;
    size_t out_len = 0;
    void* raw = tinfl_decompress_mem_to_heap(gz.data() + pos, deflate_len, &out_len, 0);
    if (!raw) return false;

    out.assign(static_cast<uint8_t*>(raw), static_cast<uint8_t*>(raw) + out_len);
    mz_free(raw);
    return true;
}

struct NbtReader {
    const uint8_t* data = nullptr;
    size_t size = 0;
    size_t pos = 0;

    bool Has(size_t n) const { return pos + n <= size; }

    bool ReadU8(uint8_t& v) {
        if (!Has(1)) return false;
        v = data[pos++];
        return true;
    }

    bool ReadU16BE(uint16_t& v) {
        if (!Has(2)) return false;
        v = static_cast<uint16_t>((data[pos] << 8) | data[pos + 1]);
        pos += 2;
        return true;
    }

    bool ReadI32BE(int32_t& v) {
        if (!Has(4)) return false;
        uint32_t u = (static_cast<uint32_t>(data[pos]) << 24) |
                     (static_cast<uint32_t>(data[pos + 1]) << 16) |
                     (static_cast<uint32_t>(data[pos + 2]) << 8) |
                     static_cast<uint32_t>(data[pos + 3]);
        pos += 4;
        v = static_cast<int32_t>(u);
        return true;
    }

    bool ReadI64BE(int64_t& v) {
        if (!Has(8)) return false;
        uint64_t u = 0;
        for (int i = 0; i < 8; ++i) {
            u = (u << 8) | static_cast<uint64_t>(data[pos + i]);
        }
        pos += 8;
        v = static_cast<int64_t>(u);
        return true;
    }

    bool ReadString(std::string& s) {
        uint16_t len = 0;
        if (!ReadU16BE(len) || !Has(len)) return false;
        s.assign(reinterpret_cast<const char*>(data + pos), len);
        pos += len;
        return true;
    }

    bool SkipPayload(uint8_t tag_type, int depth = 0) {
        if (depth > 32) return false;
        switch (tag_type) {
            case 0: return true;
            case 1: return SkipBytes(1);
            case 2: return SkipBytes(2);
            case 3: return SkipBytes(4);
            case 4: return SkipBytes(8);
            case 5: return SkipBytes(4);
            case 6: return SkipBytes(8);
            case 7: { // Byte Array
                int32_t n = 0;
                return ReadI32BE(n) && n >= 0 && SkipBytes(static_cast<size_t>(n));
            }
            case 8: { // String
                uint16_t len = 0;
                return ReadU16BE(len) && SkipBytes(len);
            }
            case 9: { // List
                uint8_t elem_type = 0;
                int32_t count = 0;
                if (!ReadU8(elem_type) || !ReadI32BE(count) || count < 0) return false;
                for (int32_t i = 0; i < count; ++i) {
                    if (!SkipPayload(elem_type, depth + 1)) return false;
                }
                return true;
            }
            case 10: { // Compound
                for (;;) {
                    uint8_t t = 0;
                    if (!ReadU8(t)) return false;
                    if (t == 0) return true;
                    std::string name;
                    if (!ReadString(name)) return false;
                    if (!SkipPayload(t, depth + 1)) return false;
                }
            }
            case 11: { // Int Array
                int32_t n = 0;
                return ReadI32BE(n) && n >= 0 && SkipBytes(static_cast<size_t>(n) * 4);
            }
            case 12: { // Long Array
                int32_t n = 0;
                return ReadI32BE(n) && n >= 0 && SkipBytes(static_cast<size_t>(n) * 8);
            }
            default:
                return false;
        }
    }

    bool SkipBytes(size_t n) {
        if (!Has(n)) return false;
        pos += n;
        return true;
    }
};

struct LevelDatMeta {
    std::string level_name;
    int32_t game_type = 0;
    bool hardcore = false;
    int64_t last_played_ms = 0;
    int64_t time_ticks = 0;
    std::string version_name;
};

void ParseVersionCompound(NbtReader& r, LevelDatMeta& meta) {
    for (;;) {
        uint8_t t = 0;
        if (!r.ReadU8(t) || t == 0) return;
        std::string key;
        if (!r.ReadString(key)) return;
        if (t == 8 && key == "Name") {
            r.ReadString(meta.version_name);
        } else {
            if (!r.SkipPayload(t)) return;
        }
    }
}

void ParseDataCompound(NbtReader& r, LevelDatMeta& meta) {
    for (;;) {
        uint8_t t = 0;
        if (!r.ReadU8(t) || t == 0) return;
        std::string key;
        if (!r.ReadString(key)) return;

        if (t == 8 && key == "LevelName") {
            r.ReadString(meta.level_name);
        } else if (t == 3 && key == "GameType") {
            r.ReadI32BE(meta.game_type);
        } else if (t == 1 && key == "hardcore") {
            uint8_t b = 0;
            if (r.ReadU8(b)) meta.hardcore = (b != 0);
        } else if (t == 4 && key == "LastPlayed") {
            r.ReadI64BE(meta.last_played_ms);
        } else if (t == 4 && key == "Time") {
            r.ReadI64BE(meta.time_ticks);
        } else if (t == 10 && key == "Version") {
            ParseVersionCompound(r, meta);
        } else {
            if (!r.SkipPayload(t)) return;
        }
    }
}

bool ParseLevelDat(const std::filesystem::path& level_dat_path, LevelDatMeta& out) {
    std::ifstream ifs(level_dat_path, std::ios::binary);
    if (!ifs) return false;
    std::vector<uint8_t> compressed((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    if (compressed.empty()) return false;

    std::vector<uint8_t> raw;
    if (!DecompressGzip(compressed, raw)) {
        // Fallback: some tools write uncompressed NBT
        raw = std::move(compressed);
    }

    NbtReader r{raw.data(), raw.size(), 0};
    uint8_t root_type = 0;
    std::string root_name;
    if (!r.ReadU8(root_type) || root_type != 10 || !r.ReadString(root_name)) {
        return false;
    }

    for (;;) {
        uint8_t t = 0;
        if (!r.ReadU8(t) || t == 0) break;
        std::string key;
        if (!r.ReadString(key)) break;
        if (t == 10 && key == "Data") {
            ParseDataCompound(r, out);
            return true;
        }
        if (!r.SkipPayload(t)) break;
    }
    return false;
}

std::string GameModeLabel(int32_t game_type, bool hardcore) {
    if (hardcore) return "Hardcore";
    switch (game_type) {
        case 0: return "Survival";
        case 1: return "Creative";
        case 2: return "Adventure";
        case 3: return "Spectator";
        default: return "Survival";
    }
}

std::string FormatLastPlayed(int64_t ms) {
    if (ms <= 0) return "Unknown date";
    int64_t now_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                         std::chrono::system_clock::now().time_since_epoch())
                         .count();
    int64_t diff_sec = (now_ms - ms) / 1000;
    if (diff_sec >= 0 && diff_sec < 120) return "Just now";
    if (diff_sec >= 0 && diff_sec < 3600) return std::to_string(diff_sec / 60) + " min ago";
    if (diff_sec >= 0 && diff_sec < 86400) return std::to_string(diff_sec / 3600) + " hr ago";
    if (diff_sec >= 0 && diff_sec < 86400 * 7) return std::to_string(diff_sec / 86400) + " days ago";

    std::time_t tt = static_cast<std::time_t>(ms / 1000);
    std::tm tm_buf{};
#ifdef _WIN32
    localtime_s(&tm_buf, &tt);
#else
    localtime_r(&tt, &tm_buf);
#endif
    std::ostringstream oss;
    oss << std::put_time(&tm_buf, "%Y-%m-%d");
    return oss.str();
}

std::string PathToFileUrl(const std::filesystem::path& p) {
    std::string s = p.generic_string();
    std::string encoded;
    encoded.reserve(s.size() + 16);
    for (unsigned char c : s) {
        if (c == ' ') encoded += "%20";
        else if (c == '#') encoded += "%23";
        else if (c == '%') encoded += "%25";
        else encoded.push_back(static_cast<char>(c));
    }
    return "file:///" + encoded;
}

int64_t ReadWorldStatsPlayTimeSeconds(const std::filesystem::path& world_dir) {
    std::error_code ec;
    const auto stats_dir = world_dir / "stats";
    if (!std::filesystem::exists(stats_dir, ec) || !std::filesystem::is_directory(stats_dir, ec)) {
        return 0;
    }
    int64_t max_ticks = 0;
    for (const auto& entry : std::filesystem::directory_iterator(stats_dir, ec)) {
        if (!entry.is_regular_file(ec) || entry.path().extension() != ".json") continue;
        try {
            std::ifstream ifs(entry.path(), std::ios::binary);
            if (!ifs) continue;
            auto j = nlohmann::json::parse(ifs);
            if (!j.is_object()) continue;
            int64_t ticks = 0;
            if (j.contains("stats") && j["stats"].is_object()) {
                const auto& st = j["stats"];
                if (st.contains("minecraft:custom") && st["minecraft:custom"].is_object()) {
                    const auto& c = st["minecraft:custom"];
                    if (c.contains("minecraft:play_time") && c["minecraft:play_time"].is_number_integer()) {
                        ticks = c["minecraft:play_time"].get<int64_t>();
                    } else if (c.contains("minecraft:play_one_minute") && c["minecraft:play_one_minute"].is_number_integer()) {
                        ticks = c["minecraft:play_one_minute"].get<int64_t>();
                    }
                }
            } else if (j.contains("stat.playOneMinute") && j["stat.playOneMinute"].is_number_integer()) {
                ticks = j["stat.playOneMinute"].get<int64_t>();
            }
            if (ticks > max_ticks) max_ticks = ticks;
        } catch (...) {
        }
    }
    return max_ticks > 0 ? (max_ticks / 20) : 0;
}

std::string CleanBase64Icon(const std::string& raw) {
    std::string out;
    out.reserve(raw.size());
    for (unsigned char c : raw) {
        if (!std::isspace(c)) out.push_back(static_cast<char>(c));
    }
    return out;
}

void ExtractMotdText(const nlohmann::json& node, std::string& out) {
    if (node.is_string()) {
        out += node.get<std::string>();
    } else if (node.is_array()) {
        for (const auto& elem : node) {
            ExtractMotdText(elem, out);
        }
    } else if (node.is_object()) {
        if (node.contains("text") && node["text"].is_string()) {
            out += node["text"].get<std::string>();
        }
        if (node.contains("extra")) {
            ExtractMotdText(node["extra"], out);
        }
    }
}

std::string StripMinecraftFormattingCodes(const std::string& raw) {
    std::string out;
    out.reserve(raw.size());
    for (size_t i = 0; i < raw.size(); ++i) {
        unsigned char c = static_cast<unsigned char>(raw[i]);
        // UTF-8 section sign § is 0xC2 0xA7
        if (c == 0xC2 && i + 1 < raw.size() && static_cast<unsigned char>(raw[i + 1]) == 0xA7) {
            i += (i + 2 < raw.size()) ? 2 : 1;
            continue;
        }
        if (c == '\r') continue;
        out.push_back(static_cast<char>(c));
    }
    // Trim leading/trailing whitespace on each line and collapse excess spaces
    std::string clean;
    clean.reserve(out.size());
    bool prev_space = false;
    bool line_start = true;
    for (char ch : out) {
        if (ch == '\n') {
            while (!clean.empty() && clean.back() == ' ') clean.pop_back();
            if (!clean.empty() && clean.back() != '\n') clean.push_back('\n');
            line_start = true;
            prev_space = false;
        } else if (ch == ' ' || ch == '\t') {
            if (!line_start && !prev_space) {
                clean.push_back(' ');
                prev_space = true;
            }
        } else {
            clean.push_back(ch);
            line_start = false;
            prev_space = false;
        }
    }
    while (!clean.empty() && (clean.back() == ' ' || clean.back() == '\n')) clean.pop_back();
    return clean;
}

struct McStyle {
    std::string color = "#AAAAAA";
    bool bold = false;
    bool italic = false;
    bool underlined = false;
    bool strikethrough = false;
};

std::string McColorCodeToHex(char code) {
    switch (std::tolower(static_cast<unsigned char>(code))) {
        case '0': return "#4A4A4A"; // Dark readable black on dark UI
        case '1': return "#3B5BFF"; // Dark Blue (legible on dark bg)
        case '2': return "#00AA00"; // Dark Green
        case '3': return "#00AAAA"; // Dark Aqua
        case '4': return "#CC2929"; // Dark Red
        case '5': return "#AA00AA"; // Dark Purple
        case '6': return "#FFAA00"; // Gold
        case '7': return "#AAAAAA"; // Gray
        case '8': return "#6E6E6E"; // Dark Gray
        case '9': return "#5555FF"; // Blue
        case 'a': return "#55FF55"; // Green
        case 'b': return "#55FFFF"; // Aqua
        case 'c': return "#FF5555"; // Red
        case 'd': return "#FF55FF"; // Light Purple
        case 'e': return "#FFFF55"; // Yellow
        case 'f': return "#FFFFFF"; // White
        default: return {};
    }
}

std::string McNamedColorToHex(std::string name) {
    for (char& c : name) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    if (name.size() == 7 && name[0] == '#') {
        bool ok = true;
        for (size_t i = 1; i < 7; ++i) {
            if (!std::isxdigit(static_cast<unsigned char>(name[i]))) { ok = false; break; }
        }
        if (ok) return name;
    }
    if (name == "black") return "#4A4A4A";
    if (name == "dark_blue") return "#3B5BFF";
    if (name == "dark_green") return "#00AA00";
    if (name == "dark_aqua") return "#00AAAA";
    if (name == "dark_red") return "#CC2929";
    if (name == "dark_purple") return "#AA00AA";
    if (name == "gold") return "#FFAA00";
    if (name == "gray" || name == "grey") return "#AAAAAA";
    if (name == "dark_gray" || name == "dark_grey") return "#6E6E6E";
    if (name == "blue") return "#5555FF";
    if (name == "green") return "#55FF55";
    if (name == "aqua") return "#55FFFF";
    if (name == "red") return "#FF5555";
    if (name == "light_purple") return "#FF55FF";
    if (name == "yellow") return "#FFFF55";
    if (name == "white") return "#FFFFFF";
    return {};
}

void AppendHtmlEscaped(std::string& out, const std::string& text) {
    for (char ch : text) {
        switch (ch) {
            case '&': out += "&amp;"; break;
            case '<': out += "&lt;"; break;
            case '>': out += "&gt;"; break;
            case '"': out += "&quot;"; break;
            default: out.push_back(ch); break;
        }
    }
}

void EmitStyledSpan(std::string& out, const McStyle& st, const std::string& seg) {
    if (seg.empty()) return;
    out += "<span style=\"color:" + st.color + ";";
    if (st.bold) out += "font-weight:bold;";
    if (st.italic) out += "font-style:italic;";
    if (st.underlined && st.strikethrough) out += "text-decoration:underline line-through;";
    else if (st.underlined) out += "text-decoration:underline;";
    else if (st.strikethrough) out += "text-decoration:line-through;";
    out += "\">";
    AppendHtmlEscaped(out, seg);
    out += "</span>";
}

void RenderLegacyFormattedTextToHtml(const std::string& text, McStyle cur, std::string& out, bool& at_line_start) {
    std::string buf;
    auto flush = [&]() {
        if (!buf.empty()) {
            EmitStyledSpan(out, cur, buf);
            buf.clear();
        }
    };

    for (size_t i = 0; i < text.size(); ++i) {
        unsigned char c = static_cast<unsigned char>(text[i]);
        if (c == '\r') continue;
        if (c == '\n') {
            flush();
            out += "<br/>";
            at_line_start = true;
            continue;
        }
        // UTF-8 section sign § is 0xC2 0xA7
        if (c == 0xC2 && i + 2 < text.size() && static_cast<unsigned char>(text[i + 1]) == 0xA7) {
            char code = static_cast<char>(std::tolower(static_cast<unsigned char>(text[i + 2])));
            i += 2;
            // Legacy Spigot/Bungee hex: §x§R§R§G§G§B§B
            if (code == 'x' && i + 18 < text.size()) {
                std::string hex = "#";
                bool valid_hex = true;
                for (int k = 0; k < 6; ++k) {
                    size_t p = i + 1 + static_cast<size_t>(k) * 3;
                    if (static_cast<unsigned char>(text[p]) == 0xC2 &&
                        static_cast<unsigned char>(text[p + 1]) == 0xA7 &&
                        std::isxdigit(static_cast<unsigned char>(text[p + 2]))) {
                        hex.push_back(text[p + 2]);
                    } else {
                        valid_hex = false;
                        break;
                    }
                }
                if (valid_hex) {
                    flush();
                    cur = McStyle{};
                    cur.color = hex;
                    i += 18;
                    continue;
                }
            }
            std::string hex = McColorCodeToHex(code);
            if (!hex.empty()) {
                flush();
                cur = McStyle{};
                cur.color = hex;
            } else if (code == 'l') {
                flush();
                cur.bold = true;
            } else if (code == 'o') {
                flush();
                cur.italic = true;
            } else if (code == 'n') {
                flush();
                cur.underlined = true;
            } else if (code == 'm') {
                flush();
                cur.strikethrough = true;
            } else if (code == 'r') {
                flush();
                cur = McStyle{};
            }
            continue;
        }
        if (at_line_start && (c == ' ' || c == '\t')) {
            continue; // Trim leading Minecraft centering padding on each line
        }
        at_line_start = false;
        buf.push_back(static_cast<char>(c));
    }
    flush();
}

void RenderMotdNodeToHtml(const nlohmann::json& node, const McStyle& parent_style, std::string& out, bool& at_line_start) {
    if (node.is_string()) {
        RenderLegacyFormattedTextToHtml(node.get<std::string>(), parent_style, out, at_line_start);
        return;
    }
    if (node.is_array()) {
        for (const auto& item : node) {
            RenderMotdNodeToHtml(item, parent_style, out, at_line_start);
        }
        return;
    }
    if (!node.is_object()) return;

    McStyle st = parent_style;
    if (node.contains("color") && node["color"].is_string()) {
        std::string hex = McNamedColorToHex(node["color"].get<std::string>());
        if (!hex.empty()) st.color = hex;
    }
    if (node.contains("bold") && node["bold"].is_boolean()) st.bold = node["bold"].get<bool>();
    if (node.contains("italic") && node["italic"].is_boolean()) st.italic = node["italic"].get<bool>();
    if (node.contains("underlined") && node["underlined"].is_boolean()) st.underlined = node["underlined"].get<bool>();
    if (node.contains("strikethrough") && node["strikethrough"].is_boolean()) st.strikethrough = node["strikethrough"].get<bool>();

    if (node.contains("text") && node["text"].is_string()) {
        RenderLegacyFormattedTextToHtml(node["text"].get<std::string>(), st, out, at_line_start);
    }
    if (node.contains("extra")) {
        RenderMotdNodeToHtml(node["extra"], st, out, at_line_start);
    }
}

std::string RenderMotdToHtml(const nlohmann::json& desc) {
    std::string out;
    bool at_line_start = true;
    RenderMotdNodeToHtml(desc, McStyle{}, out, at_line_start);
    return out;
}

void WriteVarInt(std::vector<uint8_t>& buf, int32_t value) {
    uint32_t v = static_cast<uint32_t>(value);
    do {
        uint8_t b = static_cast<uint8_t>(v & 0x7F);
        v >>= 7;
        if (v != 0) b |= 0x80;
        buf.push_back(b);
    } while (v != 0);
}

#ifdef _WIN32
bool RecvExact(SOCKET s, uint8_t* dst, size_t len) {
    size_t got = 0;
    while (got < len) {
        int n = ::recv(s, reinterpret_cast<char*>(dst + got), static_cast<int>(len - got), 0);
        if (n <= 0) return false;
        got += static_cast<size_t>(n);
    }
    return true;
}

bool ReadVarIntSocket(SOCKET s, int32_t& out) {
    int32_t num_read = 0;
    int32_t result = 0;
    for (;;) {
        uint8_t b = 0;
        if (!RecvExact(s, &b, 1)) return false;
        result |= static_cast<int32_t>(b & 0x7F) << (7 * num_read);
        if (++num_read > 5) return false;
        if ((b & 0x80) == 0) break;
    }
    out = result;
    return true;
}
#endif

} // namespace

std::string WorldScanner::FormatPlayTime(int64_t seconds) {
    if (seconds <= 0) return {};
    if (seconds < 60) return "< 1m";
    int64_t mins = seconds / 60;
    if (mins < 60) return std::to_string(mins) + "m";
    int64_t hrs = mins / 60;
    int64_t rem_m = mins % 60;
    if (rem_m == 0) return std::to_string(hrs) + "h";
    return std::to_string(hrs) + "h " + std::to_string(rem_m) + "m";
}

std::string WorldScanner::FormatLastPlayedMs(int64_t ms) {
    return FormatLastPlayed(ms);
}

std::vector<WorldInfo> WorldScanner::ScanInstanceWorlds(const instances::Instance& inst,
                                                        const std::filesystem::path& game_dir) {
    std::vector<WorldInfo> worlds;
    auto saves_dir = game_dir / "saves";
    std::error_code ec;
    if (!std::filesystem::exists(saves_dir, ec) || !std::filesystem::is_directory(saves_dir, ec)) {
        return worlds;
    }

    for (const auto& entry : std::filesystem::directory_iterator(saves_dir, ec)) {
        if (!entry.is_directory(ec)) continue;
        auto level_dat = entry.path() / "level.dat";
        if (!std::filesystem::exists(level_dat, ec)) continue;

        WorldInfo info;
        info.instance_id = inst.id;
        info.folder_name = entry.path().filename().string();
        info.display_name = info.folder_name;
        info.world_dir = entry.path();
        info.mc_version = inst.mc_version;
        info.game_mode = "Survival";

        LevelDatMeta meta;
        if (ParseLevelDat(level_dat, meta)) {
            if (!meta.level_name.empty()) info.display_name = meta.level_name;
            info.game_mode = GameModeLabel(meta.game_type, meta.hardcore);
            info.last_played_ms = meta.last_played_ms;
            if (!meta.version_name.empty()) info.mc_version = meta.version_name;
        }
        int64_t stats_sec = ReadWorldStatsPlayTimeSeconds(entry.path());
        if (stats_sec > 0) {
            info.play_time_seconds = stats_sec;
        } else if (meta.time_ticks > 0) {
            info.play_time_seconds = meta.time_ticks / 20;
        }
        info.play_time_label = FormatPlayTime(info.play_time_seconds);
        info.last_played_label = FormatLastPlayed(info.last_played_ms);

        auto icon_path = entry.path() / "icon.png";
        if (std::filesystem::exists(icon_path, ec)) {
            info.has_icon = true;
            info.icon_file_url = PathToFileUrl(icon_path);
        }

        worlds.push_back(std::move(info));
    }

    std::sort(worlds.begin(), worlds.end(), [](const WorldInfo& a, const WorldInfo& b) {
        if (a.last_played_ms != b.last_played_ms) return a.last_played_ms > b.last_played_ms;
        return a.display_name < b.display_name;
    });

    return worlds;
}

std::vector<InstanceServerEntry> WorldScanner::ScanInstanceServers(const instances::Instance& inst,
                                                                   const std::filesystem::path& game_dir) {
    std::vector<InstanceServerEntry> out;
    const auto servers_dat = game_dir / "servers.dat";
    std::error_code ec;
    if (!std::filesystem::exists(servers_dat, ec)) return out;

    std::ifstream ifs(servers_dat, std::ios::binary);
    if (!ifs) return out;
    std::vector<uint8_t> raw((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    if (raw.empty()) return out;

    std::vector<uint8_t> decoded;
    if (DecompressGzip(raw, decoded)) {
        raw = std::move(decoded);
    }

    NbtReader r{raw.data(), raw.size(), 0};
    uint8_t root_type = 0;
    std::string root_name;
    if (!r.ReadU8(root_type) || root_type != 10 || !r.ReadString(root_name)) return out;

    for (;;) {
        uint8_t t = 0;
        if (!r.ReadU8(t) || t == 0) break;
        std::string key;
        if (!r.ReadString(key)) break;
        if (t == 9 && key == "servers") {
            uint8_t elem_type = 0;
            int32_t count = 0;
            if (!r.ReadU8(elem_type) || !r.ReadI32BE(count) || count < 0) break;
            if (elem_type != 10) {
                for (int32_t i = 0; i < count; ++i) {
                    if (!r.SkipPayload(elem_type)) break;
                }
                break;
            }
            for (int32_t i = 0; i < count; ++i) {
                std::string s_name, s_ip, s_icon;
                bool hidden = false;
                for (;;) {
                    uint8_t ft = 0;
                    if (!r.ReadU8(ft) || ft == 0) break;
                    std::string fkey;
                    if (!r.ReadString(fkey)) break;
                    if (ft == 8 && fkey == "name") {
                        r.ReadString(s_name);
                    } else if (ft == 8 && fkey == "ip") {
                        r.ReadString(s_ip);
                    } else if (ft == 8 && fkey == "icon") {
                        r.ReadString(s_icon);
                    } else if (ft == 1 && fkey == "hidden") {
                        uint8_t b = 0;
                        if (r.ReadU8(b)) hidden = (b != 0);
                    } else {
                        if (!r.SkipPayload(ft)) break;
                    }
                }
                if (hidden || s_ip.empty()) continue;
                InstanceServerEntry e;
                e.instance_id = inst.id;
                e.name = s_name.empty() ? s_ip : s_name;
                e.address = s_ip;
                std::string clean_b64 = CleanBase64Icon(s_icon);
                if (!clean_b64.empty()) {
                    e.has_icon = true;
                    e.icon_data_url = "data:image/png;base64," + clean_b64;
                }
                out.push_back(std::move(e));
            }
            break;
        }
        if (!r.SkipPayload(t)) break;
    }

    return out;
}

bool WorldScanner::PingMinecraftServer(const std::string& address,
                                       std::string& out_motd,
                                       std::string& out_motd_html,
                                       std::string& out_favicon_data_url,
                                       int& out_players_online,
                                       int& out_players_max,
                                       int& out_ping_ms) {
    out_motd.clear();
    out_motd_html.clear();
    out_favicon_data_url.clear();
    out_players_online = -1;
    out_players_max = -1;
    out_ping_ms = -1;

#ifdef _WIN32
    if (address.empty()) return false;
    std::string host = address;
    while (!host.empty() && std::isspace(static_cast<unsigned char>(host.front()))) host.erase(host.begin());
    while (!host.empty() && std::isspace(static_cast<unsigned char>(host.back()))) host.pop_back();
    uint16_t port = 25565;
    bool has_explicit_port = false;
    if (!host.empty() && host.front() == '[') {
        auto rb = host.find(']');
        if (rb != std::string::npos) {
            std::string h = host.substr(1, rb - 1);
            if (rb + 2 <= host.size() && host[rb + 1] == ':') {
                try {
                    int p = std::stoi(host.substr(rb + 2));
                    if (p > 0 && p <= 65535) {
                        port = static_cast<uint16_t>(p);
                        has_explicit_port = true;
                    }
                } catch (...) {}
            }
            host = h;
        }
    } else {
        auto colon = host.rfind(':');
        if (colon != std::string::npos) {
            try {
                int p = std::stoi(host.substr(colon + 1));
                if (p > 0 && p <= 65535) {
                    port = static_cast<uint16_t>(p);
                    has_explicit_port = true;
                }
            } catch (...) {}
            host = host.substr(0, colon);
        }
    }
    if (host.empty()) return false;

    const std::string handshake_host = host;
    const uint16_t handshake_port = port;
    std::string connect_host = host;
    uint16_t connect_port = port;

    // Resolve Minecraft DNS SRV record (_minecraft._tcp.<host>) when no explicit port was given
    if (!has_explicit_port) {
        const std::string srv_name = "_minecraft._tcp." + host;
        std::wstring srv_w(srv_name.begin(), srv_name.end());
        PDNS_RECORD dns_rec = nullptr;
        if (::DnsQuery_W(srv_w.c_str(), DNS_TYPE_SRV, DNS_QUERY_STANDARD, nullptr, &dns_rec, nullptr) == 0 && dns_rec) {
            uint16_t best_prio = 65535;
            bool found_srv = false;
            for (PDNS_RECORD cur = dns_rec; cur != nullptr; cur = cur->pNext) {
                if (cur->wType == DNS_TYPE_SRV && cur->Data.SRV.pNameTarget && cur->Data.SRV.wPort > 0) {
                    if (!found_srv || cur->Data.SRV.wPriority < best_prio) {
                        std::wstring wtarget(cur->Data.SRV.pNameTarget);
                        std::string target;
                        target.reserve(wtarget.size());
                        for (wchar_t wc : wtarget) {
                            if (wc > 0 && wc < 128) target.push_back(static_cast<char>(wc));
                        }
                        while (!target.empty() && target.back() == '.') target.pop_back();
                        if (!target.empty()) {
                            connect_host = std::move(target);
                            connect_port = cur->Data.SRV.wPort;
                            best_prio = cur->Data.SRV.wPriority;
                            found_srv = true;
                        }
                    }
                }
            }
            ::DnsRecordListFree(dns_rec, DnsFreeRecordList);
        }
    }

    static const bool wsa_ok = []() {
        WSADATA wsa{};
        return ::WSAStartup(MAKEWORD(2, 2), &wsa) == 0;
    }();
    if (!wsa_ok) return false;

    addrinfo hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_protocol = IPPROTO_TCP;
    addrinfo* res = nullptr;
    const std::string port_str = std::to_string(connect_port);
    if (::getaddrinfo(connect_host.c_str(), port_str.c_str(), &hints, &res) != 0 || !res) {
        return false;
    }

    SOCKET sock = INVALID_SOCKET;
    int connect_ms = -1;
    for (addrinfo* rp = res; rp != nullptr; rp = rp->ai_next) {
        SOCKET s = ::socket(rp->ai_family, rp->ai_socktype, rp->ai_protocol);
        if (s == INVALID_SOCKET) continue;

        u_long nb = 1;
        ::ioctlsocket(s, FIONBIO, &nb);
        const auto t_conn_start = std::chrono::steady_clock::now();
        int rc = ::connect(s, rp->ai_addr, static_cast<int>(rp->ai_addrlen));
        bool connected = (rc == 0);
        if (!connected && ::WSAGetLastError() == WSAEWOULDBLOCK) {
            fd_set wfds;
            FD_ZERO(&wfds);
            FD_SET(s, &wfds);
            timeval tv{};
            tv.tv_sec = 2;
            tv.tv_usec = 500000;
            if (::select(0, nullptr, &wfds, nullptr, &tv) > 0) {
                int so_err = 0;
                int optlen = sizeof(so_err);
                if (::getsockopt(s, SOL_SOCKET, SO_ERROR, reinterpret_cast<char*>(&so_err), &optlen) == 0 && so_err == 0) {
                    connected = true;
                }
            }
        }
        if (connected) {
            const auto t_conn_end = std::chrono::steady_clock::now();
            connect_ms = static_cast<int>(std::chrono::duration_cast<std::chrono::milliseconds>(t_conn_end - t_conn_start).count());
            nb = 0;
            ::ioctlsocket(s, FIONBIO, &nb);
            DWORD timeout_ms = 2500;
            ::setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout_ms), sizeof(timeout_ms));
            ::setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char*>(&timeout_ms), sizeof(timeout_ms));
            sock = s;
            break;
        }
        ::closesocket(s);
    }
    ::freeaddrinfo(res);
    if (sock == INVALID_SOCKET) return false;

    // Build Handshake packet (ID 0x00) + Status Request packet (0x01, 0x00)
    std::vector<uint8_t> hs_body;
    WriteVarInt(hs_body, 0);    // Packet ID: Handshake
    WriteVarInt(hs_body, 767);  // Protocol version (1.21.x compatible)
    WriteVarInt(hs_body, static_cast<int32_t>(handshake_host.size()));
    hs_body.insert(hs_body.end(), handshake_host.begin(), handshake_host.end());
    hs_body.push_back(static_cast<uint8_t>((handshake_port >> 8) & 0xFF));
    hs_body.push_back(static_cast<uint8_t>(handshake_port & 0xFF));
    WriteVarInt(hs_body, 1);    // Next state: Status

    std::vector<uint8_t> pkt;
    WriteVarInt(pkt, static_cast<int32_t>(hs_body.size()));
    pkt.insert(pkt.end(), hs_body.begin(), hs_body.end());
    pkt.push_back(0x01); // Status request length
    pkt.push_back(0x00); // Status request ID

    int sent = ::send(sock, reinterpret_cast<const char*>(pkt.data()), static_cast<int>(pkt.size()), 0);
    if (sent != static_cast<int>(pkt.size())) {
        ::closesocket(sock);
        return false;
    }

    int32_t pkt_len = 0, pkt_id = -1, json_len = 0;
    if (!ReadVarIntSocket(sock, pkt_len) || pkt_len <= 0 || pkt_len > 262144 ||
        !ReadVarIntSocket(sock, pkt_id) || pkt_id != 0 ||
        !ReadVarIntSocket(sock, json_len) || json_len <= 0 || json_len > 262144) {
        ::closesocket(sock);
        return false;
    }

    std::string json_str(static_cast<size_t>(json_len), '\0');
    bool ok = RecvExact(sock, reinterpret_cast<uint8_t*>(json_str.data()), static_cast<size_t>(json_len));

    // Measure exact SLP Ping RTT (Packet ID 0x01 + 8-byte payload)
    out_ping_ms = std::max(0, connect_ms);
    if (ok) {
        const int64_t payload = std::chrono::duration_cast<std::chrono::milliseconds>(
                                    std::chrono::steady_clock::now().time_since_epoch())
                                    .count();
        uint8_t ping_pkt[10];
        ping_pkt[0] = 0x09; // Packet length
        ping_pkt[1] = 0x01; // Packet ID: Ping Request
        for (int b = 0; b < 8; ++b) {
            ping_pkt[2 + b] = static_cast<uint8_t>((static_cast<uint64_t>(payload) >> ((7 - b) * 8)) & 0xFF);
        }
        const auto t_ping_start = std::chrono::steady_clock::now();
        if (::send(sock, reinterpret_cast<const char*>(ping_pkt), sizeof(ping_pkt), 0) == sizeof(ping_pkt)) {
            int32_t pong_len = 0, pong_id = -1;
            uint8_t pong_payload[8];
            if (ReadVarIntSocket(sock, pong_len) && pong_len >= 9 && pong_len <= 32 &&
                ReadVarIntSocket(sock, pong_id) && pong_id == 1 &&
                RecvExact(sock, pong_payload, 8)) {
                const auto t_ping_end = std::chrono::steady_clock::now();
                out_ping_ms = static_cast<int>(std::chrono::duration_cast<std::chrono::milliseconds>(t_ping_end - t_ping_start).count());
            }
        }
    }
    ::closesocket(sock);
    if (!ok) return false;

    try {
        auto j = nlohmann::json::parse(json_str);
        if (!j.is_object()) return false;
        if (j.contains("description")) {
            std::string raw_motd;
            ExtractMotdText(j["description"], raw_motd);
            out_motd = StripMinecraftFormattingCodes(raw_motd);
            out_motd_html = RenderMotdToHtml(j["description"]);
        }
        if (j.contains("favicon") && j["favicon"].is_string()) {
            std::string fav = j["favicon"].get<std::string>();
            if (fav.rfind("data:image/", 0) == 0) {
                out_favicon_data_url = std::move(fav);
            }
        }
        if (j.contains("players") && j["players"].is_object()) {
            out_players_online = j["players"].value("online", -1);
            out_players_max = j["players"].value("max", -1);
        }
        return true;
    } catch (...) {
        return false;
    }
#else
    return false;
#endif
}

std::vector<InstanceWorldsGroup> WorldScanner::ScanAllGrouped(const instances::InstanceManager& manager) {
    std::vector<InstanceWorldsGroup> groups;
    for (const auto& inst : manager.Instances()) {
        InstanceWorldsGroup g;
        g.instance_id = inst.id;
        g.instance_name = inst.name;
        g.mc_version = inst.mc_version;
        g.loader = inst.loader;
        g.badge = inst.badge;
        const auto gdir = manager.InstanceGameDir(inst);
        g.worlds = ScanInstanceWorlds(inst, gdir);
        g.servers = ScanInstanceServers(inst, gdir);
        groups.push_back(std::move(g));
    }
    return groups;
}

bool WorldScanner::DeleteWorld(const std::filesystem::path& world_dir, std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(world_dir, ec)) {
        out_error = "World folder does not exist.";
        return false;
    }
    std::filesystem::remove_all(world_dir, ec);
    if (ec) {
        out_error = "Failed to delete world: " + ec.message();
        return false;
    }
    return true;
}

namespace {

std::string FormatByteSizeLabel(uint64_t bytes) {
    std::ostringstream oss;
    oss << std::fixed << std::setprecision(1);
    if (bytes >= 1024ULL * 1024ULL * 1024ULL) {
        oss << (static_cast<double>(bytes) / (1024.0 * 1024.0 * 1024.0)) << " GB";
    } else if (bytes >= 1024ULL * 1024ULL) {
        oss << (static_cast<double>(bytes) / (1024.0 * 1024.0)) << " MB";
    } else if (bytes >= 1024ULL) {
        oss << (static_cast<double>(bytes) / 1024.0) << " KB";
    } else {
        return std::to_string(bytes) + " B";
    }
    return oss.str();
}

std::string SanitizeFilenameToken(const std::string& raw) {
    std::string out;
    out.reserve(raw.size());
    for (unsigned char c : raw) {
        if (std::isalnum(c) || c == '-' || c == '_') out.push_back(static_cast<char>(c));
        else if (c == ' ') out.push_back('_');
    }
    while (!out.empty() && out.back() == '_') out.pop_back();
    return out.empty() ? "world" : out;
}

std::string NowTimestampCompact() {
    auto now = std::chrono::system_clock::now();
    std::time_t tt = std::chrono::system_clock::to_time_t(now);
    std::tm tm_buf{};
#ifdef _WIN32
    localtime_s(&tm_buf, &tt);
#else
    localtime_r(&tt, &tm_buf);
#endif
    std::ostringstream oss;
    oss << std::put_time(&tm_buf, "%Y%m%d_%H%M%S");
    return oss.str();
}

std::string FormatEpochDateTime(int64_t epoch_sec) {
    if (epoch_sec <= 0) return "Unknown";
    std::time_t tt = static_cast<std::time_t>(epoch_sec);
    std::tm tm_buf{};
#ifdef _WIN32
    localtime_s(&tm_buf, &tt);
#else
    localtime_r(&tt, &tm_buf);
#endif
    std::ostringstream oss;
    oss << std::put_time(&tm_buf, "%Y-%m-%d %H:%M");
    return oss.str();
}

std::filesystem::path FindWorldRootInStaging(const std::filesystem::path& staging_dir) {
    std::error_code ec;
    if (std::filesystem::exists(staging_dir / "level.dat", ec)) {
        return staging_dir;
    }
    // Check 1st and 2nd level subdirectories for level.dat
    for (const auto& entry : std::filesystem::directory_iterator(staging_dir, ec)) {
        if (!entry.is_directory(ec)) continue;
        if (std::filesystem::exists(entry.path() / "level.dat", ec)) {
            return entry.path();
        }
        for (const auto& sub : std::filesystem::directory_iterator(entry.path(), ec)) {
            if (!sub.is_directory(ec)) continue;
            if (std::filesystem::exists(sub.path() / "level.dat", ec)) {
                return sub.path();
            }
        }
    }
    return {};
}

bool MoveOrCopyDirectory(const std::filesystem::path& src, const std::filesystem::path& dst, std::string& out_error) {
    std::error_code ec;
    std::filesystem::rename(src, dst, ec);
    if (!ec) return true;
    ec.clear();
    std::filesystem::create_directories(dst, ec);
    std::filesystem::copy(src,
                          dst,
                          std::filesystem::copy_options::recursive | std::filesystem::copy_options::overwrite_existing,
                          ec);
    if (ec) {
        out_error = "Failed to place world directory: " + ec.message();
        return false;
    }
    return true;
}

} // namespace

std::filesystem::path WorldScanner::WorldBackupsDir(const std::filesystem::path& instance_game_dir,
                                                    const std::string& world_folder) {
    std::filesystem::path base = instance_game_dir.parent_path().empty()
                                     ? instance_game_dir
                                     : instance_game_dir.parent_path();
    return base / "backups" / world_folder;
}

std::vector<WorldBackupInfo> WorldScanner::ListWorldBackups(const std::filesystem::path& instance_game_dir,
                                                            const std::string& world_folder) {
    std::vector<WorldBackupInfo> out;
    auto bdir = WorldBackupsDir(instance_game_dir, world_folder);
    std::error_code ec;
    if (!std::filesystem::exists(bdir, ec) || !std::filesystem::is_directory(bdir, ec)) {
        return out;
    }

    for (const auto& entry : std::filesystem::directory_iterator(bdir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string ext = entry.path().extension().string();
        for (char& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (ext != ".zip") continue;

        WorldBackupInfo info;
        info.file_name = entry.path().filename().string();
        info.file_path = entry.path();
        info.size_bytes = entry.file_size(ec);
        info.size_label = FormatByteSizeLabel(info.size_bytes);

        auto ftime = entry.last_write_time(ec);
        if (!ec) {
            auto sys_tp = std::chrono::time_point_cast<std::chrono::system_clock::duration>(
                ftime - std::filesystem::file_time_type::clock::now() + std::chrono::system_clock::now());
            info.modified_epoch = std::chrono::duration_cast<std::chrono::seconds>(sys_tp.time_since_epoch()).count();
        }
        info.created_label = FormatEpochDateTime(info.modified_epoch);
        out.push_back(std::move(info));
    }

    std::sort(out.begin(), out.end(), [](const WorldBackupInfo& a, const WorldBackupInfo& b) {
        if (a.modified_epoch != b.modified_epoch) return a.modified_epoch > b.modified_epoch;
        return a.file_name > b.file_name;
    });
    return out;
}

bool WorldScanner::CreateWorldBackup(const std::filesystem::path& world_dir,
                                     const std::filesystem::path& instance_game_dir,
                                     const std::string& world_folder,
                                     std::filesystem::path& out_backup_path,
                                     std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(world_dir, ec) || !std::filesystem::is_directory(world_dir, ec)) {
        out_error = "World directory does not exist.";
        return false;
    }

    auto bdir = WorldBackupsDir(instance_game_dir, world_folder);
    std::filesystem::create_directories(bdir, ec);
    std::string base = SanitizeFilenameToken(world_folder) + "_" + NowTimestampCompact();
    out_backup_path = bdir / (base + ".zip");
    int suffix = 2;
    while (std::filesystem::exists(out_backup_path, ec)) {
        out_backup_path = bdir / (base + "_" + std::to_string(suffix++) + ".zip");
    }

    return zip::CreateArchiveFromDirectory(world_dir, out_backup_path, world_folder, {"session.lock"}, out_error);
}

bool WorldScanner::RestoreWorldBackup(const std::filesystem::path& backup_zip,
                                      const std::filesystem::path& instance_game_dir,
                                      const std::string& world_folder,
                                      std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(backup_zip, ec)) {
        out_error = "Backup archive does not exist.";
        return false;
    }

    auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                  std::chrono::system_clock::now().time_since_epoch())
                  .count();
    auto staging = WorldBackupsDir(instance_game_dir, world_folder) / (".restore_tmp_" + std::to_string(ms));
    std::filesystem::remove_all(staging, ec);

    if (!zip::ExtractArchive(backup_zip, staging, {}, out_error)) {
        std::filesystem::remove_all(staging, ec);
        return false;
    }

    auto restored_root = FindWorldRootInStaging(staging);
    if (restored_root.empty()) {
        std::filesystem::remove_all(staging, ec);
        out_error = "Backup archive does not contain a valid Minecraft world (missing level.dat).";
        return false;
    }

    auto saves_dir = instance_game_dir / "saves";
    std::filesystem::create_directories(saves_dir, ec);
    auto target_world = saves_dir / world_folder;

    // Take an automatic safety backup of the current world before overwriting it
    if (std::filesystem::exists(target_world, ec)) {
        auto safety_path = WorldBackupsDir(instance_game_dir, world_folder) /
                           (SanitizeFilenameToken(world_folder) + "_pre_restore_" + NowTimestampCompact() + ".zip");
        std::string safety_err;
        zip::CreateArchiveFromDirectory(target_world, safety_path, world_folder, {"session.lock"}, safety_err);

        std::filesystem::remove_all(target_world, ec);
        if (ec) {
            std::filesystem::remove_all(staging, ec);
            out_error = "Could not replace existing world folder (make sure Minecraft is closed): " + ec.message();
            return false;
        }
    }

    bool ok = MoveOrCopyDirectory(restored_root, target_world, out_error);
    std::filesystem::remove_all(staging, ec);
    return ok;
}

bool WorldScanner::DeleteWorldBackup(const std::filesystem::path& backup_zip, std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(backup_zip, ec)) {
        out_error = "Backup file does not exist.";
        return false;
    }
    std::filesystem::remove(backup_zip, ec);
    if (ec) {
        out_error = "Failed to delete backup: " + ec.message();
        return false;
    }
    return true;
}

bool WorldScanner::ExportWorldZip(const std::filesystem::path& world_dir,
                                  const std::filesystem::path& dest_zip,
                                  std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(world_dir, ec) || !std::filesystem::is_directory(world_dir, ec)) {
        out_error = "World folder does not exist.";
        return false;
    }
    std::string root_name = world_dir.filename().string();
    if (root_name.empty()) root_name = "world";
    return zip::CreateArchiveFromDirectory(world_dir, dest_zip, root_name, {"session.lock"}, out_error);
}

bool WorldScanner::ImportWorldZip(const std::filesystem::path& source_zip,
                                  const std::filesystem::path& saves_dir,
                                  std::string& out_folder_name,
                                  std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(source_zip, ec)) {
        out_error = "Selected world archive does not exist.";
        return false;
    }

    std::filesystem::create_directories(saves_dir, ec);
    auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                  std::chrono::system_clock::now().time_since_epoch())
                  .count();
    auto staging = saves_dir / (".blaze_world_import_" + std::to_string(ms));
    std::filesystem::remove_all(staging, ec);

    if (!zip::ExtractArchive(source_zip, staging, {}, out_error)) {
        std::filesystem::remove_all(staging, ec);
        return false;
    }

    auto world_root = FindWorldRootInStaging(staging);
    if (world_root.empty()) {
        std::filesystem::remove_all(staging, ec);
        out_error = "Selected archive does not contain a valid Minecraft world (missing level.dat).";
        return false;
    }

    std::string base_name = (world_root == staging)
                                ? source_zip.stem().string()
                                : world_root.filename().string();
    if (base_name.empty() || base_name.front() == '.') {
        base_name = "Imported World";
    }

    std::string target_name = base_name;
    int suffix = 2;
    while (std::filesystem::exists(saves_dir / target_name, ec)) {
        target_name = base_name + " (" + std::to_string(suffix++) + ")";
    }

    auto dest_dir = saves_dir / target_name;
    bool ok = MoveOrCopyDirectory(world_root, dest_dir, out_error);
    std::filesystem::remove_all(staging, ec);
    if (ok) {
        out_folder_name = target_name;
    }
    return ok;
}

} // namespace blaze::mojang
