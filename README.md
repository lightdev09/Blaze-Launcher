# Blaze Launcher

A fast, open-source native **C++20 + Qt 6 Quick / QML + OpenGL 3.3** Minecraft launcher on Windows — zero Chromium, zero Electron, zero ads, and zero paid cosmetic paywalls.

See [PROGRESS.md](PROGRESS.md) for detailed architecture notes and handoff context across sessions.

## Features

- **Authentic Blocky Minecraft UI:** Crisp obsidian dark theme (`#0B0B11` / `#11111B`), sharp `2px` panels, 3D beveled OreUI buttons, pixel-art twilight sunset hero banner, bundled `BlazePixel.ttf` pixel display font, and live **4x MSAA OpenGL 3.3 3D Player & Cape Viewport**.
- **Complete Microsoft & Offline Accounts:**
  - **OAuth2 PKCE Browser Sign-In** (`http://localhost:<port>` loopback listener) and **Device Code Flow** (`Xbox Live -> XSTS -> Minecraft Services`), with refresh tokens encrypted locally via **Windows DPAPI**.
  - **Offline Profile** support for local singleplayer & LAN/offline-mode server testing.
- **Built-in Modrinth & CurseForge Integration:**
  - Search and one-click install **Mods**, **Modpacks**, **Resource Packs**, and **Shader Packs** from **Modrinth API v2** (zero API key required) and **CurseForge Core API v1** (configurable Eternal API key in Settings).
  - Automatic **Fabric** and **Quilt** mod loader installation, plus 8-thread parallel `.mrpack` and CurseForge `.zip` modpack installation & local archive import.
- **Comprehensive Instance Management:**
  - Enable/disable mods (`.jar` <-> `.jar.disabled`), resource packs, and shader packs; delete or import local files.
  - Per-instance Min/Max RAM, per-instance Java runtime selector (auto-discovers Java 8/17/21/25 or downloads Mojang's official JRE automatically), custom JVM arguments, Pre-launch / Wrapper / Post-exit console commands, **JDWP Remote Java Debugger**, embedded Game Console, **Portable `.zip` Instance Export**, and **Windows Desktop `.lnk` Shortcuts** (`BlazeLauncher.exe --launch <id>`).
- **Worlds Browser:** Parses GZIP + NBT `level.dat` singleplayer saves grouped per instance with `--quickPlaySingleplayer` one-click world launch.
- **Skin & Cape Changer:** Interactive 360-degree 3D character & cape preview, Classic (`4px`) / Slim (`3px`) arm selector, local **Skin Wardrobe**, import any Java player's skin by username, upload `.png` skins to Mojang, and equip/unequip owned Mojang capes.
- **Quick Server Creator & Live Server Console:** Create and host **Vanilla**, **Fabric**, **Paper**, or **Purpur** servers in one click, edit `server.properties` & `eula.txt` visually, run server + client concurrently, and send live commands (`op`, `gamemode`, `stop`, etc.) in the interactive **Server Console**.

## Building (Windows / Qt 6.8.3 + MinGW 13.1.0 + Ninja)

```powershell
Set-Location "d:\NewGen\Blaze Launcher"
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release `
  -DCMAKE_C_COMPILER="C:/Qt/Tools/mingw1310_64/bin/gcc.exe" `
  -DCMAKE_CXX_COMPILER="C:/Qt/Tools/mingw1310_64/bin/g++.exe" `
  -DCMAKE_PREFIX_PATH="C:/Qt/6.8.3/mingw_64"
cmake --build build -j 8
C:\Qt\6.8.3\mingw_64\bin\windeployqt.exe --qmldir qml build\BlazeLauncher.exe
.\build\BlazeLauncher.exe
```

## Microsoft OAuth & CurseForge API Notes

1. **Microsoft Sign-In:** Custom launchers require an Azure (Entra ID) App Registration approved for Minecraft Services via `https://aka.ms/mce-reviewappid`. Add `http://localhost` under *Mobile and desktop applications* redirect URIs for PKCE Browser Sign-In, and enable *Allow public client flows* for Device Code Sign-In. Paste your Client ID in **Settings -> Microsoft OAuth Client ID**.
2. **CurseForge API Key:** Modrinth works immediately with zero configuration. To also browse CurseForge, paste a CurseForge Eternal API key in **Settings -> CurseForge Eternal API Key**.
