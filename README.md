<p align="center">
  <img src="assets/icons/blaze_launcher.png" alt="Blaze Launcher" width="108" height="108">
</p>

<h1 align="center">Blaze Launcher</h1>

<p align="center">
  An open-source, native Minecraft: Java Edition launcher written in C++20 and Qt 6.<br>
  Manage isolated instances, mod loaders, mods, worlds, skins, and local servers from a single desktop client.
</p>

<p align="center">
  <a href="#installation">Installation</a> &bull;
  <a href="#building-from-source">Building</a> &bull;
  <a href="#license">License</a>
</p>

---

Blaze Launcher provides isolated instance management for Minecraft: Java Edition with native performance and direct integration with Mojang, Fabric, Quilt, Modrinth, and CurseForge APIs.

- **Instance Management:** Isolated `.minecraft` directories, instance grouping, automatic Java runtime discovery/downloads, per-instance JVM flags, memory allocation, launch hooks, portable `.zip` export, and desktop shortcuts.
- **Mod Loaders & Content:** Automatic Fabric and Quilt installation, Modrinth and CurseForge browsing/updates (mods, modpacks, resource packs, shaders) with SHA-1 detection and required dependency resolution.
- **Built-in Tools:** Instance file manager, log and crash-report viewer, singleplayer world quick-play, 3D skin and cape management, and a local Vanilla/Fabric/Paper/Purpur server runner.
- **Authentication:** Official Microsoft OAuth2 (PKCE loopback and Device Code) sign-in with tokens encrypted locally via Windows DPAPI. A legitimate Minecraft: Java Edition account is required to play.

## Installation

Pre-built Windows releases are published on the [GitHub Releases](https://github.com/lightdev09/Blaze-Launcher/releases) page.

1. Download the latest Windows (`x64`) release archive.
2. Extract the archive to a folder of your choice.
3. Run `BlazeLauncher.exe`.

## Building from Source

### Requirements

| Component | Requirement |
| :--- | :--- |
| Operating System | Windows 10 / 11 (`x64`) |
| Language & Graphics | C++20, OpenGL 3.3 Core |
| Framework | Qt 6.5+ (`Core`, `Gui`, `Widgets`, `Qml`, `Quick`, `QuickControls2`, `QuickLayouts`, `OpenGL`) |
| Compiler | MinGW-w64 GCC 13+ (matching Qt) or MSVC 2022 |
| Build Tools | CMake 3.21+, Ninja |
| Auto-Fetched Libraries | `nlohmann/json`, `miniz` (via CMake `FetchContent`) |

### Build Instructions (Windows / MinGW)

```powershell
git clone https://github.com/lightdev09/Blaze-Launcher.git
cd Blaze-Launcher

# Add Qt 6 and its matching MinGW toolchain to PATH
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"

cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release `
  -DCMAKE_C_COMPILER="C:/Qt/Tools/mingw1310_64/bin/gcc.exe" `
  -DCMAKE_CXX_COMPILER="C:/Qt/Tools/mingw1310_64/bin/g++.exe" `
  -DCMAKE_PREFIX_PATH="C:/Qt/6.8.3/mingw_64"

cmake --build build --parallel
windeployqt.exe --qmldir qml build\BlazeLauncher.exe
.\build\BlazeLauncher.exe
```

### API Configuration (Self-Builds)

- **Microsoft Authentication:** Self-built binaries require a Microsoft Entra (Azure) App Registration approved for Minecraft Services (`https://aka.ms/mce-reviewappid`) with `http://localhost` registered as a mobile/desktop redirect URI and public client flows enabled. Configure the Client ID in **Settings**.
- **Development Testing Flag:** Offline profiles are disabled in standard and release builds. The `BLAZE_ENABLE_DEV_OFFLINE` CMake option (`OFF` by default) exists solely for local development and testing while Microsoft/Mojang API approval is pending and will not be enabled in public releases.
- **CurseForge:** Modrinth requires no API key. CurseForge browsing requires a CurseForge Eternal API key configured in **Settings**.

## Development and testing

See the [developer handoff](docs/AGENT_HANDOFF.md) for the source map, snapshot migration notes, and regression coverage. With testing enabled, build all targets and run the suites from the project root.

~~~powershell
cmake --build build --parallel
ctest --test-dir build --output-on-failure
~~~

## License

Blaze Launcher is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE) for the full text.

---

*NOT AN OFFICIAL MINECRAFT PRODUCT. NOT APPROVED BY OR ASSOCIATED WITH MOJANG OR MICROSOFT.*
