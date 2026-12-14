#include "core/schematic_parser.h"

#include <miniz.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <memory>

namespace blaze::core {

bool SchematicBlockState::IsAir() const {
    return name.empty() ||
           name == "minecraft:air" ||
           name == "minecraft:cave_air" ||
           name == "minecraft:void_air" ||
           name == "minecraft:structure_void" ||
           name == "air";
}

namespace {

constexpr size_t kMaxVoxelCount = 48ull * 1024ull * 1024ull; // ~96 MB max voxel buffer

std::string ToLowerAscii(std::string s) {
    for (char& c : s) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return s;
}

std::string NormalizeBlockName(std::string s) {
    s = ToLowerAscii(std::move(s));
    if (!s.empty() && s.find(':') == std::string::npos) {
        s = "minecraft:" + s;
    }
    return s;
}

SchematicBlockState ParseBlockStateString(const std::string& raw) {
    SchematicBlockState st;
    const size_t lb = raw.find('[');
    if (lb == std::string::npos) {
        st.name = NormalizeBlockName(raw);
        return st;
    }
    st.name = NormalizeBlockName(raw.substr(0, lb));
    const size_t rb = raw.find(']', lb + 1);
    const std::string inner = raw.substr(lb + 1, rb == std::string::npos ? std::string::npos : (rb - lb - 1));
    size_t pos = 0;
    while (pos < inner.size()) {
        size_t comma = inner.find(',', pos);
        if (comma == std::string::npos) comma = inner.size();
        const std::string kv = inner.substr(pos, comma - pos);
        const size_t eq = kv.find('=');
        if (eq != std::string::npos) {
            std::string k = ToLowerAscii(kv.substr(0, eq));
            std::string v = ToLowerAscii(kv.substr(eq + 1));
            if (!k.empty()) st.props[std::move(k)] = std::move(v);
        }
        pos = comma + 1;
    }
    return st;
}

bool DecompressGzipOrZlibOrRaw(const std::vector<uint8_t>& raw, std::vector<uint8_t>& out) {
    if (raw.size() < 2) return false;

    // 1. GZip magic: 0x1F 0x8B
    if (raw[0] == 0x1F && raw[1] == 0x8B) {
        if (raw.size() < 18 || raw[2] != 8) return false;
        const uint8_t flg = raw[3];
        size_t off = 10;
        if (flg & 0x04) { // FEXTRA
            if (off + 2 > raw.size()) return false;
            const uint16_t xlen = static_cast<uint16_t>(raw[off] | (raw[off + 1] << 8));
            off += 2 + xlen;
        }
        if (flg & 0x08) { // FNAME
            while (off < raw.size() && raw[off] != 0) ++off;
            ++off;
        }
        if (flg & 0x10) { // FCOMMENT
            while (off < raw.size() && raw[off] != 0) ++off;
            ++off;
        }
        if (flg & 0x02) { // FHCRC
            off += 2;
        }
        if (off >= raw.size() || raw.size() - off < 8) return false;
        const size_t comp_len = raw.size() - off - 8; // exclude 8-byte GZip trailer (CRC32 + ISIZE)
        size_t out_len = 0;
        void* decoded = tinfl_decompress_mem_to_heap(raw.data() + off, comp_len, &out_len, 0);
        if (!decoded) return false;
        out.assign(static_cast<const uint8_t*>(decoded), static_cast<const uint8_t*>(decoded) + out_len);
        mz_free(decoded);
        return true;
    }

    // 2. Zlib header (commonly 0x78 0x01 / 0x78 0x9C / 0x78 0xDA)
    if (raw[0] == 0x78 && (raw[1] == 0x01 || raw[1] == 0x5E || raw[1] == 0x9C || raw[1] == 0xDA)) {
        size_t out_len = 0;
        void* decoded = tinfl_decompress_mem_to_heap(raw.data(), raw.size(), &out_len, TINFL_FLAG_PARSE_ZLIB_HEADER);
        if (decoded) {
            out.assign(static_cast<const uint8_t*>(decoded), static_cast<const uint8_t*>(decoded) + out_len);
            mz_free(decoded);
            return true;
        }
    }

    // 3. Uncompressed NBT (starts with TAG_Compound = 10)
    if (raw[0] == 10) {
        out = raw;
        return true;
    }

    return false;
}

// =============================================================================
// Minimal, Bounds-Checked Big-Endian Binary NBT DOM
// =============================================================================
struct NbtTag {
    enum Type : uint8_t {
        End = 0,
        Byte = 1,
        Short = 2,
        Int = 3,
        Long = 4,
        Float = 5,
        Double = 6,
        ByteArray = 7,
        String = 8,
        List = 9,
        Compound = 10,
        IntArray = 11,
        LongArray = 12
    };

