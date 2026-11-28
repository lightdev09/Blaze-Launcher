# Blaze Launcher — Development Progress & Agent Context

## Project Overview
- **Name:** Blaze Launcher (`d:\NewGen\Blaze Launcher`)
- **Stack:** C++20 + Qt 6.8.3 Quick / QML + Native OpenGL 3.3 Core + WinHTTP + Windows WIC (`wincodecs`) + Windows DPAPI + `nlohmann_json` + `miniz`
- **Design Constraint:** Zero Chromium/Electron/WebView2 overhead; zero emoji placeholders; Blaze's own **Volcanic Graphite & Molten Blaze Ember (`#DF6214` / `#FF8A24`) + Emerald (`#1FA347`)** identity paired with authentic in-game **OreUI / Horizon sharp 3D beveled controls**, Mojang's official pixel font (`MinecraftOfficial.ttf`), and `JetBrains Mono`.
- **Toolchain on Machine:**
  - Qt 6.8.3 (`win64_mingw`): `C:\Qt\6.8.3\mingw_64`
  - Matching MinGW GCC 13.1.0 (`msvcrt`): `C:\Qt\Tools\mingw1310_64`
  - *(Important: System `C:\mingw64` is GCC 15 UCRT; always prepend `C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin` to `PATH` when configuring/building!)*

## Build & Verification Commands (PowerShell)
```powershell
Set-Location "d:\NewGen\Blaze Launcher"
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"
Stop-Process -Name "BlazeLauncher" -Force -ErrorAction SilentlyContinue
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel
C:\Qt\6.8.3\mingw_64\bin\qmllint.exe -I build qml/Main.qml
Start-Process -FilePath ".\build\BlazeLauncher.exe" -ArgumentList @("--capture-ui", "shots_dir") -Wait
```

---

## Multi-Phase Roadmap & Status

### [DONE] Foundation (Phase 1)
- Mojang Piston Meta v2 manifest & version JSON fetcher, OS/arch rule evaluator, 8-thread SHA-1 downloader (`client.jar`, libraries, assets, native DLL extraction).
- Automatic Java runtime discovery (Blaze `runtime/`, Modrinth, Prism, Official Launcher, Adoptium/Zulu/Oracle, `PATH`) + automatic Mojang JRE download (`java-runtime-epsilon` Java 25 for Minecraft 26.3, `java-runtime-delta` Java 21, etc.).
- GZIP + NBT `level.dat` world parser (`WorldsView.qml`) grouped per instance with `--quickPlaySingleplayer` launch support.
- Live 4x MSAA OpenGL 3.3 3D voxel viewport (`HeroViewportItem`) + crisp player head image provider (`PlayerHeadProvider`).

### [DONE] Phase A — Windows Desktop Shortcuts & CLI Launch
- `src/core/shortcut.h/.cpp`: COM `IShellLinkW` + `IPersistFile` `.lnk` creation on Windows Desktop (`BlazeLauncher.exe --launch "<instance_id>"`).
- `--launch <instance_id>` CLI startup flag handled in `src/main.cpp` & `BlazeBackend::launchFromCli`.
- Instance duplication (`Duplicate`) and non-launching verification (`Prepare again`).

### [DONE] Phase B — Complete Microsoft Login (PKCE + Device Code), Fabric/Quilt Loaders, Modrinth & CurseForge Integration
- **OAuth2 PKCE + Device Code Auth (`src/auth/microsoft_auth.*`, `src/core/crypto.*`):**
  - Pure C++ SHA-256 + Base64URL PKCE generator & Winsock2 `http://localhost:<port>` loopback listener (`LoginWithBrowserPkce`) alongside Device Code Flow, plus full Minecraft profile, skin, and owned capes (`capes[]`) persistence encrypted via Windows DPAPI.
- **Mod Loaders (`src/mojang/loader_installer.*`):**
  - Automatic **Fabric** (`meta.fabricmc.net/v2`) and **Quilt** (`meta.quiltmc.org/v3`) profile resolution, Maven library prepending, and `mainClass`/argument merging during launch.
- **Modrinth v2 & CurseForge v1 Hub (`src/mods/mod_platform.*`, `qml/components/ModsBrowserView.qml`):**
  - Search & one-click install for Mods, Modpacks, Resource Packs, and Shader Packs across Modrinth (zero API key) and CurseForge (`cf_api_key` in Settings).
  - Parallel 8-thread `.mrpack` (`modrinth.index.json`) and CurseForge `.zip` (`manifest.json`) modpack installer + local archive importer.

