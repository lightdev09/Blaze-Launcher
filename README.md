# Blaze Launcher

A fast, open-source native **C++20 + OpenGL 3.3 + RmlUi 6** Minecraft launcher — zero Chromium, zero Electron, zero paid cosmetic paywalls.

## Phase 1 (Current)
- **Native C++20 desktop app** with GPU-accelerated RmlUi 6 UI and a live OpenGL 3.3 3D hero viewport
- **Microsoft / Mojang Authentication** (OAuth2 Device Code Flow -> Xbox Live -> XSTS -> Minecraft Profile) with Windows DPAPI-encrypted token storage
- **Dev Offline Test Profile** for local singleplayer testing while waiting for Azure Client ID whitelisting
- **Mojang Piston Meta Downloader** with parallel SHA-1 verified library/asset downloads and automatic native DLL extraction
- **Automatic Java Runtime Discovery** (JDK 8 / 17 / 21 / 25 matching per Minecraft version)
- **Isolated Instance Manager** and live stdout/stderr game console

## Roadmap
- **Phase 1.5:** Fabric / NeoForge / Forge / Quilt loader installer + Modrinth browser
- **Phase 2:** Built-in 3D Skin, Cape, and Animated Cape Studio + open-source companion mod (free cosmetics + visibility filters)
- **Phase 3:** 3D Skeletal Emote Studio & in-game playback
- **Phase 4:** Visual Node-Graph Script Maker (exports standard Datapacks & small mods)
- **Phase 5:** Bedrock Add-on compatibility loader module

## Building Manually (Windows / MinGW + Ninja)

```powershell
cd "d:\NewGen\Blaze Launcher"
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

Then run:

```powershell
.\build\BlazeLauncher.exe
```

> First configure downloads FreeType, GLFW, RmlUi 6.3, nlohmann/json, miniz, and stb via CMake `FetchContent` (needs internet access once).

## Microsoft Authentication Setup (Azure App Registration)

Microsoft requires custom Minecraft launchers to use an approved Azure (Entra ID) Client ID for `login_with_xbox` (otherwise Mojang returns `HTTP 403: Invalid app registration`):

1. Create a free App Registration in Azure Portal / Entra ID (`Personal Microsoft accounts only`, enable `Allow public client flows` for Device Code Flow).
2. Submit your Client ID to Microsoft's Minecraft API approval form: `https://aka.ms/mce-reviewappid`.
3. Paste your approved Client ID inside **Settings -> Microsoft Auth Client ID** in Blaze Launcher.
4. While waiting for approval, you can use **Accounts -> Add Dev Offline Profile** to test downloading real Mojang game files and booting vanilla Minecraft in singleplayer.

---
*Blaze Launcher is an independent open-source project and is not affiliated with or endorsed by Mojang AB or Microsoft Corporation.*