    Type type = End;
    int64_t num = 0;
    double dbl = 0.0;
    std::string str;
    std::vector<uint8_t> byte_arr;
    std::vector<int32_t> int_arr;
    std::vector<int64_t> long_arr;
    std::vector<NbtTag> list;
    std::unordered_map<std::string, NbtTag> compound;

    const NbtTag* Find(const std::string& key) const {
        if (type != Compound) return nullptr;
        auto it = compound.find(key);
        return it == compound.end() ? nullptr : &it->second;
    }

    int64_t AsInt(int64_t fallback = 0) const {
        if (type == Byte || type == Short || type == Int || type == Long) return num;
        return fallback;
    }

    std::string AsString() const {
        return type == String ? str : std::string{};
    }
};

class NbtReader {
public:
    NbtReader(const uint8_t* data, size_t size) : data_(data), size_(size) {}

    bool ReadRoot(NbtTag& out_root, std::string& out_root_name) {
        uint8_t t = 0;
        if (!ReadU8(t) || t != NbtTag::Compound) return false;
        if (!ReadString(out_root_name)) return false;
        return ReadPayload(NbtTag::Compound, out_root, 0);
    }

private:
    bool ReadU8(uint8_t& v) {
        if (pos_ + 1 > size_) return false;
        v = data_[pos_++];
        return true;
    }

    bool ReadU16(uint16_t& v) {
        if (pos_ + 2 > size_) return false;
        v = static_cast<uint16_t>((static_cast<uint16_t>(data_[pos_]) << 8) | data_[pos_ + 1]);
        pos_ += 2;
        return true;
    }

    bool ReadU32(uint32_t& v) {
        if (pos_ + 4 > size_) return false;
        v = (static_cast<uint32_t>(data_[pos_]) << 24) |
            (static_cast<uint32_t>(data_[pos_ + 1]) << 16) |
            (static_cast<uint32_t>(data_[pos_ + 2]) << 8) |
            static_cast<uint32_t>(data_[pos_ + 3]);
        pos_ += 4;
        return true;
    }

    bool ReadU64(uint64_t& v) {
        if (pos_ + 8 > size_) return false;
        v = (static_cast<uint64_t>(data_[pos_]) << 56) |
            (static_cast<uint64_t>(data_[pos_ + 1]) << 48) |
            (static_cast<uint64_t>(data_[pos_ + 2]) << 40) |
            (static_cast<uint64_t>(data_[pos_ + 3]) << 32) |
            (static_cast<uint64_t>(data_[pos_ + 4]) << 24) |
            (static_cast<uint64_t>(data_[pos_ + 5]) << 16) |
            (static_cast<uint64_t>(data_[pos_ + 6]) << 8) |
            static_cast<uint64_t>(data_[pos_ + 7]);
        pos_ += 8;
        return true;
    }

    bool ReadString(std::string& s) {
        uint16_t len = 0;
        if (!ReadU16(len)) return false;
        if (pos_ + len > size_) return false;
        s.assign(reinterpret_cast<const char*>(data_ + pos_), len);
        pos_ += len;
        return true;
    }

