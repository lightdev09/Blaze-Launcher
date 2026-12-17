# Blaze Launcher developer handoff

Updated 17 December 2026. This document covers the schematic viewer, Blaze Bar, Scratchpad and material overlay. Use the source checkout and follow the project workflow in AGENTS.md. The existing ZIP and packaged builds may be older.

## Start here

Blaze Launcher is a Windows Minecraft Java launcher written in C++20 and Qt Quick. CMake now defines three project targets.

| Target | Responsibility |
| --- | --- |
| BlazeCore | Static library shared by the app and tests. Owns the non-UI implementation under src. |
| BlazeLauncher | GUI executable with main.cpp, src/ui, QML and bundled assets. |
| BlazeTests | Console regression runner enabled by BUILD_TESTING. CTest registers eight suites. |

The entry point registers the 3D viewports and publishes BlazeBackend to QML as **blaze**. It loads Main.qml, BlazeBarWindow.qml and the independent click-through MaterialOverlay.qml window. Keep the public properties, invokables and signals in blaze_backend.h. Add implementation files to the appropriate CMake target. Keep filesystem work in BlazeCore so tests can exercise it without launching the GUI.

## Working with two agents

The original checkout uses `Blaze_Bar`. The second checkout uses `codex/scratchpad`. Each has its own files, staging area and CMake build directory. Check `git status -sb` and `git worktree list` before editing. Keep build outputs local to the checkout. Use a temporary APPDATA directory for test profiles because both builds otherwise share the same launcher data and global hotkeys.

1. Agree on which files each agent will change. Commit, test and push each branch separately.
2. In the second checkout, with a clean working tree, run `git fetch origin` and `git merge origin/Blaze_Bar`. Resolve any conflicts, run the build and tests, then push `codex/scratchpad`.
3. To integrate, the agent in the original checkout fetches again, reviews `git diff HEAD...origin/codex/scratchpad` and runs `git merge --ff-only origin/codex/scratchpad`. If the branches have diverged, repeat step 2 first. Rebuild, test and push `Blaze_Bar`. A plain pull only updates the current branch from its own upstream.

## Source map

