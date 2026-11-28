<p align="center">
  <img src="assets/icons/blaze_launcher.png" alt="Blaze Launcher" width="112" height="112">
</p>

<h1 align="center">Blaze Launcher</h1>

<p align="center">
  A fast, open-source native <strong>C++20 + Qt 6 Quick / QML + OpenGL 3.3</strong> launcher for Minecraft: Java Edition on Windows.<br>
  Zero Chromium, zero Electron, zero ads, and zero paywalls.
</p>

---

## Key Features

- **Native Performance & Custom UI:** Built in pure C++20 and Qt 6 Quick with a custom Volcanic Graphite & Ember interface, 3D beveled controls, official-style pixel typography paired with JetBrains Mono, native Windows WIC `.webp` icon decoding, and a live **4x MSAA OpenGL 3.3 3D Player & Cape Viewport**.
- **Grouped Home Dashboard:** Prism-style grouped instance library with permanent built-in groups (**Vanilla**, **Modpacks**, **Ungrouped**) plus custom user-created groups, automatic group assignment, and collapsible sections.
- **Microsoft & Offline Accounts:**
  - Official **Microsoft OAuth2 PKCE Browser Sign-In** (`http://localhost:<port>` loopback listener) and **Device Code Flow** (`Xbox Live -> XSTS -> Minecraft Services`).
  - All tokens are encrypted locally at rest with **Windows DPAPI** — no third-party authentication servers.
  - Local **Offline Profile** support for singleplayer and offline-mode LAN/server testing.
- **Modrinth & CurseForge Hub:**
  - Browse **Mods**, **Modpacks**, **Resource Packs**, and **Shaders** freely from **Modrinth API v2** (no API key needed) and **CurseForge Core API v1** (optional Eternal API key).
  - **Target Instance Picker** when installing from Discover (automatically filtering to modded instances for mods and shaders) plus a dedicated per-instance content browser.
  - **Automatic Missing Dependency Resolver** that checks already-installed files (including via SHA-1), prompts to install missing required dependencies, and supports remembering your preference.
  - **Full Project Details View** with formatted Description, 2-column high-res Gallery + Full-Screen Lightbox, Changelog, filterable Versions with per-version install, and a Compatibility / Links / Creators / Dependencies sidebar.
  - **Modrinth-Style Installed Content Manager** displaying mod icons, authors, clickable version numbers (opening exact release notes for that version), SHA-1 identification of pre-existing JARs, 1-click **Updates**, and smooth per-item enable/disable toggles.
- **Mod Loaders & Modpacks:**
  - Automatic **Fabric** and **Quilt** loader installation and version management with safe loader-change guards.
  - Parallel 8-thread `.mrpack` (Modrinth) and CurseForge `.zip` modpack installation and local archive import.
- **Complete Instance Workspace:**
  - Built-in **`.minecraft` Files Manager** (search, breadcrumbs, folder creation, import, rename, move, copy, delete, inline config/text editor, and Reveal in Explorer).
  - Built-in **Logs Viewer** (`.log`, compressed `.log.gz`, and `crash-reports/*.txt` with line filtering and live session output).
  - **5-Section Instance Settings** (`General`, `Installation`, `Java & Memory`, `Window`, `Launch Hooks`) with interactive `1:1` icon and `4.25:1` Hero Banner image cropping, per-instance Java auto-detection (Java 8/17/21/25 + automatic Mojang JRE download), JDWP remote debugging, portable `.zip` export, and Windows Desktop `.lnk` shortcuts (`BlazeLauncher.exe --launch <id>`).
- **Worlds, Skins, Capes & Local Servers:**
  - **Worlds Browser:** Reads GZIP + NBT `level.dat` saves per instance with `--quickPlaySingleplayer` one-click launch.
  - **3D Skin & Cape Studio:** Interactive 360-degree 3D character preview, Classic (`4px`) / Slim (`3px`) arm variants, local Skin Wardrobe, import by username, Mojang skin upload, and owned cape switching.
  - **Quick Server Manager:** One-click **Vanilla**, **Fabric**, **Paper**, and **Purpur** server setup, visual `server.properties` & `eula.txt` editor, concurrent client + server execution, and interactive `stdin` Server Console.

---

## Building from Source (Windows)

### Prerequisites
- Windows 10 / 11 (x64)
- **Qt 6.5+** (tested with **Qt 6.8.3** `mingw_64`) with `Core`, `Gui`, `Qml`, `Quick`, `QuickControls2`, `QuickLayouts`, and `OpenGL`
- **MinGW-w64 GCC 13.1.0** (matching Qt's MinGW toolchain) or MSVC 2022
- **CMake 3.21+** and **Ninja**

`nlohmann/json` and `miniz` are fetched automatically via CMake `FetchContent`.

### Build Commands (PowerShell)

```powershell
git clone https://github.com/lightdev09/Blaze-Launcher.git
cd Blaze-Launcher

# Ensure Qt 6 and its matching MinGW toolchain are on PATH
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"

cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release `
  -DCMAKE_C_COMPILER="C:/Qt/Tools/mingw1310_64/bin/gcc.exe" `
  -DCMAKE_CXX_COMPILER="C:/Qt/Tools/mingw1310_64/bin/g++.exe" `
  -DCMAKE_PREFIX_PATH="C:/Qt/6.8.3/mingw_64"

cmake --build build --parallel
windeployqt.exe --qmldir qml build\BlazeLauncher.exe
.\build\BlazeLauncher.exe
```

---

## Microsoft OAuth & CurseForge API Configuration

- **Microsoft Sign-In:** Third-party Minecraft launchers require a Microsoft Entra (Azure) App Registration approved for Minecraft Services via `https://aka.ms/mce-reviewappid`, with `http://localhost` configured under *Mobile and desktop applications* redirect URIs and *Allow public client flows* enabled. Enter your Client ID in **Settings -> Microsoft Azure Client ID**.
- **CurseForge API:** Modrinth works immediately with no key. To also browse CurseForge, enter a CurseForge Eternal API key in **Settings -> CurseForge Eternal API Key**.

---

## License

Blaze Launcher is licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see the [LICENSE](LICENSE) file for details.

### Disclaimer

**NOT AN OFFICIAL MINECRAFT PRODUCT. NOT APPROVED BY OR ASSOCIATED WITH MOJANG OR MICROSOFT.**

Minecraft and all related assets and trademarks are property of Mojang Synergies AB and Microsoft Corporation.