    bool ReadPayload(uint8_t type, NbtTag& out, int depth) {
        if (depth > 64) return false;
        out.type = static_cast<NbtTag::Type>(type);
        switch (type) {
            case NbtTag::End:
                return true;
            case NbtTag::Byte: {
                uint8_t b = 0;
                if (!ReadU8(b)) return false;
                out.num = static_cast<int8_t>(b);
                return true;
            }
            case NbtTag::Short: {
                uint16_t s = 0;
                if (!ReadU16(s)) return false;
                out.num = static_cast<int16_t>(s);
                return true;
            }
            case NbtTag::Int: {
                uint32_t v = 0;
                if (!ReadU32(v)) return false;
                out.num = static_cast<int32_t>(v);
                return true;
            }
            case NbtTag::Long: {
                uint64_t v = 0;
                if (!ReadU64(v)) return false;
                out.num = static_cast<int64_t>(v);
                return true;
            }
            case NbtTag::Float: {
                uint32_t v = 0;
                if (!ReadU32(v)) return false;
                float f = 0.0f;
                std::memcpy(&f, &v, sizeof(float));
                out.dbl = f;
                return true;
            }
            case NbtTag::Double: {
                uint64_t v = 0;
                if (!ReadU64(v)) return false;
                double d = 0.0;
                std::memcpy(&d, &v, sizeof(double));
                out.dbl = d;
                return true;
            }
            case NbtTag::ByteArray: {
                uint32_t raw_len = 0;
                if (!ReadU32(raw_len)) return false;
                const int32_t len = static_cast<int32_t>(raw_len);
                if (len < 0 || pos_ + static_cast<size_t>(len) > size_) return false;
                out.byte_arr.assign(data_ + pos_, data_ + pos_ + len);
                pos_ += static_cast<size_t>(len);
                return true;
            }
            case NbtTag::String:
                return ReadString(out.str);
            case NbtTag::List: {
                uint8_t elem_type = 0;
                uint32_t raw_len = 0;
                if (!ReadU8(elem_type) || !ReadU32(raw_len)) return false;
                const int32_t len = static_cast<int32_t>(raw_len);
                if (len < 0 || static_cast<size_t>(len) > 20'000'000ull) return false;
                out.list.reserve(static_cast<size_t>(len));
                for (int32_t i = 0; i < len; ++i) {
                    NbtTag elem;
                    if (!ReadPayload(elem_type, elem, depth + 1)) return false;
                    out.list.push_back(std::move(elem));
                }
                return true;
            }
            case NbtTag::Compound: {
                while (true) {
                    uint8_t child_type = 0;
                    if (!ReadU8(child_type)) return false;
                    if (child_type == NbtTag::End) break;
                    std::string key;
                    if (!ReadString(key)) return false;
                    NbtTag child;
                    if (!ReadPayload(child_type, child, depth + 1)) return false;
                    out.compound.emplace(std::move(key), std::move(child));
                }
                return true;
            }
            case NbtTag::IntArray: {
                uint32_t raw_len = 0;
                if (!ReadU32(raw_len)) return false;
                const int32_t len = static_cast<int32_t>(raw_len);
                if (len < 0 || pos_ + static_cast<size_t>(len) * 4 > size_) return false;
                out.int_arr.resize(static_cast<size_t>(len));
                for (int32_t i = 0; i < len; ++i) {
                    uint32_t v = 0;
                    if (!ReadU32(v)) return false;
                    out.int_arr[static_cast<size_t>(i)] = static_cast<int32_t>(v);
                }
                return true;
            }
            case NbtTag::LongArray: {
                uint32_t raw_len = 0;
                if (!ReadU32(raw_len)) return false;
                const int32_t len = static_cast<int32_t>(raw_len);
                if (len < 0 || pos_ + static_cast<size_t>(len) * 8 > size_) return false;
                out.long_arr.resize(static_cast<size_t>(len));
                for (int32_t i = 0; i < len; ++i) {
                    uint64_t v = 0;
                    if (!ReadU64(v)) return false;
                    out.long_arr[static_cast<size_t>(i)] = static_cast<int64_t>(v);
                }
                return true;
            }
            default:
                return false;
        }
    }

