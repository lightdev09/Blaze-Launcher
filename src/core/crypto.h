#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace blaze::crypto {

// Compute lowercase hex SHA-1 / SHA-512 digest of bytes or a file
std::string Sha1Hex(const uint8_t* data, size_t len);
std::string Sha1Hex(const std::string& data);
std::optional<std::string> Sha1FileHex(const std::filesystem::path& path);
std::optional<std::string> Sha512FileHex(const std::filesystem::path& path);

// Compute raw 32-byte SHA-256 digest (used for OAuth2 PKCE S256 challenge)
std::array<uint8_t, 32> Sha256Bytes(const std::string& data);

// Deterministic Minecraft offline UUID v3 from username ("OfflinePlayer:<name>")
std::string OfflineMinecraftUuid(const std::string& username);

// Base64 & RFC 4648 URL-safe Base64 (no padding)
std::string Base64Encode(const std::vector<uint8_t>& bytes);
std::string Base64UrlEncode(const uint8_t* data, size_t len);
std::optional<std::vector<uint8_t>> Base64Decode(const std::string& b64);

// OAuth2 PKCE helpers
std::string GeneratePkceVerifier();
std::string ComputePkceChallenge(const std::string& verifier);

// OS-level secret encryption (Windows DPAPI CurrentUser) -> Base64 string
std::string ProtectSecret(const std::string& plaintext);
std::string UnprotectSecret(const std::string& protected_b64);

} // namespace blaze::crypto