### [DONE] Phase C — Comprehensive Instance Settings, Content Manager, Debugging & Instance Export
- **Instance Content Manager (`src/instances/instance_content.*`):**
  - Enable/disable mods (`.jar` <-> `.jar.disabled`), resource packs, and shader packs, delete items, and import local `.jar`/`.zip` files.
  - Portable `.zip` Instance Exporter (`ExportInstanceZip` writing `blaze-instance.json` + `mods/`, `config/`, `resourcepacks/`, `shaderpacks/`, `options.txt`, and optional `saves/`), round-trippable via `ImportModpackArchive`.
- **Advanced Instance Settings & Debugging (`qml/components/InstanceDetailModal.qml`, `src/core/process.*`):**
  - Per-instance Min/Max RAM, Loader (`Vanilla` / `Fabric` / `Quilt`) + version, Per-Instance Java runtime selector, custom JVM flags, Pre-launch / Wrapper / Post-exit console commands (`RunShellCommand`), JDWP Remote Debugger (`-agentlib:jdwp=...`) + port, and verbose logging.

### [DONE] Phase D — Skin & Cape Changer
- **Skin & Cape Service (`src/auth/skin_cape_service.*`):**
  - Local Skin Wardrobe (`%APPDATA%/BlazeLauncher/skins_library/`), PNG IHDR skin dimension validation (`64x64`, `64x32`, `128x128`, `128x64`), import by Java username via Mojang UUID + SessionServer API, Classic (4px) vs Slim (3px) arm variant selector, and Mojang `multipart/form-data` skin uploader (`POST /minecraft/profile/skins`).
  - Owned Capes viewer & one-click Equip/Unequip (`PUT`/`DELETE /minecraft/profile/capes/active`).
- **Interactive 360-Degree 3D Preview (`src/ui/hero_scene_3d.*`, `qml/components/SkinsView.qml`):**
  - Full 18-part 2-layer OpenGL 3.3 character mesh (Hat/Crown, Jacket, Sleeves, Pants overlays), mouse-drag 360-degree rotation, Slim 3px vs Classic 4px arm geometry, and 64x32 Cape PNG texture rendering.

### [DONE] Phase E — Quick Server Creator, Manager & Interactive Server Console
- **Multi-Platform Server Manager (`src/servers/server_manager.*`, `qml/components/ServersView.qml`):**
  - One-click server creation & automated JAR resolution for **Vanilla**, **Fabric**, **Paper**, and **Purpur**, `eula.txt` + `server.properties` editor, concurrent client + server execution, graceful `stop`, and live `stdin` Server Console.

### [DONE] Phase F — Blaze Layout Architecture & Analytical 3D Skin Portraits
- Left Icon Navigation Rail + Pinned Quick-Instance Dock (`qml/Main.qml`), inline instance workspace (`qml/components/HomeView.qml`), and pure C++ ray-box 3D upper-body skin portrait renderer (`RenderSkinPortrait3D` in `src/ui/hero_scene_3d.cpp`).

### [DONE] Phase G — Authentic In-Game OreUI/Horizon Controls, Official Mojang Skins/Font, Skin Cache Fix & Native WebP Mod Icons
- **Skin Equip `"File exists"` Bug Fix & Validation (`src/auth/skin_cape_service.cpp`, `src/instances/instance_content.cpp`, `src/instances/instance_manager.cpp`):**
  - Worked around MinGW `std::filesystem::copy_file(..., overwrite_existing)` `ERROR_ALREADY_EXISTS` bug by removing destination files prior to copy and writing offline equipped skins to unique timestamped filenames (`<account_id>_skin_<ms>.png`) while cleaning up previous cache files so OpenGL `HeroViewport` refreshes immediately on every equip.
  - Added PNG `IHDR` dimension validation (`64x64`, `64x32`, `128x128`, `128x64`) so non-skin screenshots are cleanly rejected instead of corrupting the 3D player texture, and matched active skins by normalized pixel equality so `Saved skins` never spawns duplicate `__active_profile__` cards.
