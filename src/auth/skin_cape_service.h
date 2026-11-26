#pragma once

#include "auth/microsoft_auth.h"

#include <filesystem>
#include <string>
#include <vector>

namespace blaze::auth {

struct WardrobeSkin {
    std::string id;
    std::string name;
    std::string png_path;
    bool slim = false;
};

class SkinCapeService {
public:
    static std::vector<WardrobeSkin> LoadWardrobe();
    static void SaveWardrobe(const std::vector<WardrobeSkin>& list);

    // Import a local .png skin into the Wardrobe
    static bool AddLocalSkinToWardrobe(const std::filesystem::path& source_png,
                                       const std::string& custom_label,
                                       bool slim,
                                       WardrobeSkin& out_skin,
                                       std::string& out_error);

    // Fetch any player's public skin from Mojang SessionServer by username and add to Wardrobe
    static bool ImportSkinByUsername(const std::string& mc_username,
                                     WardrobeSkin& out_skin,
                                     std::string& out_error);

    static bool RemoveFromWardrobe(const std::string& skin_id);

    // Upload & equip a local PNG skin on Mojang (for Microsoft accounts) or apply locally (for Offline accounts)
    static bool EquipSkinFromFile(const std::filesystem::path& png_path,
                                  bool slim,
                                  const std::string& ms_client_id,
                                  Account& in_out_account,
                                  std::string& out_error);

    // Equip an owned cape via PUT /minecraft/profile/capes/active
    static bool EquipOwnedCape(const std::string& cape_id,
                               const std::string& ms_client_id,
                               Account& in_out_account,
                               std::string& out_error);

    // Hide/unequip active cape via DELETE /minecraft/profile/capes/active
    static bool UnequipCape(const std::string& ms_client_id,
                            Account& in_out_account,
                            std::string& out_error);
};

} // namespace blaze::auth
