#include "auth/skin_cape_service.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <fstream>

namespace blaze::auth {

namespace {

using json = nlohmann::json;

std::filesystem::path WardrobeDir() {
    auto d = paths::DataDir() / "skins_library";
    std::error_code ec;
    std::filesystem::create_directories(d, ec);
    return d;
}

std::filesystem::path WardrobeJsonPath() {
    return WardrobeDir() / "wardrobe.json";
}

std::string MakeTimeId() {
    auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                  std::chrono::system_clock::now().time_since_epoch())
                  .count();
    return "skin_" + std::to_string(ms);
}

bool ReadFileBytes(const std::filesystem::path& p, std::vector<uint8_t>& out_bytes) {
    std::ifstream ifs(p, std::ios::binary);
    if (!ifs) return false;
    out_bytes.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    return !out_bytes.empty();
}

bool ValidateMinecraftSkinPng(const std::filesystem::path& p, std::string& out_error) {
    std::ifstream ifs(p, std::ios::binary);
    uint8_t hdr[24]{};
    if (!ifs || !ifs.read(reinterpret_cast<char*>(hdr), 24)) {
        out_error = "Selected file could not be read as a PNG image.";
        return false;
    }
    static constexpr uint8_t kPngSig[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    if (std::memcmp(hdr, kPngSig, 8) != 0) {
        out_error = "Selected file is not a valid PNG image.";
        return false;
    }
    uint32_t w = (static_cast<uint32_t>(hdr[16]) << 24) | (static_cast<uint32_t>(hdr[17]) << 16) |
                 (static_cast<uint32_t>(hdr[18]) << 8)  | static_cast<uint32_t>(hdr[19]);
    uint32_t h = (static_cast<uint32_t>(hdr[20]) << 24) | (static_cast<uint32_t>(hdr[21]) << 16) |
                 (static_cast<uint32_t>(hdr[22]) << 8)  | static_cast<uint32_t>(hdr[23]);
    const bool ok = (w == 64 && (h == 64 || h == 32)) || (w == 128 && (h == 128 || h == 64));
    if (!ok) {
        out_error = "Invalid skin dimensions (" + std::to_string(w) + "x" + std::to_string(h) +
                    "). Minecraft skins must be 64x64, 64x32, or 128x128 PNG textures.";
        return false;
    }
    return true;
}

} // namespace

std::vector<WardrobeSkin> SkinCapeService::LoadWardrobe() {
    std::vector<WardrobeSkin> out;
    std::ifstream ifs(WardrobeJsonPath());
    if (!ifs) return out;
    try {
        json j;
        ifs >> j;
        if (j.is_array()) {
            for (const auto& item : j) {
                WardrobeSkin s;
                s.id = item.value("id", "");
                s.name = item.value("name", "Skin");
                s.png_path = item.value("png_path", "");
                s.slim = item.value("slim", false);
                std::error_code ec;
                if (!s.id.empty() && !s.png_path.empty() && std::filesystem::exists(s.png_path, ec)) {
                    out.push_back(std::move(s));
                }
            }
        }
    } catch (...) {}
    return out;
}

void SkinCapeService::SaveWardrobe(const std::vector<WardrobeSkin>& list) {
    json arr = json::array();
    for (const auto& s : list) {
        arr.push_back({
            {"id", s.id},
            {"name", s.name},
            {"png_path", s.png_path},
            {"slim", s.slim}
        });
    }
    std::ofstream ofs(WardrobeJsonPath(), std::ios::trunc);
    if (ofs) ofs << arr.dump(2);
}

bool SkinCapeService::AddLocalSkinToWardrobe(const std::filesystem::path& source_png,
                                             const std::string& custom_label,
                                             bool slim,
                                             WardrobeSkin& out_skin,
                                             std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(source_png, ec)) {
        out_error = "Selected PNG file does not exist.";
        return false;
    }
    if (!ValidateMinecraftSkinPng(source_png, out_error)) {
        return false;
    }