~~~text
Blaze Launcher/
  CMakeLists.txt                       Build targets, Qt resources, dependencies and tests
  CMakePresets.json                    source, dev and official-release configurations
  cmake/blaze_build_secrets.h.in       Generated build header template
  assets/                              Fonts, icons and bundled skins
  qml/
    Main.qml                           Main window and navigation
    components/
      HomeDashboardView.qml            Dashboard
      HomeView.qml                     Instance tabs, schematic viewer and checklist export
      SchematicPacks.qml               Available and Selected lists with pack icons and priority controls
      MaterialList.js                  Quantities, estimated difficulty and sort order
      ScratchpadView.qml               Library, scope navigation and focused checklists
      ScratchpadEditor.qml             Markdown note editing, preview, autosave and chat controls
      MaterialCheck.qml                Shared note and imported list checkbox
      MaterialPin.qml                  Pin and unpin a material for the current instance
      BarSettings.qml                  Shared Blaze Bar and launcher pin controls
      HudEditor.qml                    Custom placement, guides and draft position
      PinnedMaterials.qml              Shared preview and gameplay renderer
      MaterialOverlay.qml              Non-activating Minecraft window overlay
      MaterialAmount.qml               Full containers, stacks and loose items
      MaterialIcon.qml                 Pixel icons for units and Scratchpad actions
      InstanceSnapshotsTab.qml         History, comparison and recovery
      SettingsView.qml                 Client and server backup preferences
      ServersView.qml                  Server management
      ServerSettingsModal.qml          Server configuration
      ModsBrowserView.qml              Catalog
      InstanceContentBrowserView.qml   Add Content
      BlazeBarWindow.qml               Independent overlay
      BarAppearance.qml                Blaze Bar wardrobe, cape selector and 3D preview
      ...                              Authentication, skins, worlds, dialogs and controls
  src/
    main.cpp                           Startup, QML context, CLI and UI captures
    core/
      scratchpad.h/.cpp                Scoped Markdown, checklist persistence and session pins
      scratchpad_materials.cpp         Client item catalog, spelling suggestions and note rows
      file_batch.h/.cpp                NEW staged replacements, undo and atomic writes
      http_client.h/.cpp               WinHTTP API requests and file downloads
      crypto.h/.cpp                    File digests and local crypto
      paths.h/.cpp                     Data directory selection
      schematic_parser.h/.cpp          NBT formats, block grids and material counts
      schematic_resources.h/.cpp       ZIP and folder layers, texture decoding and animation frames
      ...                              ZIP, processes, shortcuts and Discord integration
    auth/                              Microsoft account and skin/cape services
    debug/crash_analyzer.cpp           Crash diagnosis and mod indexing
    instances/
      instance_manager.h/.cpp          Persistence, settings and defaults
      snapshot_manager.h/.cpp          Snapshot storage, comparison and restore
      github_sync_manager.cpp          GitHub sharing, pulls and synchronization
      ...                              Content, external imports and settings profiles
    mods/mod_platform.h/.cpp           Modrinth, CurseForge, packs and content manifests
    mojang/                            Version metadata, Java, loaders, downloads and worlds
    servers/
      server_manager.h                 Shared server API, including sync methods
      server_manager.cpp               Server lifecycle, platforms and mod analysis
      server_sync.cpp                  NEW manual sync, incremental sync and world import
      ...                              Playit and networking
    ui/
      blaze_backend.h/.cpp             QML interface, state, workers and orchestration
      blaze_backend_schematics.cpp     NEW list, import, delete and reveal schematics
      backend_format.h                 NEW shared case, size and timestamp helpers
      blaze_backend_scratchpad.cpp     Scope discovery, game window bounds and chat paste
      schematic_block_models.h         Layered blockstate, model and UV resolution
      schematic_viewer_3d.cpp          Rendering, 3D interaction and material icons
      ...                              Hero scene, icons and global hotkeys
  tests/regression.cpp                 NEW isolated fixtures and loopback HTTP tests
  docs/AGENT_HANDOFF.md                This file
~~~

## Changes that affect future work

### Snapshots and file safety

- Full Copy is the default for instances and servers. A legacy hardlink preference resolves to copy. On-Demand Re-download remains available for eligible online content. Local backups use independent files deduplicated by SHA-1. Large pack files are no longer silently skipped at 128 MiB. Allow disk space for backups and staging.
- Existing archives have no bulk migration. Capture detaches reused cache files with multiple links. A legacy backup already changed through a hard link may be unrecoverable unless matching live bytes or the original remote version are available.
- Rollback checks manifest counts, stages replacements and verifies hashes before changing live content. Missing files, bad hashes and incomplete manifests stop the restore. Safety snapshots defer retention pruning to a later regular automatic snapshot to protect the rollback target.
- FileBatch stages replacements on the destination volume. Apply keeps originals until Commit. An early return before Commit attempts to undo changes in reverse order. If undo fails, keep the .blaze-stage-* folder for investigation. Power loss is a separate case. Inspect .checkout-journal.json before intervening. Index errors after the files commit are reported separately.
- Coverage depends on ignore patterns and JAR backup settings. Unpacked pack folders stay in place. Keep separate full backups of saved worlds.

### Server creation and sync

- ServerManager::SyncFilesFromInstance handles manual selection and optional configs. SyncInstanceModsToServerIncremental handles linked servers and pre-launch updates. Incremental sync compares hashes even when sizes and timestamps match. Both use FileBatch. ModPlatform::SaveContentManifest returns a success flag.
- ImportWorld stages a world, checks for level.dat, removes the copied session.lock and renames the staged directory. It refuses an existing destination. A server record can exist after import failure. The launcher reports partial creation and leaves the client save untouched.
- Server UI callbacks, status messages and thread ownership remain in blaze_backend.cpp. Failed startup sync stops that launch.

### Downloads and schematics

