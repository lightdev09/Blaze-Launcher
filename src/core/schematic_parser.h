#pragma once

#include <cstdint>
#include <filesystem>
#include <string>
#include <unordered_map>
#include <vector>

namespace blaze::core {

struct SchematicBlockState {
    std::string name; // e.g. "minecraft:oak_stairs"
    std::unordered_map<std::string, std::string> props;

    bool IsAir() const;
};

struct SchematicMaterialCount {
    std::string block_name;
    int count = 0;
};

struct SchematicData {
    bool ok = false;
    std::string error;
    std::string format; // "litematic" | "schem" | "nbt" | "schematic"
    std::string name;
    std::string author;

    int width = 0;  // X
    int height = 0; // Y
    int length = 0; // Z
    int total_blocks = 0;

    // Palette index 0 is always "minecraft:air".
    std::vector<SchematicBlockState> palette;
    // Flat voxel array: index = (y * length + z) * width + x.
    std::vector<uint16_t> blocks;
    // Sorted descending by count (excluding air).
    std::vector<SchematicMaterialCount> materials;

    inline uint16_t At(int x, int y, int z) const {
        if (x < 0 || y < 0 || z < 0 || x >= width || y >= height || z >= length) return 0;
        const size_t idx = (static_cast<size_t>(y) * static_cast<size_t>(length) + static_cast<size_t>(z)) *
                               static_cast<size_t>(width) +
                           static_cast<size_t>(x);
        return idx < blocks.size() ? blocks[idx] : 0;
    }
};

// Parses .litematic (Litematica), .schem (Sponge v2/v3), .nbt (Vanilla Structure),
// and legacy .schematic (MCEdit) files into a unified voxel grid.
SchematicData ParseSchematicFile(const std::filesystem::path& file_path);

} // namespace blaze::core