    std::string id = MakeTimeId();
    auto dst = WardrobeDir() / (id + ".png");
    std::filesystem::remove(dst, ec);
    std::filesystem::copy_file(source_png, dst, std::filesystem::copy_options::overwrite_existing, ec);
    if (ec) {
        out_error = "Failed to copy skin PNG into wardrobe: " + ec.message();
        return false;
    }

    out_skin.id = id;
    out_skin.name = custom_label.empty() ? source_png.stem().string() : custom_label;
    out_skin.png_path = dst.string();
    out_skin.slim = slim;

    auto list = LoadWardrobe();
    list.insert(list.begin(), out_skin);
    SaveWardrobe(list);
    return true;
}

bool SkinCapeService::ImportSkinByUsername(const std::string& mc_username,
                                           WardrobeSkin& out_skin,
                                           std::string& out_error) {
    if (mc_username.empty()) {
        out_error = "Enter a Minecraft Java username first.";
        return false;
    }

    auto uuid_resp = http::Client::Get(
        "https://api.mojang.com/users/profiles/minecraft/" + http::Client::UrlEncode(mc_username));
    if (!uuid_resp.Ok()) {
        out_error = "Player '" + mc_username + "' not found on Mojang servers.";
        return false;
    }

    std::string uuid;
    std::string resolved_name = mc_username;
    try {
        auto uj = json::parse(uuid_resp.body);
        uuid = uj.at("id").get<std::string>();
        resolved_name = uj.value("name", mc_username);
    } catch (...) {
        out_error = "Could not parse Mojang UUID lookup.";
        return false;
    }

    auto sess_resp = http::Client::Get(
        "https://sessionserver.mojang.com/session/minecraft/profile/" + http::Client::UrlEncode(uuid));
    if (!sess_resp.Ok()) {
        out_error = "Failed to query SessionServer texture profile for " + resolved_name + ".";
        return false;
    }

    std::string skin_url;
    bool is_slim = false;
    try {
        auto sj = json::parse(sess_resp.body);
        if (sj.contains("properties") && sj["properties"].is_array()) {
            for (const auto& prop : sj["properties"]) {
                if (prop.value("name", "") == "textures") {
                    auto decoded = crypto::Base64Decode(prop.value("value", ""));
                    if (!decoded) break;
                    std::string tex_json_str(decoded->begin(), decoded->end());
                    auto tj = json::parse(tex_json_str);
                    if (tj.contains("textures") && tj["textures"].contains("SKIN")) {
                        const auto& skin_obj = tj["textures"]["SKIN"];
                        skin_url = skin_obj.value("url", "");
                        if (skin_obj.contains("metadata") && skin_obj["metadata"].is_object()) {
                            is_slim = (skin_obj["metadata"].value("model", "") == "slim");
                        }
                    }
                    break;
                }
            }
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to decode player texture property: ") + e.what();
        return false;
    }

    if (skin_url.empty()) {
        out_error = resolved_name + " uses the default skin (no custom skin texture URL).";
        return false;
    }

    std::string id = MakeTimeId();
    auto dst = WardrobeDir() / (id + ".png");
    if (!http::Client::DownloadFile(skin_url, dst, out_error)) {
        return false;
    }

    out_skin.id = id;
    out_skin.name = resolved_name;
    out_skin.png_path = dst.string();
    out_skin.slim = is_slim;

    auto list = LoadWardrobe();
    list.insert(list.begin(), out_skin);
    SaveWardrobe(list);
    return true;
}

bool SkinCapeService::RemoveFromWardrobe(const std::string& skin_id) {
    auto list = LoadWardrobe();
    auto it = std::find_if(list.begin(), list.end(), [&](const WardrobeSkin& s) { return s.id == skin_id; });
    if (it == list.end()) return false;
    std::error_code ec;
    std::filesystem::remove(it->png_path, ec);
    list.erase(it);
    SaveWardrobe(list);
    return true;
}

bool SkinCapeService::EquipSkinFromFile(const std::filesystem::path& png_path,
                                        bool slim,
                                        const std::string& ms_client_id,
                                        Account& in_out_account,
                                        std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(png_path, ec)) {
        out_error = "Skin PNG file not found: " + png_path.string();
        return false;
    }
    if (!ValidateMinecraftSkinPng(png_path, out_error)) {
        return false;
    }

    if (!in_out_account.is_microsoft) {
        // Local/Offline profile: write to a fresh unique cache filename so MinGW copy_file never
        // fails with "File exists" AND QML's activeSkinPath binding refreshes immediately every time!
        std::filesystem::create_directories(paths::SkinsCacheDir(), ec);
        auto dst = paths::SkinsCacheDir() / (in_out_account.id + "_" + MakeTimeId() + ".png");
        std::filesystem::remove(dst, ec);
        std::filesystem::copy_file(png_path, dst, std::filesystem::copy_options::overwrite_existing, ec);
        if (ec) {
            out_error = "Could not copy skin PNG to cache: " + ec.message();
            return false;
        }
        // Clean up previous cached skin file if it was inside SkinsCacheDir
        if (!in_out_account.cached_skin_path.empty()) {
            std::filesystem::path prev(in_out_account.cached_skin_path);
            if (prev.parent_path() == paths::SkinsCacheDir() && prev != dst) {
                std::filesystem::remove(prev, ec);
            }
        }
        in_out_account.cached_skin_path = dst.string();
        in_out_account.skin_slim = slim;
        return true;
    }

    if (!MicrosoftAuth::EnsureFreshToken(ms_client_id, in_out_account, nullptr, out_error)) {
        return false;
    }

    std::vector<uint8_t> png_bytes;
    if (!ReadFileBytes(png_path, png_bytes)) {
        out_error = "Failed to read skin PNG bytes.";
        return false;
    }

    auto resp = http::Client::PostMultipart(
        "https://api.minecraftservices.com/minecraft/profile/skins",
        {{"variant", slim ? "slim" : "classic"}},
        "file",
        "skin.png",
        "image/png",
        png_bytes,
        {{"Authorization", "Bearer " + in_out_account.mc_access_token}});

    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Mojang Skin Upload API returned HTTP " + std::to_string(resp.status_code) + ": " + resp.body)
                        : resp.error;
        return false;
    }

    return MicrosoftAuth::RefreshMinecraftProfile(in_out_account, out_error);
}