- Client::DownloadFile accepts optional expected_sha1 and expected_size after headers. Pass known values. QSaveFile commits only after the length, supplied hash and cancellation checks. File transfers use a separate WinHTTP session from compressed API responses.
- Modrinth and CurseForge selection pass available SHA-1 values through installs, datapacks and pack archives. Server updates, Mojang downloads and GitHub sync also pass available digests.
- Sponge previews require the exact block count, complete variable-length integers and known palette entries. Litematica, vanilla structure and legacy parsing have additional structural checks. Rendering stays separate from parsing.
- The crash analyzer now groups the shader condition explicitly. CMake treats miniz headers as third-party system includes.

### Resource pack previews

- The viewer defaults to the enabled file packs from the selected instance's options.txt. The Available and Selected lists stage changes locally. Hovering over the pack icon reveals arrows for adding, removing or reordering packs. The first selected pack has highest priority. Default stays at the bottom. Clear all previews vanilla, Use instance packs restores the active order, Done applies and closing cancels. No preview operation writes Minecraft settings.
- The picker reads pack.png and pack.mcmeta from each visible ZIP or folder. The viewer caches thumbnails and descriptions until the next pack scan. Returning from Open Pack Folder refreshes both lists.
- The load worker resolves each model, blockstate and texture separately down the stack with the client JAR and mod resources as fallbacks. Changing packs retains the camera and slice. Material icons come from the same resolved textures.
- The atlas allows up to 512 pixels per tile, reduced for larger palettes. Vertical animation strips support frame lists and tick durations. Custom mod rendering, connected-texture rules, interpolation and Iris shaders are outside the preview. Keep shader compatibility for a future optional plugin.

### Blaze Bar appearance

- The skins tab loads BarAppearance.qml only while visible. Selecting a card equips it for the active launcher account. PNG uploads equip immediately. Username imports save a skin for later selection. The Capes tab lists owned capes and a removal card.
- SkinsView and Blaze Bar share BlazeBackend, SkinCapeService and the account store. MicrosoftAuth caches skins by texture URL so the preview reloads after a change. Sync refreshes the launcher profile. A connected Minecraft client keeps its own player data and may need to rejoin.
- Both views bind skin previews and checkmarks to activeSkinPath and activeSkinSlim. A skin source is a wardrobe PNG, a cached profile PNG or a bundled preset such as `preset:alex`. The worker prepares the upload file only after selection settles. Capes use activeCapePath and activeCapeId.
- For Microsoft accounts, BlazeBackend updates the preview immediately through appearanceStateChanged and waits 1.1 seconds after the last pick before saving in the background. Returning to the confirmed item before sending cancels the change. A newer choice stays visible while an earlier request finishes. If the final request fails, the preview returns to the last confirmed skin or cape and Blaze Bar displays the error.

### Materials and Scratchpad

- Put one material on a line. Examples include `stone`, `64 stones`, `oak planks x12` and `8 cobble`. Enter accepts a confident match. Tab or a click selects a suggestion. Escape dismisses it. The editor saves standard Markdown task lines. Preview provides interactive checkboxes and icons while keeping prose and fenced code separate.
- The catalog uses English names from the installed Java client with a small fallback vocabulary. MaterialUnitProvider reuses schematic geometry and textures. The viewer keeps its own resource pack icons.
- Pins from notes, saved lists and the viewer last for this launcher session. Open Scratchpad → Pinned materials to remove pins without reopening their sources. Completing an item or deleting its note or list removes that pin. The overlay displays exact target counts in the focused Blaze-launched game. It does not read inventory. Use windowed or borderless Minecraft for desktop overlays.
- Both settings panels offer six immediate presets. Custom HUD hides the drawer and resizes the focused Blaze Bar window to the game client area. Launcher settings provide a preview. Drag or use arrow keys, hold Shift while dragging to skip center snapping, then save with Enter or cancel with Escape. Only Save writes the draft. The global pin_x and pin_y values are fractions of available travel after subtracting the current page size and an eight-pixel margin on each edge. Gameplay stays click-through.