    const uint8_t* data_ = nullptr;
    size_t size_ = 0;
    size_t pos_ = 0;
};

SchematicBlockState ParseNbtPaletteEntry(const NbtTag& entry) {
    SchematicBlockState st;
    if (const auto* n = entry.Find("Name")) {
        st.name = NormalizeBlockName(n->AsString());
    }
    if (const auto* p = entry.Find("Properties")) {
        if (p->type == NbtTag::Compound) {
            for (const auto& [k, v] : p->compound) {
                st.props[ToLowerAscii(k)] = ToLowerAscii(v.AsString());
            }
        }
    }
    return st;
}

uint16_t InternPalette(SchematicData& out,
                       std::unordered_map<std::string, uint16_t>& dedup,
                       const SchematicBlockState& st) {
    if (st.IsAir()) return 0;
    std::string key = st.name;
    if (!st.props.empty()) {
        std::vector<std::pair<std::string, std::string>> sorted(st.props.begin(), st.props.end());
        std::sort(sorted.begin(), sorted.end());
        key.push_back('[');
        for (size_t i = 0; i < sorted.size(); ++i) {
            if (i > 0) key.push_back(',');
            key += sorted[i].first + "=" + sorted[i].second;
        }
        key.push_back(']');
    }
    auto it = dedup.find(key);
    if (it != dedup.end()) return it->second;
    if (out.palette.size() >= 65534) return 0;
    const uint16_t id = static_cast<uint16_t>(out.palette.size());
    out.palette.push_back(st);
    dedup.emplace(std::move(key), id);
    return id;
}

void FinalizeMaterials(SchematicData& out) {
    std::unordered_map<std::string, int> counts;
    int total = 0;
    for (uint16_t pid : out.blocks) {
        if (pid == 0 || pid >= out.palette.size()) continue;
        const auto& st = out.palette[pid];
        if (st.IsAir()) continue;
        ++total;
        ++counts[st.name];
    }
    out.total_blocks = total;
    out.materials.clear();
    out.materials.reserve(counts.size());
    for (auto& [bname, cnt] : counts) {
        out.materials.push_back({bname, cnt});
    }
    std::sort(out.materials.begin(), out.materials.end(),
              [](const SchematicMaterialCount& a, const SchematicMaterialCount& b) {
                  if (a.count != b.count) return a.count > b.count;
                  return a.block_name < b.block_name;
              });
}

// -----------------------------------------------------------------------------
// 1. Litematica (.litematic)
// -----------------------------------------------------------------------------
bool ParseLitematic(const NbtTag& root, SchematicData& out) {
    const auto* regions = root.Find("Regions");
    if (!regions || regions->type != NbtTag::Compound || regions->compound.empty()) {
        out.error = "Litematic file contains no Regions.";
        return false;
    }

    if (const auto* meta = root.Find("Metadata")) {
        if (const auto* n = meta->Find("Name")) out.name = n->AsString();
        if (const auto* a = meta->Find("Author")) out.author = a->AsString();
    }

    struct RegionBox {
        const NbtTag* tag = nullptr;
        int min_x = 0, min_y = 0, min_z = 0;
        int sx = 0, sy = 0, sz = 0;
    };

    std::vector<RegionBox> boxes;
    int g_min_x = std::numeric_limits<int>::max();
    int g_min_y = std::numeric_limits<int>::max();
    int g_min_z = std::numeric_limits<int>::max();
    int g_max_x = std::numeric_limits<int>::min();
    int g_max_y = std::numeric_limits<int>::min();
    int g_max_z = std::numeric_limits<int>::min();

    for (const auto& [rname, rtag] : regions->compound) {
        const auto* pos_tag = rtag.Find("Position");
        const auto* size_tag = rtag.Find("Size");
        if (!pos_tag || !size_tag) { out.error = "Missing Litematica region bounds."; return false; }

        const int px = static_cast<int>(pos_tag->Find("x") ? pos_tag->Find("x")->AsInt() : 0);
        const int py = static_cast<int>(pos_tag->Find("y") ? pos_tag->Find("y")->AsInt() : 0);
        const int pz = static_cast<int>(pos_tag->Find("z") ? pos_tag->Find("z")->AsInt() : 0);

        const int raw_sx = static_cast<int>(size_tag->Find("x") ? size_tag->Find("x")->AsInt() : 0);
        const int raw_sy = static_cast<int>(size_tag->Find("y") ? size_tag->Find("y")->AsInt() : 0);
        const int raw_sz = static_cast<int>(size_tag->Find("z") ? size_tag->Find("z")->AsInt() : 0);

        const int sx = std::abs(raw_sx);
        const int sy = std::abs(raw_sy);
        const int sz = std::abs(raw_sz);
        if (sx <= 0 || sy <= 0 || sz <= 0) { out.error = "Empty Litematica region."; return false; }

        const int rx0 = raw_sx < 0 ? (px + raw_sx + 1) : px;
        const int ry0 = raw_sy < 0 ? (py + raw_sy + 1) : py;
        const int rz0 = raw_sz < 0 ? (pz + raw_sz + 1) : pz;

        g_min_x = std::min(g_min_x, rx0);
        g_min_y = std::min(g_min_y, ry0);
        g_min_z = std::min(g_min_z, rz0);
        g_max_x = std::max(g_max_x, rx0 + sx);
        g_max_y = std::max(g_max_y, ry0 + sy);
        g_max_z = std::max(g_max_z, rz0 + sz);

        boxes.push_back({&rtag, rx0, ry0, rz0, sx, sy, sz});
    }

    if (boxes.empty()) {
        out.error = "Litematic regions have zero volume.";
        return false;
    }

    const int W = g_max_x - g_min_x;
    const int H = g_max_y - g_min_y;
    const int L = g_max_z - g_min_z;
    const size_t total_voxels = static_cast<size_t>(W) * static_cast<size_t>(H) * static_cast<size_t>(L);
    if (W <= 0 || H <= 0 || L <= 0 || total_voxels > kMaxVoxelCount) {
        out.error = "Schematic dimensions are too large to preview in 3D.";
        return false;
    }

    out.format = "litematic";
    out.width = W;
    out.height = H;
    out.length = L;
    out.palette.clear();
    out.palette.push_back({"minecraft:air", {}});
    out.blocks.assign(total_voxels, 0);

    std::unordered_map<std::string, uint16_t> dedup;

    for (const auto& rb : boxes) {
        const auto* pal_tag = rb.tag->Find("BlockStatePalette");
        const auto* states_tag = rb.tag->Find("BlockStates");
        if (!pal_tag || pal_tag->type != NbtTag::List || !states_tag || states_tag->type != NbtTag::LongArray) {
            out.error = "Missing Litematica region block data.";
            return false;
        }
        const size_t pal_size = pal_tag->list.size();
        if (pal_size == 0) { out.error = "Empty Litematica palette."; return false; }

        std::vector<uint16_t> local_map(pal_size, 0);
        for (size_t i = 0; i < pal_size; ++i) {
            local_map[i] = InternPalette(out, dedup, ParseNbtPaletteEntry(pal_tag->list[i]));
        }

        // Litematica bit-width: max(2, ceil(log2(pal_size)))
        int bits = 2;
        while ((1ull << bits) < pal_size && bits < 32) ++bits;
        const uint64_t mask = (1ull << bits) - 1ull;
        const auto& longs = states_tag->long_arr;

        const size_t reg_vol = static_cast<size_t>(rb.sx) * static_cast<size_t>(rb.sy) * static_cast<size_t>(rb.sz);
        if (longs.size() < (reg_vol * bits + 63) / 64) {
            out.error = "Incomplete Litematica block data.";
            return false;
        }
        for (size_t idx = 0; idx < reg_vol; ++idx) {
            const uint64_t bit_pos = static_cast<uint64_t>(idx) * static_cast<uint64_t>(bits);
            const size_t long_idx = static_cast<size_t>(bit_pos >> 6);
            const unsigned int bit_off = static_cast<unsigned int>(bit_pos & 63ull);
            if (long_idx >= longs.size()) break;

            uint64_t val = static_cast<uint64_t>(longs[long_idx]) >> bit_off;
            if (bit_off + static_cast<unsigned int>(bits) > 64u && (long_idx + 1) < longs.size()) {
                val |= static_cast<uint64_t>(longs[long_idx + 1]) << (64u - bit_off);
            }
            val &= mask;
            if (val >= pal_size) { out.error = "Invalid Litematica palette index."; return false; }
            const uint16_t global_id = local_map[static_cast<size_t>(val)];
            if (global_id == 0) continue;

            const int lx = static_cast<int>(idx % static_cast<size_t>(rb.sx));
            const size_t rem = idx / static_cast<size_t>(rb.sx);
            const int lz = static_cast<int>(rem % static_cast<size_t>(rb.sz));
            const int ly = static_cast<int>(rem / static_cast<size_t>(rb.sz));

            const int gx = (rb.min_x - g_min_x) + lx;
            const int gy = (rb.min_y - g_min_y) + ly;
            const int gz = (rb.min_z - g_min_z) + lz;
            const size_t gidx = (static_cast<size_t>(gy) * static_cast<size_t>(L) + static_cast<size_t>(gz)) *
                                    static_cast<size_t>(W) +
                                static_cast<size_t>(gx);
            if (gidx < out.blocks.size()) {
                out.blocks[gidx] = global_id;
            }
        }
    }

    FinalizeMaterials(out);
    out.ok = true;
    return true;
}

// -----------------------------------------------------------------------------
// 2. Sponge Schematic (.schem v2 & v3)
// -----------------------------------------------------------------------------
bool ParseSpongeSchem(const NbtTag& root, SchematicData& out) {
    // Sponge v3 may wrap everything under a "Schematic" compound
    const NbtTag* base = &root;
    if (const auto* inner = root.Find("Schematic"); inner && inner->type == NbtTag::Compound) {
        base = inner;
    }

    const int W = static_cast<int>(base->Find("Width") ? base->Find("Width")->AsInt() : 0);
    const int H = static_cast<int>(base->Find("Height") ? base->Find("Height")->AsInt() : 0);
    const int L = static_cast<int>(base->Find("Length") ? base->Find("Length")->AsInt() : 0);
    if (W <= 0 || H <= 0 || L <= 0) {
        out.error = "Invalid Sponge schematic dimensions.";
        return false;
    }
    const size_t total_voxels = static_cast<size_t>(W) * static_cast<size_t>(H) * static_cast<size_t>(L);
    if (total_voxels > kMaxVoxelCount) {
        out.error = "Schematic dimensions are too large to preview in 3D.";
        return false;
    }

    if (const auto* meta = base->Find("Metadata")) {
        if (const auto* n = meta->Find("Name")) out.name = n->AsString();
        if (const auto* a = meta->Find("Author")) out.author = a->AsString();
    }

    const NbtTag* pal_tag = base->Find("Palette");
    const NbtTag* data_tag = base->Find("BlockData");
    if ((!pal_tag || !data_tag) && base->Find("Blocks")) {
        const auto* blocks_c = base->Find("Blocks");
        if (blocks_c && blocks_c->type == NbtTag::Compound) {
            pal_tag = blocks_c->Find("Palette");
            data_tag = blocks_c->Find("Data");
        }
    }
    if (!pal_tag || pal_tag->type != NbtTag::Compound || !data_tag || data_tag->type != NbtTag::ByteArray) {
        out.error = "Sponge schematic is missing Palette or BlockData.";
        return false;
    }

    out.format = "schem";
    out.width = W;
    out.height = H;
    out.length = L;
    out.palette.clear();
    out.palette.push_back({"minecraft:air", {}});
    out.blocks.assign(total_voxels, 0);

    std::unordered_map<std::string, uint16_t> dedup;
    std::unordered_map<int, uint16_t> index_map;
    for (const auto& [block_str, id_tag] : pal_tag->compound) {
        const int raw_id = static_cast<int>(id_tag.AsInt(-1));
        if (raw_id < 0) continue;
        index_map[raw_id] = InternPalette(out, dedup, ParseBlockStateString(block_str));
    }

    const auto& bytes = data_tag->byte_arr;
    size_t bpos = 0;
    for (size_t i = 0; i < total_voxels; ++i) {
        uint32_t value = 0;
        for (unsigned shift = 0; ; shift += 7) {
            if (bpos == bytes.size()) {
                out.error = "Incomplete Sponge block data.";
                return false;
            }
            const uint8_t byte = bytes[bpos++];
            if (shift == 28 && byte > 7) {
                out.error = "Invalid Sponge block index.";
                return false;
            }
            value |= static_cast<uint32_t>(byte & 0x7f) << shift;
            if (!(byte & 0x80)) break;
        }
        auto it = index_map.find(static_cast<int>(value));
        if (it == index_map.end()) {
            out.error = "Unknown Sponge palette index.";
            return false;
        }
        out.blocks[i] = it->second;
    }
    if (bpos != bytes.size()) {
        out.error = "Unexpected trailing Sponge block data.";
        return false;
    }

    FinalizeMaterials(out);
    out.ok = true;
    return true;
}

// -----------------------------------------------------------------------------
// 3. Vanilla Structure Block (.nbt)
// -----------------------------------------------------------------------------
bool ParseStructureNbt(const NbtTag& root, SchematicData& out) {
    const auto* size_tag = root.Find("size");
    const auto* pal_tag = root.Find("palette");
    const auto* blocks_tag = root.Find("blocks");
    if (!size_tag || size_tag->type != NbtTag::List || size_tag->list.size() < 3 ||
        !pal_tag || pal_tag->type != NbtTag::List ||
        !blocks_tag || blocks_tag->type != NbtTag::List) {
        out.error = "Invalid Minecraft structure NBT file.";
        return false;
    }

    const int W = static_cast<int>(size_tag->list[0].AsInt());
    const int H = static_cast<int>(size_tag->list[1].AsInt());
    const int L = static_cast<int>(size_tag->list[2].AsInt());
    if (W <= 0 || H <= 0 || L <= 0) {
        out.error = "Structure NBT has invalid dimensions.";
        return false;
    }
    const size_t total_voxels = static_cast<size_t>(W) * static_cast<size_t>(H) * static_cast<size_t>(L);
    if (total_voxels > kMaxVoxelCount) {
        out.error = "Structure dimensions are too large to preview in 3D.";
        return false;
    }

    if (const auto* a = root.Find("author")) out.author = a->AsString();

    out.format = "nbt";
    out.width = W;
    out.height = H;
    out.length = L;
    out.palette.clear();
    out.palette.push_back({"minecraft:air", {}});
    out.blocks.assign(total_voxels, 0);

    std::unordered_map<std::string, uint16_t> dedup;
    std::vector<uint16_t> local_map(pal_tag->list.size(), 0);
    for (size_t i = 0; i < pal_tag->list.size(); ++i) {
        local_map[i] = InternPalette(out, dedup, ParseNbtPaletteEntry(pal_tag->list[i]));
    }

    for (const auto& b : blocks_tag->list) {
        const auto* pos = b.Find("pos");
        const auto* state = b.Find("state");
        if (!pos || pos->type != NbtTag::List || pos->list.size() < 3 || !state) {
            out.error = "Incomplete structure block entry.";
            return false;
        }
        const int x = static_cast<int>(pos->list[0].AsInt());
        const int y = static_cast<int>(pos->list[1].AsInt());
        const int z = static_cast<int>(pos->list[2].AsInt());
        const int st_idx = static_cast<int>(state->AsInt(-1));
        if (x < 0 || y < 0 || z < 0 || x >= W || y >= H || z >= L ||
            st_idx < 0 || static_cast<size_t>(st_idx) >= local_map.size()) {
            out.error = "Invalid structure block position or palette index.";
            return false;
        }
        const uint16_t gid = local_map[static_cast<size_t>(st_idx)];
        if (gid == 0) continue;
        const size_t gidx = (static_cast<size_t>(y) * static_cast<size_t>(L) + static_cast<size_t>(z)) *
                                static_cast<size_t>(W) +
                            static_cast<size_t>(x);
        out.blocks[gidx] = gid;
    }

    FinalizeMaterials(out);
    out.ok = true;
    return true;
}

// -----------------------------------------------------------------------------
// 4. Legacy MCEdit (.schematic)
// -----------------------------------------------------------------------------
std::string LegacyBlockIdToModern(uint8_t id, uint8_t meta) {
    switch (id) {
        case 0: return "minecraft:air";
        case 1:
            switch (meta) {
                case 1: return "minecraft:granite";
                case 2: return "minecraft:polished_granite";
                case 3: return "minecraft:diorite";
                case 4: return "minecraft:polished_diorite";
                case 5: return "minecraft:andesite";
                case 6: return "minecraft:polished_andesite";
                default: return "minecraft:stone";
            }
        case 2: return "minecraft:grass_block";
        case 3: return meta == 2 ? "minecraft:podzol" : "minecraft:dirt";
        case 4: return "minecraft:cobblestone";
        case 5:
            switch (meta) {
                case 1: return "minecraft:spruce_planks";
                case 2: return "minecraft:birch_planks";
                case 3: return "minecraft:jungle_planks";
                case 4: return "minecraft:acacia_planks";
                case 5: return "minecraft:dark_oak_planks";
                default: return "minecraft:oak_planks";
            }
        case 7: return "minecraft:bedrock";
        case 8: case 9: return "minecraft:water";
        case 10: case 11: return "minecraft:lava";
        case 12: return meta == 1 ? "minecraft:red_sand" : "minecraft:sand";
        case 13: return "minecraft:gravel";
        case 14: return "minecraft:gold_ore";
        case 15: return "minecraft:iron_ore";
        case 16: return "minecraft:coal_ore";
        case 17:
            switch (meta & 3) {
                case 1: return "minecraft:spruce_log";
                case 2: return "minecraft:birch_log";
                case 3: return "minecraft:jungle_log";
                default: return "minecraft:oak_log";
            }
        case 18: return "minecraft:oak_leaves";
        case 20: return "minecraft:glass";
        case 24: return "minecraft:sandstone";
        case 35: {
            static const char* kWool[16] = {
                "minecraft:white_wool", "minecraft:orange_wool", "minecraft:magenta_wool", "minecraft:light_blue_wool",
                "minecraft:yellow_wool", "minecraft:lime_wool", "minecraft:pink_wool", "minecraft:gray_wool",
                "minecraft:light_gray_wool", "minecraft:cyan_wool", "minecraft:purple_wool", "minecraft:blue_wool",
                "minecraft:brown_wool", "minecraft:green_wool", "minecraft:red_wool", "minecraft:black_wool"
            };
            return kWool[meta & 15];
        }
        case 41: return "minecraft:gold_block";
        case 42: return "minecraft:iron_block";
        case 43: return "minecraft:smooth_stone";
        case 44: return "minecraft:stone_slab";
        case 45: return "minecraft:bricks";
        case 46: return "minecraft:tnt";
        case 47: return "minecraft:bookshelf";
        case 48: return "minecraft:mossy_cobblestone";
        case 49: return "minecraft:obsidian";
        case 50: return "minecraft:torch";
        case 53: return "minecraft:oak_stairs";
        case 54: return "minecraft:chest";
        case 57: return "minecraft:diamond_block";
        case 58: return "minecraft:crafting_table";
        case 61: case 62: return "minecraft:furnace";
        case 67: return "minecraft:cobblestone_stairs";
        case 79: return "minecraft:ice";
        case 80: return "minecraft:snow_block";
        case 82: return "minecraft:clay";
        case 85: return "minecraft:oak_fence";
        case 87: return "minecraft:netherrack";
        case 88: return "minecraft:soul_sand";
        case 89: return "minecraft:glowstone";
        case 95: return "minecraft:white_stained_glass";
        case 98: return "minecraft:stone_bricks";
        case 109: return "minecraft:stone_brick_stairs";
        case 112: return "minecraft:nether_bricks";
        case 121: return "minecraft:end_stone";
        case 133: return "minecraft:emerald_block";
        case 152: return "minecraft:redstone_block";
        case 155: return "minecraft:quartz_block";
        case 159: return "minecraft:terracotta";
        case 162: return (meta & 1) ? "minecraft:dark_oak_log" : "minecraft:acacia_log";
        case 168: return "minecraft:prismarine";
        case 169: return "minecraft:sea_lantern";
        case 170: return "minecraft:hay_block";
        case 172: return "minecraft:terracotta";
        case 173: return "minecraft:coal_block";
        case 174: return "minecraft:packed_ice";
        case 251: return "minecraft:white_concrete";
        default: return "minecraft:stone";
    }
}

bool ParseLegacySchematic(const NbtTag& root, SchematicData& out) {
    const int W = static_cast<int>(root.Find("Width") ? root.Find("Width")->AsInt() : 0);
    const int H = static_cast<int>(root.Find("Height") ? root.Find("Height")->AsInt() : 0);
    const int L = static_cast<int>(root.Find("Length") ? root.Find("Length")->AsInt() : 0);
    const auto* blocks_tag = root.Find("Blocks");
    const auto* data_tag = root.Find("Data");
    if (W <= 0 || H <= 0 || L <= 0 || !blocks_tag || blocks_tag->type != NbtTag::ByteArray) {
        out.error = "Invalid legacy .schematic file.";
        return false;
    }
    const size_t total_voxels = static_cast<size_t>(W) * static_cast<size_t>(H) * static_cast<size_t>(L);
    if (total_voxels > kMaxVoxelCount) {
        out.error = "Schematic dimensions are too large to preview in 3D.";
        return false;
    }

    out.format = "schematic";
    out.width = W;
    out.height = H;
    out.length = L;
    out.palette.clear();
    out.palette.push_back({"minecraft:air", {}});
    out.blocks.assign(total_voxels, 0);

    std::unordered_map<std::string, uint16_t> dedup;
    const auto& b = blocks_tag->byte_arr;
    const bool has_meta = data_tag && data_tag->type == NbtTag::ByteArray && data_tag->byte_arr.size() == b.size();
    if (b.size() != total_voxels || (data_tag && !has_meta)) {
        out.error = "Incorrect legacy schematic block count.";
        return false;
    }
    const size_t n = total_voxels;
    for (size_t i = 0; i < n; ++i) {
        if (b[i] == 0) continue;
        const uint8_t meta = has_meta ? data_tag->byte_arr[i] : 0;
        SchematicBlockState st;
        st.name = LegacyBlockIdToModern(b[i], meta);
        out.blocks[i] = InternPalette(out, dedup, st);
    }

    FinalizeMaterials(out);
    out.ok = true;
    return true;
}

} // namespace

SchematicData ParseSchematicFile(const std::filesystem::path& file_path) {
    SchematicData out;
    out.name = file_path.stem().string();

    std::ifstream f(file_path, std::ios::binary | std::ios::ate);
    if (!f) {
        out.error = "Could not open schematic file.";
        return out;
    }
    const auto fsize = f.tellg();
    if (fsize <= 0 || fsize > 128 * 1024 * 1024) {
        out.error = "Schematic file is empty or exceeds 128 MB.";
        return out;
    }
    f.seekg(0, std::ios::beg);
    std::vector<uint8_t> raw(static_cast<size_t>(fsize));
    if (!f.read(reinterpret_cast<char*>(raw.data()), fsize)) {
        out.error = "Failed to read schematic file.";
        return out;
    }

    std::vector<uint8_t> nbt_bytes;
    if (!DecompressGzipOrZlibOrRaw(raw, nbt_bytes) || nbt_bytes.empty()) {
        out.error = "Failed to decompress schematic NBT payload.";
        return out;
    }

    NbtTag root;
    std::string root_name;
    NbtReader reader(nbt_bytes.data(), nbt_bytes.size());
    if (!reader.ReadRoot(root, root_name)) {
        out.error = "Invalid or corrupted NBT structure.";
        return out;
    }

    // Auto-detect format by NBT structure (more reliable than file extension alone!)
    if (root.Find("Regions")) {
        ParseLitematic(root, out);
    } else if (root.Find("Schematic") || root.Find("Palette") ||
               (root.Find("Blocks") && root.Find("Blocks")->type == NbtTag::Compound)) {
        ParseSpongeSchem(root, out);
    } else if (root.Find("size") && root.Find("palette") && root.Find("blocks")) {
        ParseStructureNbt(root, out);
    } else if (root.Find("Blocks") && root.Find("Blocks")->type == NbtTag::ByteArray) {
        ParseLegacySchematic(root, out);
    } else {
        out.error = "Unsupported schematic NBT format.";
    }

    if (out.name.empty()) {
        out.name = file_path.stem().string();
    }
    return out;
}

} // namespace blaze::core