bool SkinCapeService::EquipOwnedCape(const std::string& cape_id,
                                     const std::string& ms_client_id,
                                     Account& in_out_account,
                                     std::string& out_error) {
    if (!in_out_account.is_microsoft) {
        out_error = "Official capes are tied to a Microsoft Minecraft: Java Edition account. Sign in with Microsoft to equip owned capes.";
        return false;
    }

    if (!MicrosoftAuth::EnsureFreshToken(ms_client_id, in_out_account, nullptr, out_error)) {
        return false;
    }

    json body = {{"capeId", cape_id}};
    auto resp = http::Client::PutJson(
        "https://api.minecraftservices.com/minecraft/profile/capes/active",
        body.dump(),
        {{"Authorization", "Bearer " + in_out_account.mc_access_token}});

    if (!resp.Ok()) {
        if (!resp.error.empty()) {
            out_error = resp.error;
        } else if (resp.status_code == 429) {
            out_error = "Mojang rate-limited cape changes (too many requests in a short time). Wait ~60 seconds and try again.";
        } else if (resp.status_code == 401) {
            out_error = "Your Microsoft session expired. Sign in again to change your cape.";
        } else {
            out_error = "Failed to equip cape (HTTP " + std::to_string(resp.status_code) + ").";
        }
        return false;
    }

    // Apply the updated cape state directly from Mojang's PUT response (avoids a redundant
    // GET /minecraft/profile + skin re-download on every cape change).
    in_out_account.active_cape_id = cape_id;
    in_out_account.cape_url.clear();
    in_out_account.cached_cape_path.clear();

    try {
        if (!resp.body.empty()) {
            auto j = json::parse(resp.body);
            if (j.contains("capes") && j["capes"].is_array()) {
                std::vector<CapeInfo> updated_capes;
                for (const auto& c : j["capes"]) {
                    CapeInfo ci;
                    ci.id = c.value("id", "");
                    ci.alias = c.value("alias", "Cape");
                    ci.url = c.value("url", "");
                    ci.state = c.value("state", "INACTIVE");
                    if (ci.id.empty()) continue;
                    for (const auto& prev : in_out_account.capes) {
                        if (prev.id == ci.id && !prev.cached_path.empty()) {
                            ci.cached_path = prev.cached_path;
                            break;
                        }
                    }
                    updated_capes.push_back(std::move(ci));
                }
                if (!updated_capes.empty()) {
                    in_out_account.capes = std::move(updated_capes);
                }
            }
        }
    } catch (...) {}

    bool need_download = false;
    std::error_code ec;
    for (auto& cape : in_out_account.capes) {
        const bool is_target = (cape.id == cape_id);
        cape.state = is_target ? "ACTIVE" : "INACTIVE";
        if (is_target) {
            in_out_account.cape_url = cape.url;
            if (!cape.cached_path.empty() && std::filesystem::exists(cape.cached_path, ec)) {
                in_out_account.cached_cape_path = cape.cached_path;
            } else if (!cape.url.empty()) {
                need_download = true;
            }
        }
    }

    if (need_download) {
        std::filesystem::create_directories(paths::SkinsCacheDir(), ec);
        for (auto& cape : in_out_account.capes) {
            if (cape.id != cape_id || cape.url.empty()) continue;
            std::string safe_id;
            for (char ch : cape.id) {
                if (ch != '-') safe_id.push_back(ch);
            }
            auto cdest = paths::SkinsCacheDir() / ("cape_" + safe_id + ".png");
            std::string dl_err;
            if (std::filesystem::exists(cdest, ec) || http::Client::DownloadFile(cape.url, cdest, dl_err)) {
                cape.cached_path = cdest.string();
                in_out_account.cached_cape_path = cape.cached_path;
            }
            break;
        }
    }
    return true;
}