- **All 9 Official Mojang Default Skins & Canonical Models (`assets/skins/*.png`, `src/ui/hero_scene_3d.cpp`, `src/ui/blaze_backend.cpp`):**
  - Bundled Mojang's 9 official default skins (`steve`, `alex`, `ari`, `efe`, `kai`, `makena`, `noor`, `sunny`, `zuri`) with exact canonical `wide` (4px) and `slim` (3px: `alex`, `efe`, `makena`, `noor`) arm flags.
- **Official In-Game Pixel Font + JetBrains Mono (`assets/fonts/MinecraftOfficial.ttf`, `JetBrainsMono-*.ttf`):**
  - Generated `MinecraftOfficial.ttf` directly from Mojang's `assets/minecraft/textures/font/ascii.png` + `default.json` metrics (`UPM=1024`, `gasp` table, punctuation coverage) and paired it with `JetBrainsMono-Medium.ttf` (`blaze.monoFontFamily`) with `Font.Normal` weight (zero synthetic bold blur, zero clipping/overflow).
- **Unified In-Game Beveled OreUI / Horizon Control Language (`qml/components/TactileButton.qml`, `qml/components/OreComboBox.qml`, all QML views & modals):**
  - Sharp `0px` voxel corners, `2px` `#050608` outer borders, crisp `2px` top/left inner specular bevels, `3px–4px` bottom 3D lips that depress on click, pixelated hollow `|>` play triangle, stacked two-line `OreComboBox` (`VERSION` / `TARGET INSTANCE` / `MINECRAFT VERSION`) with pixelated `v` chevron and beveled popup menu items across every page and modal — keeping Blaze's Volcanic Graphite + Molten Ember/Emerald palette.
- **Native Windows WIC `.webp` Mod Icon Provider (`src/ui/mod_icon_provider.*`, `-lwindowscodecs`):**
  - Asynchronous disk-cached `QQuickAsyncImageProvider` (`image://modicon/<base64url>`) decoding PNG/JPG/GIF/SVG via `QImage` and `.webp` icons (`Sodium`, `Iris Shaders`, `Entity Culling`, `Cloth Config API`, etc.) natively via Windows Imaging Component (`IWICImagingFactory`).

### [DONE] Phase H — Modrinth-Style Instance Workspace, 5-Section Settings Modal, Built-In Files/Logs Managers, Official MC Shortcut Icons & Optical Button Centering
- **Skin Remove Fix & Streamlined Skin Studio (`qml/components/SkinsView.qml`, `src/ui/blaze_backend.cpp`):**
  - Switched `SkinPortraitCard` hover detection from sibling `MouseArea` to non-exclusive Qt 6 `HoverHandler` so hovering the top-left `X` delete badge never steals hover or hides the button before click, enabled removing active saved skins (automatically resetting offline active skin to default `Steve`), and removed the duplicate `Add / Import` button below the 3D character.
