#pragma once

#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace blaze::crypto {

// Compute lowercase hex SHA-1 digest of bytes or a file
std::string Sha1Hex(const uint8_t* data, size_t len);
std::string Sha1Hex(const std::string& data);
std::optional<std::string> Sha1FileHex(const std::filesystem::path& path);

// Deterministic Minecraft offline UUID v3 from username ("OfflinePlayer:<name>")
std::string OfflineMinecraftUuid(const std::string& username);

// Base64 encode/decode
std::string Base64Encode(const std::vector<uint8_t>& bytes);
std::optional<std::vector<uint8_t>> Base64Decode(const std::string& b64);

// OS-level secret encryption (Windows DPAPI CurrentUser) -> Base64 string
std::string ProtectSecret(const std::string& plaintext);
std::string UnprotectSecret(const std::string& protected_b64);

} // namespace blaze::crypto
