#include "mojang/world_scanner.h"

#include <miniz.h>

#include <algorithm>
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

} // namespace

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

std::vector<InstanceWorldsGroup> WorldScanner::ScanAllGrouped(const instances::InstanceManager& manager) {
    std::vector<InstanceWorldsGroup> groups;
    for (const auto& inst : manager.Instances()) {
        InstanceWorldsGroup g;
        g.instance_id = inst.id;
        g.instance_name = inst.name;
        g.mc_version = inst.mc_version;
        g.loader = inst.loader;
        g.badge = inst.badge;
        g.worlds = ScanInstanceWorlds(inst, manager.InstanceGameDir(inst));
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

} // namespace blaze::mojang