- **Optical & Geometric Centering Across All Controls (`assets/fonts/MinecraftOfficial.ttf`, `qml/components/TactileButton.qml`, `qml/Main.qml`):**
  - Fixed a 2-byte `OS/2` v4 binary struct offset bug in `MinecraftOfficial.ttf` (missing `sFamilyClass` field before `panose` and oversized `usMaxContext` that shifted `fsSelection`, `sTypoAscender/Descender/LineGap`, and `usWinAscent/Descent` by 2 bytes, causing Windows/Qt to add ~10px phantom bottom padding under all pixel-font labels).
  - Rebuilt `MinecraftOfficial.ttf` with spec-verified 96-byte `OS/2` v4 + `hhea` tables, symmetric `+64 UPM` left/right bearings, and exact `0.50000` optical cap-height centering (`ascender = 1024`, `descender = -128`, `lineGap = 0`, `sCapHeight = 896`, matching `JetBrains Mono`'s `0.504` centering); removed all QML `topPadding: 1` hacks and verified `0px` top/bottom vertical pixel diff on rendered UI screenshots.
- **Single Instance Logo Sidebar & Official Minecraft Desktop Shortcut `.ico` (`assets/icons/default_mc_icon.png`, `default_mc_icon.ico`, `src/core/shortcut.*`, `src/ui/blaze_backend.cpp`):**
  - Removed the duplicate `All Instances` card grid from `HomeView`, upgraded the left sidebar dock to show per-instance logos (defaulting to Mojang's official isometric Grass Block icon), and updated Windows `.lnk` Desktop shortcuts (`IShellLinkW::SetIconLocation`) with a multi-size (`256/64/48/32/16`) PNG-in-ICO generator for custom instance icons or `default_mc_icon.ico`.
- **Expanded Hero Banner & Playtime Tracking (`qml/components/HomeView.qml`, `src/instances/instance_manager.*`, `src/ui/blaze_backend.*`):**
  - Expanded Hero Banner (`248px`) with custom banner support, crisp non-overlapping layout, `"READY TO PLAY"` pill removed, cumulative `play_time_seconds` tracked automatically on game exit and displayed (`0m played` / `Xh Ym played`) before `Last played`, and banner actions collapsed into `[ Settings ]` and `[ ... ]` quick menu.
- **Modrinth-Style 5-Section Instance Settings Modal, Image Cropper & Loader Protection (`qml/components/InstanceDetailModal.qml`, `qml/components/ImageCropModal.qml`, `src/mods/mod_platform.*`, `src/ui/blaze_backend.*`):**
  - Full left-nav modal (`General`, `Installation`, `Java & Memory`, `Window`, `Launch Hooks`) with icon-only pixel `X` close buttons across all modals and toast banners (`TactileButton` `iconKind: "close"`).
  - Live visual Hero Banner thumbnail preview in `General` (displaying the active custom banner or miniature volcanic horizon artwork) plus an interactive aspect-locked drag-and-zoom `ImageCropModal` (`1:1` icon cropper and `4.25:1` Hero Banner cropper with WIC WebP preview support and C++ `QImage::copy` crop persistence).
  - Safe Mod Loader guards on `Installation` and `saveInstanceSettings`: blocks direct cross-loader switching (`Fabric` <-> `Quilt`) on modded instances, displays explicit warnings on version changes and modded-to-Vanilla reverts (noting deletion of all mods in `mods/` and potential world breakage), and requires explicit confirmation before deleting `mods/` and switching back to `Vanilla`.
- **Workspace Sub-Tabs (`Mods`, `Resource Packs`, `Shaders`, `Files`, `Logs`) & Conditional Search (`qml/components/HomeView.qml`, `src/ui/blaze_backend.*`):**
  - Removed `All Instances`, `Java & Settings`, and right-side `+ New Instance` buttons; added conditional search bar on `Mods` / `Resource Packs` / `Shaders` that hides automatically when 0 items are installed.
  - Added Modrinth-style `.minecraft` **Files** manager: Up-arrow icon button (`arrow_up`), directory search bar, clickable breadcrumb path bar below the search bar, collapsed toolbar `[ ... ]` menu (`New Folder`, `Import File`, `Open in File Explorer`, `Refresh`), visual file/folder icons (`dir`, `archive`, `image`, `text`, `file`), taller `54px` rows, inline text/config editor, and per-row `[ ... ]` action menu (`Rename`, `Open in File Explorer` with Windows `/select`, `Move`, `Copy` with auto-dedup paste, and `Delete` with `weakly_canonical` sandbox bounds).
  - Added per-instance **Logs** viewer (`logs/*.log`, `miniz` `.log.gz` decompression, `crash-reports/*.txt`, line filter, copy, and live session log view).

### [DONE] Phase K — Per-Instance Installed Content Tracking, Update Detection & Dedicated Instance Content Browser
- **SHA-1 Content Identification & Update Checker (`src/mods/mod_platform.*`, `src/ui/blaze_backend.*`):**
  - Persists per-instance content metadata in `<instance_dir>/blaze-content.json` for `mods`, `resourcepacks`, and `shaderpacks`.
  - Computes SHA-1 digests for untracked/pre-existing files on disk (including manually dropped `.jar`/`.zip` files), batch-identifies them via Modrinth `POST /v2/version_files`, and batch-checks newer compatible releases via Modrinth `POST /v2/version_files/update` (plus CurseForge latest file lookup when configured) on a non-blocking background thread.
  - Enriches both search results (`installState`: `none` / `installed` / `update`) and `HomeView` installed rows (`hasUpdate`, `installedVersion`, `latestVersion`) live; clicking **`Update`** downloads the latest compatible version, deletes the old file cleanly, and flips the item to **`✓ Installed`**.
- **Dedicated Instance Content Browser (`qml/components/InstanceContentBrowserView.qml`, `qml/Main.qml`, `qml/components/TactileButton.qml`):**
  - Clicking `+ Browse Hub` / `+ Add Content` inside an instance now opens a dedicated instance-scoped browser (staying inside the `Home` instance context with a `[ <- ]` Back button, instance logo & version/loader pill, and **ONLY `Mods`, `Resource Packs`, `Shaders` — no `Modpacks` tab**).
  - Global Discover Hub (`ModsBrowserView.qml`) keeps `Modpacks`, `TARGET INSTANCE`, and `Import .mrpack` while also displaying live **`✓ Installed`** / **`Update`** states for the selected target instance.

### [DONE] Phase L — Installed Mod Icons, Zero-Flicker Toggle Switch Beside Remove & UI Micro-Animations
- **Installed Mod/Pack/Shader Icons & Clean Titles (`src/mods/mod_platform.*`, `src/ui/blaze_backend.*`, `qml/components/HomeView.qml`):**
  - Extended `blaze-content.json` with `icon_url` and batch-fetches Modrinth project metadata (`GET /v2/projects?ids=[...]`) during content sync so every installed mod, resource pack, and shader (including pre-existing JARs identified by SHA-1) renders its official icon via `image://modicon/` on the left of each row alongside its clean project title and filename.
- **Zero-Flicker In-Place Toggle Switch Beside `Remove` (`qml/components/HomeView.qml`):**
  - Replaced `Repeater` raw JS-array binding (which destroyed/recreated every sibling delegate on toggle) with an in-place `ListModel` sync keyed by `displayName` + `animateReady` completion guard.
  - Moved the beveled toggle switch beside `Remove` on the right with smooth `180ms OutCubic` thumb slide, `160ms` track color transition, and `160ms` row dimming — zero flicker on any sibling switch.
- **UI Micro-Animations & Transitions (`TactileButton.qml`, `OreComboBox.qml`, `Main.qml`, `HomeView.qml`, `InstanceDetailModal.qml`, `ImageCropModal.qml`, `AuthModal.qml`, `NewInstanceModal.qml`):**
  - Added tactile `70ms` button press easing, smooth hover color transitions, animated rail/dock active indicator bars, crisp scale+fade modal/popup transitions, and subtle section fade-slides.

### [DONE] Phase M — Complete Modrinth-Parity Project Detail View, High-Res Gallery Lightbox & Per-Version Installer
- **Parallel Project Details Fetcher (`src/mods/mod_platform.*`, `src/ui/mod_icon_provider.cpp`, `src/ui/blaze_backend.*`):**
  - Added `ModPlatform::FetchProjectDetails(...)` fetching Modrinth v2 (`/v2/project/{id}`, `/members`, `/version`, `/dependencies`) in 4 parallel HTTP requests and CurseForge v1 (`/v1/mods/{id}`, `/description`, `/files?pageSize=50`) in 3 parallel requests, with null-safe JSON extraction and HTML/Markdown sanitization (`CleanDescriptionForQt`) for crisp native Qt rendering.
  - Extended `ModIconProvider` with the `full/<base64url>` high-resolution path (`<=1600px` disk-cached under `cache/gallery_imgs/`) decoding `.webp`/PNG/JPG screenshots natively via Windows WIC.
  - Added non-blocking `fetchProjectDetails(...)` (with optimistic header stub + latest-request coalescing) and `installSpecificProjectVersion(...)` supporting direct per-version installation for Mods, Resource Packs, Shaders, AND Modpacks, live-annotated with `isInstalled` and `matchesInstance`.
- **Full Modrinth-Parity UI & Navigation Stack (`qml/components/ProjectDetailView.qml`, `qml/Main.qml`, `qml/components/HomeView.qml`, `qml/components/ModsBrowserView.qml`, `qml/components/InstanceContentBrowserView.qml`, `qml/components/TactileButton.qml`):**
  - Built `ProjectDetailView.qml` featuring a beveled project header (Back button, `76x76` icon, type/platform/installed-version badges, summary, downloads/followers/category pills, primary Install/Update/Installed/Install Pack & Open Web buttons), 4 content tabs (**`Description`** with featured screenshot teaser, **`Gallery`** 2-column high-res grid + **Full-Screen Lightbox Viewer** with keyboard/arrow navigation, **`Changelog`** chronological release cards, and **`Versions`** filterable by Release/Beta/Alpha channel, Loader, instance compatibility, and search with expandable inline release notes and per-version Install), and a fixed `286px` right metadata sidebar (**Compatibility** Client/Server/Loaders/Minecraft Versions highlighting the active instance, **Links & Support/Donate**, **Creators**, clickable **Dependencies** with navigation stack history, and **Details** with clickable License, Published/Updated dates, and click-to-copy Project ID).
  - Wired click-to-open project details across Discover Content, Add Instance Content, Installed Content rows on Home (also displaying installed version numbers cleanly), and Dependency cards.

### [DONE] Phase N — True Prism-Style Grouped Home Tab & Persistent Instance Groups
- **Persistent Instance Groups & Auto-Assignment (`src/instances/instance_manager.*`, `src/ui/blaze_backend.*`, `src/mods/mod_platform.*`):**
  - Added 3 permanent built-in groups (**`Vanilla`**, **`Modpacks`**, **`Ungrouped`**) plus persistent user-created custom groups (`custom_groups` + per-instance `group` in `instances.json`), with create/rename/delete custom group APIs (`createInstanceGroup`, `renameInstanceGroup`, `deleteInstanceGroup`, `setInstanceGroup`).
  - Automatic group assignment on creation and legacy migration: Vanilla instances auto-join **`Vanilla`**, Modpack installations (`.mrpack` / Modrinth / CurseForge) auto-join **`Modpacks`**, and non-Vanilla custom modded instances auto-join **`Ungrouped`**.
- **Prism-Style Blaze Home Tab (`qml/components/HomeDashboardView.qml`, `qml/Main.qml`, `qml/components/HomeView.qml`):**
  - Separated the true **Home** tab (`HomeDashboardView.qml`) from the full **Instance Info** view (`HomeView.qml`), upgrading the left rail Home icon to a geometric House icon and adding a `[ <- ]` Back-to-Home button inside the Instance Hero Banner.
  - Built collapsible grouped sections (`v Group Name [count]` + divider line + custom group rename/delete controls) displaying Blaze-styled squared instance icons; strictly excluded Prism's top toolbar, right-hand sidebar, and bottom news/status bar. Clicking any squared instance icon opens that instance's full info workspace.
- **Group Selection During Creation & Settings (`qml/components/NewInstanceModal.qml`, `qml/components/InstanceDetailModal.qml`):**
  - Added `INSTANCE GROUP` `OreComboBox` + inline `[ + ]` custom group creator to `NewInstanceModal` (auto-switching between `Vanilla` and `Ungrouped` as loader changes until overridden) and `InstanceDetailModal` -> `General` Settings.

### [DONE] Phase O — Home Quick-Create Button, Worry-Free Discover Instance Picker & Automatic Dependency Resolver
- **Home Quick-Create (`qml/components/HomeDashboardView.qml`, `qml/Main.qml`):**
  - Replaced the Home page `+ New Group` action with `+ New Instance` (`variant: "primary"`) opening `NewInstanceModal` directly (custom groups remain creatable inline inside New Instance and Instance Settings, with Rename/Delete on custom group headers).
- **Worry-Free Discover & Target Instance Picker (`qml/components/ModsBrowserView.qml`, `qml/components/ProjectDetailView.qml`, `qml/components/InstallTargetInstanceModal.qml`, `src/ui/blaze_backend.*`):**
  - Removed the pinned `TARGET INSTANCE` dropdown, `MC <ver>` filter checkbox, and Vanilla warning banner from Discover Content so users browse Modrinth/CurseForge freely.
  - Clicking **Install** on a mod, shader, or resource pack in Discover (or inside `ProjectDetailView` opened from Discover) opens `InstallTargetInstanceModal` via `getInstancesForInstall(...)` — filtering strictly to modded instances for mods & shaders (allowing all instances for resource packs) and displaying live per-instance `Installed` / `Update` / `Install` states. Modpacks continue creating a new instance directly.
- **Automatic Missing Required Dependency Detection & Remembered Choice (`src/mods/mod_platform.*`, `src/instances/instance_manager.*`, `src/ui/blaze_backend.*`, `qml/components/DependencyPromptModal.qml`, `qml/components/SettingsView.qml`):**
  - Added `ModPlatform::ResolveMissingRequiredDependencies(...)` (supporting both Modrinth v2 and CurseForge v1, including transitive required dependencies up to depth 2 and SHA-1 identification of untracked files so already-installed dependencies are never re-prompted).
  - Routed every mod/shader/resourcepack install (from Discover, Instance Content Browser, Home Update, and ProjectDetailView) through a unified dependency-aware pipeline (`installProjectToInstance(...)`).
  - Added `DependencyPromptModal.qml` listing missing required dependencies with icons/summaries, **`Skip Dependencies`** / **`Install All (+N)`** actions, and a **`Remember my choice (don't ask again)`** checkbox persisted as `dependency_install_policy` (`"ask"` / `"always"` / `"never"`) in `config.json` and configurable anytime under **Launcher Settings -> `REQUIRED MOD DEPENDENCIES`**.
- **Performance & Harness Polish (`qml/components/ProjectDetailView.qml`, `src/main.cpp`):**
  - Added lazy-capped version rendering (`25` initial rows + `Show More Versions`) eliminating the 1s freeze when opening large `Versions` tabs, fixed lightbox `Keys` attachment onto `ColumnLayout`, and upgraded `--capture-ui` to sequential step execution.

### [DONE] Phase P — Modrinth-Style Installed Mods Row Details & Clickable Version Changelog Modal
- **Author Persistence & Batch Backfill (`src/mods/mod_platform.*`, `src/ui/blaze_backend.*`):**
  - Added `author` persistence in `<instance_dir>/blaze-content.json` for installed mods, resource packs, and shaders.
  - Extended `SyncAndCheckInstalledContent` to batch-resolve Modrinth primary authors via `GET /v2/teams?ids=[...]` (selecting `Owner` / `Project Lead` / lowest `ordering` member) and CurseForge authors via `POST /v1/mods`, automatically backfilling existing installations (`by tr7zw`, `by modmuss50`, `by IMS`, `by jellysquid3`, etc.).
- **Single-Version Release Notes Fetcher (`src/mods/mod_platform.*`, `src/ui/blaze_backend.*`):**
  - Added `ModPlatform::FetchVersionDetails(...)` fetching Modrinth `GET /v2/version/{id}` and CurseForge `GET /v1/mods/{id}/files/{fileId}` + `/changelog`, exposed asynchronously via `BlazeBackend::fetchVersionChangelog(...)` and `versionChangelog` / `versionChangelogBusy` / `versionChangelogError`.
- **Modrinth-Style Installed Content Rows & Changelog Modal (`qml/components/HomeView.qml`, `qml/components/VersionChangelogModal.qml`, `qml/Main.qml`, `CMakeLists.txt`):**
  - Updated installed content rows to a clean Modrinth layout: `[42x42 Icon]` | **`<name>`** / `by <author>` | clickable **`<version>`** / subtle filename | `[Update?]` `[Toggle]` `[Remove]`, preserving zero-flicker in-place `ListModel` updates and full row click to open the project page.
  - Clicking any installed version number opens `VersionChangelogModal.qml`, displaying the exact version's release channel badge (`R` / `B` / `A`), title, author, metadata strip (`version | loader | MC version | date | size | downloads`), Markdown/HTML release notes, and an `Open Project Page` shortcut.

---

## Source Tree Map (For Future Agents)
- `assets/fonts/` — `MinecraftOfficial.ttf` (`Minecraft Seven` symmetric pixel font built from Mojang `ascii.png`), `JetBrainsMono-Medium.ttf`, `JetBrainsMono-Bold.ttf`.
- `assets/icons/` — `default_mc_icon.png` and multi-res `default_mc_icon.ico` (official Mojang Grass Block icon).
- `assets/skins/` — Official Mojang 64x64 player skins (`steve`, `alex`, `ari`, `efe`, `kai`, `makena`, `noor`, `sunny`, `zuri`).
- `src/core/` — `paths.*`, `crypto.*`, `http_client.*`, `zip_util.*`, `process.*`, `shortcut.*`.
- `src/auth/` — `microsoft_auth.*`, `skin_cape_service.*`.
- `src/mojang/` — `version_manifest.*`, `loader_installer.*`, `java_finder.*`, `downloader.*`, `world_scanner.*`.
- `src/mods/` — `mod_platform.*`.
- `src/instances/` — `instance_manager.*`, `instance_content.*`.
- `src/servers/` — `server_manager.*`.
- `src/ui/` — `hero_scene_3d.*`, `mod_icon_provider.*` (async disk-cached + WIC `.webp` decoder), `blaze_backend.*`.
- `qml/` — `Main.qml` and `qml/components/{TactileButton,OreComboBox,HomeView,ModsBrowserView,WorldsView,SkinsView,ServersView,ConsoleView,SettingsView,AuthModal,NewInstanceModal,InstanceDetailModal}.qml`.
