# Blaze Launcher — Development Progress & Agent Context

## Project Overview
- **Name:** Blaze Launcher (`d:\NewGen\Blaze Launcher`)
- **Stack:** C++20 + Qt 6.8.3 Quick / QML + Native OpenGL 3.3 Core + WinHTTP + Windows DPAPI + `nlohmann_json` + `miniz`
- **Design Constraint:** Zero Chromium/Electron/WebView2 overhead; zero emoji placeholders; authentic blocky Minecraft/OreUI/Horizon dark obsidian aesthetic with embedded `BlazePixel.ttf` pixel display font.
- **Toolchain on Machine:**
  - Qt 6.8.3 (`win64_mingw`): `C:\Qt\6.8.3\mingw_64`
  - Matching MinGW GCC 13.1.0 (`msvcrt`): `C:\Qt\Tools\mingw1310_64`
  - *(Important: System `C:\mingw64` is GCC 15 UCRT; always prepend `C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin` to `PATH` when configuring/building!)*

## Build & Verification Commands (PowerShell)
```powershell
Set-Location "d:\NewGen\Blaze Launcher"
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release `
  -DCMAKE_C_COMPILER="C:/Qt/Tools/mingw1310_64/bin/gcc.exe" `
  -DCMAKE_CXX_COMPILER="C:/Qt/Tools/mingw1310_64/bin/g++.exe" `
  -DCMAKE_PREFIX_PATH="C:/Qt/6.8.3/mingw_64"
cmake --build build -j 8
C:\Qt\6.8.3\mingw_64\bin\qmllint.exe -I build qml/Main.qml
```

---

## Multi-Phase Roadmap & Status

### [DONE] Foundation (Phase 1)
- Mojang Piston Meta v2 manifest & version JSON fetcher, OS/arch rule evaluator, 8-thread SHA-1 downloader (`client.jar`, libraries, assets, native DLL extraction).
- Automatic Java runtime discovery (Blaze `runtime/`, Modrinth, Prism, Official Launcher, Adoptium/Zulu/Oracle, `PATH`) + automatic Mojang JRE download (`java-runtime-epsilon` Java 25 for Minecraft 26.3, `java-runtime-delta` Java 21, etc.).
- GZIP + NBT `level.dat` world parser (`WorldsView.qml`) grouped per instance with `--quickPlaySingleplayer` launch support.
- Live 4x MSAA OpenGL 3.3 3D voxel viewport (`HeroViewportItem`) + crisp player head image provider (`PlayerHeadProvider`).

### [DONE] Phase A — Authentic Minecraft Launcher UI Overhaul & Desktop Shortcuts
- **UI Principles Overhaul:**
  - Bundled custom TrueType pixel font `assets/fonts/BlazePixel.ttf` (`Blaze Pixel`) loaded via `QFontDatabase`.
  - Sharp blocky geometry (`0px–2px` radius), `1px` crisp dark obsidian borders (`#0C0C12` / `#11111B` / `#222234`), 3D beveled buttons (`TactileButton.qml`), and `smooth: false` nearest-neighbor pixel rendering for avatars and world icons.
  - Horizon-style layout: slim frameless titlebar -> horizontal top nav bar (`Home`, `Mods`, `Worlds`, `Skins`, `Servers`, `Console` + Account Pill + Settings button) -> persistent left `INSTANCES` sidebar with isometric 3D voxel block icons -> Pixel Sunset Voxel Hero Banner (with toggleable 3D player preview, inline `VERSION` dropdown, chunky beveled `> Play` button) + structured `Instance`, `Resources`, and `Minecraft Folder` cards.
- **Desktop Shortcut Support (Checklist Item 4):**
  - `src/core/shortcut.h/.cpp`: COM `IShellLinkW` + `IPersistFile` `.lnk` creation on Windows Desktop (`BlazeLauncher.exe --launch "<instance_id>"`).
  - `--launch <instance_id>` CLI startup flag handled in `src/main.cpp` & `BlazeBackend::launchFromCli`.
  - Instance duplication (`Copy...`) and non-launching verification (`Prepare again`).

### [DONE] Phase B — Complete Microsoft Login (PKCE + Device Code), Fabric/Quilt Loaders, Modrinth & CurseForge Integration
- **OAuth2 PKCE + Device Code Auth (`src/auth/microsoft_auth.*`, `src/core/crypto.*`):**
  - Pure C++ SHA-256 + Base64URL PKCE generator & Winsock2 `http://localhost:<port>` loopback listener (`LoginWithBrowserPkce`) alongside Device Code Flow, plus full Minecraft profile, skin, and owned capes (`capes[]`) persistence.
- **Mod Loaders (`src/mojang/loader_installer.*`):**
  - Automatic **Fabric** (`meta.fabricmc.net/v2`) and **Quilt** (`meta.quiltmc.org/v3`) profile resolution, Maven library prepending, and `mainClass`/argument merging during launch.
- **Modrinth v2 & CurseForge v1 Hub (`src/mods/mod_platform.*`, `qml/components/ModsBrowserView.qml`):**
  - Search & one-click install for Mods, Modpacks, Resource Packs, and Shader Packs across Modrinth (zero API key) and CurseForge (`cf_api_key` in Settings).
  - Parallel 8-thread `.mrpack` (`modrinth.index.json`) and CurseForge `.zip` (`manifest.json`) modpack installer + local archive importer in `ModsBrowserView.qml` and `NewInstanceModal.qml`.