- The HomeView materials drawer offers exact counts, stacks, shulkers and double chests. A shulker uses 27 slots and a double chest uses 54. In container modes the row shows full boxes, then full slots, then loose items. A requirement below one stack stays a plain number. For example, 385 ordinary blocks use 6 full slots plus 1 loose block. The storage estimate counts all 7 occupied slots. MaterialUnitProvider renders the selector icons from the installed client textures. Stack rows use the actual material icon and its stack limit. The storage summary estimates space for the entire filtered list separately. The view and clipboard recompute quantities from raw counts so older 27-slot chest exports still work. The storage estimate totals the occupied slots for each visible material and excludes shulker boxes from nesting. The count stays in blocks and the display includes remainders. Easy and hard are survival estimates based on material names. Search only affects the view. To Scratchpad exports the full ordered list, including each stored quantity and a PNG icon generated on the viewer loading thread.
- The scratchpad context object is created in main.cpp. It stores UTF-8 Markdown files named by UUID, the original note.md if present, and one JSON file per schematic under scratchpad/global or scratchpad/<scope hash> in the launcher data directory. World identity combines instance ID and save folder. Servers use normalized addresses. These files are local, outside the game folder. Re-exporting the same schematic path updates its checklist and keeps checked items when their required count has not increased.
- The Scratchpad library shows all notes and lists in the selected scope. A note uses its first line as its title. It saves automatically or with Save and Ctrl+S. Open a list to check items and copy individual rows. The three-dot menu provides Copy list and confirmed deletion. Only notes have chat controls.
- Blaze Bar detects open local saves via the session lock and servers via Quick Play or client connection logs. The scope menu remains available when detection is inconclusive. The editor uses Qt GitHub-flavored Markdown with raw HTML disabled. Paste flattens lines, checks the 256-character limit and restores focus to the launching game. Open chat with T is optional. No Enter key is sent.
- Rebuild the existing build directory for desktop testing. The desktop shortcut targets build/BlazeLauncher.exe. A separate build-review directory will not change that copy.

## Storage and repository boundaries

The default root is %APPDATA%\BlazeLauncher. Check storage_location.json there for a custom root. Instance files live under instances/<id>/.minecraft with snapshots in the sibling snapshots/ directory. Server backups live under servers/<id>/.blaze-snapshots. Stores include index.json, per-snapshot manifest.json, jars/, packs/ and blobs/.

Keep local API keys, generated headers, profile data and build output out of source control and handoffs. The ignored .agent directory contains historical notes. Prefer this document and the current checkout when they differ.

## Build and verify

These PowerShell commands use Qt 6.8.3 and MinGW 13.1 on this workstation. CMake fetches miniz and nlohmann/json unless local source overrides are supplied. Testing uses Qt Network.

~~~powershell
$env:PATH = "C:\Qt\Tools\mingw1310_64\bin;C:\Qt\6.8.3\mingw_64\bin;$env:PATH"
cmake -S . -B build-review -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON -DCMAKE_C_COMPILER=C:/Qt/Tools/mingw1310_64/bin/gcc.exe -DCMAKE_CXX_COMPILER=C:/Qt/Tools/mingw1310_64/bin/g++.exe -DCMAKE_PREFIX_PATH=C:/Qt/6.8.3/mingw_64
cmake --build build-review --parallel 5
ctest --test-dir build-review --output-on-failure
~~~

| CTest suite | What it checks |
| --- | --- |
| files | Undo a replacement when the next destination is blocked |
| snapshots | Independent copies, legacy links, missing JARs, corrupt backups, missing configs and incomplete manifests |
| server | Existing mods and configs, stale files, same-size incremental changes and world import |
| schematics | Valid and incomplete Sponge data, invalid palette entries, trailing bytes, incomplete integers, pack priority, pack descriptions and icons, model references, HD textures and animation timing |
| downloads | Local HTTP responses with short bodies, bad hashes and valid replacement data |
| scratchpad | Markdown, scope isolation, counts, sorting, icons, re-export and checkbox persistence |
| appearance | Wardrobe import, slim model, offline cape restriction and texture cache changes |
| materials | Name recognition, counts, spelling suggestions, Markdown boundaries and pin lifecycle |

Tests create temporary files and the HTTP fixture binds to loopback. The desktop official Release configuration was also built and tested locally. Release QA still needs a disposable instance and server for Microsoft login, gameplay, live mod services, GPU rendering and multiplayer.