bool SkinCapeService::UnequipCape(const std::string& ms_client_id,
                                  Account& in_out_account,
                                  std::string& out_error) {
    if (!in_out_account.is_microsoft) {
        in_out_account.active_cape_id.clear();
        in_out_account.cached_cape_path.clear();
        return true;
    }

    if (!MicrosoftAuth::EnsureFreshToken(ms_client_id, in_out_account, nullptr, out_error)) {
        return false;
    }

    auto resp = http::Client::Delete(
        "https://api.minecraftservices.com/minecraft/profile/capes/active",
        {{"Authorization", "Bearer " + in_out_account.mc_access_token}});

    if (!resp.Ok() && resp.status_code != 204) {
        if (!resp.error.empty()) {
            out_error = resp.error;
        } else if (resp.status_code == 429) {
            out_error = "Mojang rate-limited cape changes (too many requests in a short time). Wait ~60 seconds and try again.";
        } else if (resp.status_code == 401) {
            out_error = "Your Microsoft session expired. Sign in again to change your cape.";
        } else {
            out_error = "Failed to unequip cape (HTTP " + std::to_string(resp.status_code) + ").";
        }
        return false;
    }

    in_out_account.active_cape_id.clear();
    in_out_account.cape_url.clear();
    in_out_account.cached_cape_path.clear();
    for (auto& cape : in_out_account.capes) {
        cape.state = "INACTIVE";
    }
    return true;
}

} // namespace blaze::auth