### [DONE] Phase C — Comprehensive Instance Settings, Content Manager, Debugging & Instance Export
- **Instance Content Manager (`src/instances/instance_content.*`):**
  - Enable/disable mods (`.jar` <-> `.jar.disabled`), resource packs, and shader packs, delete items, and import local `.jar`/`.zip` files.
  - Portable `.zip` Instance Exporter (`ExportInstanceZip` writing `blaze-instance.json` + `mods/`, `config/`, `resourcepacks/`, `shaderpacks/`, `options.txt`, and optional `saves/`), round-trippable via `ImportModpackArchive`.
- **Advanced Instance Settings & Debugging (`qml/components/InstanceDetailModal.qml`, `src/core/process.*`):**
  - Per-instance Min/Max RAM, Loader (`Vanilla` / `Fabric` / `Quilt`) + version, Per-Instance Java runtime selector, custom JVM flags, Pre-launch / Wrapper / Post-exit console commands (`RunShellCommand`), JDWP Remote Debugger (`-agentlib:jdwp=...`) + port, verbose logging, embedded per-instance Game Console, and one-click jump into Modrinth/CurseForge Hub.

### [DONE] Phase D — Skin & Cape Changer
- **Skin & Cape Service (`src/auth/skin_cape_service.*`):**
  - Local Skin Wardrobe (`%APPDATA%/BlazeLauncher/skins_library/`), import local `.png`, import any Java player's skin via Mojang UUID + SessionServer API, Classic (4px) vs Slim (3px) arm variant selector, and Mojang `multipart/form-data` skin uploader (`POST /minecraft/profile/skins`).
  - Owned Capes viewer & one-click Equip/Unequip (`PUT`/`DELETE /minecraft/profile/capes/active`).
- **Interactive 360-Degree 3D Preview (`src/ui/hero_scene_3d.*`, `qml/components/SkinsView.qml`):**
  - Mouse-drag 360-degree rotation (`Front` / `Back (Cape)` buttons), Slim 3px vs Classic 4px arm geometry, and real 64x32 Cape PNG texture rendering.

### [DONE] Phase E — Quick Server Creator, Manager & Interactive Server Console
- **Writable `stdin` Process Support (`src/core/process.*`):**
  - `ProcessRunner::WriteStdin` sends live server commands (`stop`, `op`, `gamemode`, `whitelist`, etc.) to child `stdin`.
- **Multi-Platform Server Manager (`src/servers/server_manager.*`, `qml/components/ServersView.qml`):**
  - One-click server creation & automated JAR resolution for **Vanilla** (Mojang Piston Meta), **Fabric** (`meta.fabricmc.net` executable server JAR), **Paper** (`api.papermc.io/v2`), and **Purpur** (`api.purpurmc.org/v2`).
  - Automatic Java runtime matching / Mojang JRE download, `eula.txt` + `server.properties` visual editor (`port`, `motd`, `max-players`, `gamemode`, `difficulty`, `online-mode`), concurrent client + server execution (`game_process_` + `server_process_`), graceful `stop`, and live interactive Server Console.

---

## Source Tree Map (For Future Agents)
- `assets/fonts/BlazePixel.ttf` — Embedded TrueType pixel display font (`Blaze Pixel`).
- `src/core/` — `paths.*`, `crypto.*` (SHA-1, SHA-256, MD5, Base64URL, PKCE, DPAPI), `http_client.*` (WinHTTP GET/POST/PUT/DELETE/Multipart/Download), `zip_util.*`, `process.*` (piped stdout/stderr + writable stdin + shell hooks), `shortcut.*` (Windows `.lnk` Desktop shortcuts).
- `src/auth/` — `microsoft_auth.*` (OAuth2 PKCE Loopback + Device Code -> XBL -> XSTS -> Minecraft Profile + Capes + DPAPI store), `skin_cape_service.*` (Skin Wardrobe, SessionServer username skin importer, Mojang Skin Upload & Cape Equip/Unequip).
- `src/mojang/` — `version_manifest.*`, `loader_installer.*` (Fabric & Quilt profile/library merger), `java_finder.*`, `downloader.*`, `world_scanner.*` (GZIP + NBT `level.dat` parser).
- `src/mods/` — `mod_platform.*` (Modrinth v2 & CurseForge v1 search, mod/pack/shader downloader, 8-thread `.mrpack`, CurseForge `.zip`, and Blaze `.zip` modpack/instance installer).
- `src/instances/` — `instance_manager.*`, `instance_content.*` (`.jar`/`.disabled` toggles, delete, local import, `.zip` exporter).
- `src/servers/` — `server_manager.*` (Vanilla / Fabric / Paper / Purpur server JAR downloader & `server.properties` manager).
- `src/ui/` — `hero_scene_3d.*` (4x MSAA OpenGL 3.3 360-degree 3D player + cape viewport & `PlayerHeadProvider`), `blaze_backend.*` (Qt `QObject` bridge).
- `qml/` — `Main.qml` and modular `qml/components/{TactileButton,HomeView,ModsBrowserView,WorldsView,SkinsView,ServersView,ConsoleView,SettingsView,AuthModal,NewInstanceModal,InstanceDetailModal}.qml`.
